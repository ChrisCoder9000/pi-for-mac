#!/bin/bash
# Called by pi7-import/run.sh --browser. Reuse its compiled queue controls
# in a private data root between real browser launches. Only seed queue files.
set -euo pipefail
app="$(cd "${CRA_APP:-build/Pi.app}" && pwd -P)"
tool="$1"
test -x "$tool"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
test -x "$app/Contents/MacOS/Pi"
work="$(mktemp -d "$TMPDIR/browser.XXXXXX")"
mkdir -p "$work/Tests/Scenarios" "$work/profile/home/Library/Logs/DiagnosticReports"
cp -R scripts "$work/"
cp -R Tests/Fixtures Tests/Snapshots "$work/Tests/"
cp Tests/PiAcceptance/pi18-history/fixture.py "$work/"
cd "$work"
while IFS= read -r name; do
    case "$name" in CRA_*|PI_*) unset "$name" ;; esac
done < <(compgen -e)
export CRA_APP="$app" CRA_SCENARIO_DATA="$work/profile" CRA_BUDGETS=report
export HOME="$work/profile/home" CFFIXED_USER_HOME="$work/profile/home"
export CRA_DATA_DIR="$work/profile" PI_DATA_DIR="$work/profile"
export CRA_ARC_DIR="$work/Tests/Fixtures/Arc" CRA_DIA_DIR="$work/Tests/Fixtures/Dia"
run() {
    local phase=$1 delay=$2 file="Tests/Scenarios/history-$1.scenario"
    cat > "$file" <<EOF
home
arg --disable-background-networking
arg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1
budget rss=1200 stalls50=40
cra://open?url=data:text/html,workspace
wait 1
cra://action/nextSpace
wait 1
cra://open?url=data:text/html,other
wait $delay
cra://debug?checkStore=1
reject-log fault:
EOF
    if [[ $phase == initial ]]; then
        echo "expect-log import: a whole history the engine couldn't read" >> "$file"
    else
        echo "reject-log import: a whole history the engine couldn't read" >> "$file"
    fi
    if [[ $phase == retry ]]; then
        echo "expect-log import: 1 pages into the profile's Chromium history" >> "$file"
    fi
    bash scripts/scenario.sh "history-$phase" > "$phase.log" 2>&1 || {
        tail -20 "$phase.log"
        exit 1
    }
    grep -Fq "history-$phase: passed" "$phase.log" || { tail -12 "$phase.log"; exit 1; }
    python3 -IS fixture.py "$phase"
    # The runner includes cra.previous.log. Preserve this phase separately so
    # a rejected job from the first process cannot satisfy a later assertion.
    mv profile/cra.log "$phase.browser.log"
}
python3 -IS fixture.py setup
run initial 15
# A normal stop before the ten-second launch handoff simulates the pending
# state of a quit between approval and delivery. Never stop the user's Pi.
run interrupted 1
"$tool" cancel
run retry 15
run again 12
