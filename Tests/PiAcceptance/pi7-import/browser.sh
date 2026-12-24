#!/bin/bash
# CRA_APP=/path/to/Pi.app bash Tests/PiAcceptance/pi7-import/browser.sh [typed visits picks provider aggregate]
# Uses the real review handlers, synthetic Arc/Work profiles and Chromium in background mode.
set -euo pipefail
cd "$(dirname "$0")/../../.."
sourceRoot="$PWD"
app="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test -x "$app/Contents/MacOS/Pi"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
unset PI_DATA_DIR CRA_DATA_DIR CRA_ARC_DIR CRA_DIA_DIR CRA_SCENARIO_SCREEN CRA_FLAGS CRA_MCP_ENABLED CRA_SHARING_ENDPOINT
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
testRoot="$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)"
[ "$#" -gt 0 ] || set -- typed visits picks provider aggregate
for mode; do
    case "$mode" in typed|visits|picks|provider|aggregate) ;; *) echo "Unexpected scenario" >&2; exit 2 ;; esac
    run="$(mktemp -d "$testRoot/pi7-$mode.XXXXXX")"
    echo "Testing $mode in $run"
    cd "$run"
    export CRA_APP="$app" CRA_SCENARIO_DATA="$run/data"
    export HOME="$run/data/home" TMPDIR="$run/" CFFIXED_USER_HOME="$run/data/home" CRA_BUDGETS=report
    mkdir -p "$HOME/Library/Logs/DiagnosticReports" Tests/Scenarios
    cp -R "$sourceRoot/scripts" .
    cp -R "$sourceRoot/Tests/Fixtures" Tests/
    name="pi7-import-$mode"
    python3 -I - "$mode" > "Tests/Scenarios/$name.scenario" <<'PY'
from pathlib import Path
import json,sys,sqlite3,shutil,time
mode=sys.argv[1]
print("home\nbudget rss=1500 stalls50=100\npace 0.4")
print("env CRA_DIA_DIR=${FIXTURES}/Dia")
print("arg --disable-background-networking")
print("arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost")
if mode=="provider":
    # Replace the synthetic source copy only. Its template must never be copied into Pi.
    prefs=Path("Tests/Fixtures/Arc/User Data/Profile 2/Preferences")
    assert prefs.is_file() and not prefs.is_symlink()
    provider={"short_name":"Fixture","keyword":"duckduckgo.com","url":"https://provider.invalid/?q={searchTerms}"}
    prefs.write_text(json.dumps({"default_search_provider_data":{"template_url_data":provider}}))
    print("profile ${FIXTURES}/TwoProfiles")
    print("cra://open?url=chrome://version&space=A0000000-0000-0000-0000-000000000002\nwait 2")
elif mode=="aggregate":
    source=Path("Tests/Fixtures/Arc/User Data")
    default=source/"Default"/"History"
    other=source/"Profile 2"/"History"
    assert default.is_file() and not default.is_symlink() and not other.exists()
    shutil.copyfile(default,other)
    for db,host in [(default,"default.example"),(other,"client.example")]:
        with sqlite3.connect(db) as conn:
            stamp=int((time.time()+11644473600-3600)*1_000_000)
            conn.execute("UPDATE urls SET url=replace(url,'example.com',?), last_visit_time=?", (host,stamp))
elif mode=="picks":
    ranking=Path("Tests/Fixtures/Arc/StorableCommandBarAdditionalRanking.json")
    assert ranking.is_file() and not ranking.is_symlink()
    ranking.write_text(ranking.read_text().replace('"ma":','"pi-synthetic-term":'))
def action(value):
    print("cra://debug?importPreview="+value)
def expect(value,detail):
    print("until-log cra://debug?importPreview="+value+" import preview "+value+": "+detail+"$")
def reopen():
    print("wait 1\ncra://action/importData\nwait 1")
    print("cra://debug?importList=order")
    print(r"expect-log import list order: arc\*,dia\*,.*bookmarks-file\*?$")
reopen()
print("until-log cra://debug?importPreview=pick import preview pick: step=source favorites=[0-9]+")
action("show")
print("wait 1")
if mode=="provider":
    expect("providerState","Default=Google Work=Google")
    action("providerWork")
    print("expect-log import preview providerWork: selected=1 source=DuckDuckGo$")
    expect("providerState","Default=Google Work=Google")
elif mode=="aggregate":
    action("historyOnly")
    print("expect-log import preview historyOnly: review=false spaces=0 .*history=true enabled=true step=spaces$")
else:
    action(mode+"Only")
    print("expect-log import preview "+mode+"Only: selected=true$")
action("review")
expect("learningReady","ready=true")
action("confirmFixture")
print("expect-log import preview confirmFixture: review=true .*step=progress\nwait 2")
if mode=="provider":
    expect("providerState","Default=Google Work=DuckDuckGo")
elif mode=="aggregate":
    print("expect-log import: 3 pages into the profile's Chromium history$")
    print(r"until-log cra://debug?chromiumHistory=default chromium history default: .*https://default\.example/ .* visits=40")
    print("wait 2")
else:
    pattern={"typed":"pages=2 typed=2 picks=0 undo=true",
             "visits":"pages=3 typed=0 picks=0 undo=true",
             "picks":"pages=0 typed=0 picks=[1-9][0-9]* undo=true"}[mode]
    expect("learningState",pattern)
print("relaunch")
reopen()
if mode=="provider":
    expect("providerState","Default=Google Work=DuckDuckGo")
elif mode=="aggregate":
    print(r"until-log cra://debug?chromiumHistory=default chromium history default: .*https://default\.example/ .* visits=40")
else:
    expect("learningState",pattern)
    action("learningUndo")
    print("expect-log import preview learningUndo: pages=0 typed=0 picks=0 undo=false$")
    print("relaunch")
    reopen()
    expect("learningState","pages=0 typed=0 picks=0 undo=false")
# Avoid matching the profile name in "chromium history default:".
print("reject-log (^|[[:space:]])fault:")
print("reject-log pi-synthetic-term")
print("reject-log provider.invalid")
PY
    scripts/scenario.sh "$name" > "$run/run.log" 2>&1 || { tail -18 "$run/run.log"; exit 1; }
    grep -F "$name: passed" "$run/run.log"
    python3 -I - "$mode" <<'PY'
from pathlib import Path
import sys,sqlite3
mode=sys.argv[1]
data=Path("data")
assert not list((data/"History Import").glob("*.sqlite"))
assert not list((data/"History Import").glob("*.part"))
dbs=list((data/"Chromium").glob("*/History"))
if mode in ("typed","visits","picks"):
    assert not (data/"pi-command-bar-undo.json").exists()
    for db in dbs:
        with sqlite3.connect(db.absolute().as_uri()+"?mode=ro",uri=True) as conn:
            assert conn.execute("SELECT COUNT(*) FROM urls WHERE url LIKE 'https://example.com/%'").fetchone()==(0,)
    print("PASS local import left no browser history records, queue files or undo receipt after undo and restart")
elif mode=="aggregate":
    seen=set()
    for db in dbs:
        with sqlite3.connect(db.absolute().as_uri()+"?mode=ro",uri=True) as conn:
            rows=dict(conn.execute("SELECT url, visit_count FROM urls WHERE url LIKE 'https://default.example/%' OR url LIKE 'https://client.example/%'"))
            if not rows:
                continue
            host="default.example" if db.parent.name=="Default" else "client.example"
            assert host not in seen
            seen.add(host)
            assert rows == {"https://"+host+"/":40,"https://"+host+"/today/1":3,"https://"+host+"/today/2":5}, rows
    assert seen == {"default.example","client.example"}, seen
    print("PASS Chromium kept both profiles separate through restart with expected URL visit totals")
else:
    files=list((data/"Chromium").glob("*/Preferences"))
    assert len(files)>=2
    assert all(b"provider.invalid" not in p.read_bytes() for p in files)
    print("PASS no provider template copied into either Chromium profile")
PY
done
