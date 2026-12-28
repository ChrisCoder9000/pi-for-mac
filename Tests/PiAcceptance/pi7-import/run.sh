#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
testdir="$(mktemp -d "${PI_TEST_ROOT:-$PWD/build}/pi-learning.XXXXXX")"
trap 'rm -rf "$testdir"' EXIT
export HOME="$testdir/home" CFFIXED_USER_HOME="$testdir/home" CRA_ARC_DIR="$testdir/arc" CRA_DIA_DIR="$testdir/dia"
export CRA_DATA_DIR="$testdir/data" PI_DATA_DIR="$testdir/data" TMPDIR="$testdir/" CLANG_MODULE_CACHE_PATH="$testdir/cache"
mkdir -p "$HOME" "$CRA_DATA_DIR" "$CRA_ARC_DIR/Default" "$CRA_ARC_DIR/Other"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
python3 -I - <<'PY'
import os, sqlite3
from pathlib import Path
src=Path(os.environ["CRA_ARC_DIR"])
for folder in ("Default","Other"):
    count=3 if folder == "Default" else 7
    with sqlite3.connect(src/folder/"History") as conn:
        conn.execute("CREATE TABLE urls(url TEXT,title TEXT,visit_count INTEGER,typed_count INTEGER,last_visit_time INTEGER,hidden INTEGER)")
        conn.executemany("INSERT INTO urls VALUES(?,?,?,?,?,?)",[
            ("https://alpine.example/","Alpine",25,count,13420000000200000,0),
            ("https://recent.example/","Recent",12,0,13420000000800000,0),
            ("https://hidden.example/","Hidden",5,3,13420000000900000,1)])
(src/"Paged").mkdir()
with sqlite3.connect(src/"Paged"/"History") as conn:
    conn.execute("CREATE TABLE urls(url TEXT,title TEXT,visit_count INTEGER,typed_count INTEGER,last_visit_time INTEGER,hidden INTEGER)")
    conn.executemany("INSERT INTO urls VALUES(?,?,?,?,?,?)", [
        (f"https://review.example/{i}", "Page", i+2, i, 13420000000200000+i, 0) for i in range(103)])
(src/"Filtered").mkdir()
with sqlite3.connect(src/"Filtered"/"History") as conn:
    conn.execute("CREATE TABLE urls(url TEXT,title TEXT,visit_count INTEGER,typed_count INTEGER,last_visit_time INTEGER,hidden INTEGER)")
    conn.executemany("INSERT INTO urls VALUES(?,?,?,?,?,?)",[
        ("https://kept.example/","Kept",8,5,13420000000200000,0),
        ("file:///never","Local",1,1,13420000000900000,0),
        ("https://","No host",1,1,13420000000900000,0),
        ("https://user@example.com/","Credentials",1,1,13420000000900000,0),
        ("https://broken.example/","Counter",2147483648,1,13420000000900000,0),
        ("https://hidden.example/","Hidden",5,3,13420000000900000,1)])
for folder in ("Broken","NoCounts","Link"):
    (src/folder).mkdir()
(src/"Broken"/"History").write_bytes(b"synthetic unreadable history")
with sqlite3.connect(src/"NoCounts"/"History") as conn:
    conn.execute("CREATE TABLE urls(url TEXT,title TEXT,visit_count INTEGER,last_visit_time INTEGER,hidden INTEGER)")
    conn.execute("INSERT INTO urls VALUES(?,?,?,?,?)", ("https://recent.example/","Recent",12,13420000000800000,0))
outside=src.parent/"another-browser.sqlite"
outside.write_bytes((src/"Default"/"History").read_bytes())
(src/"Link"/"History").symlink_to(outside)
PY
export TEST_DIR="$testdir"
if [[ -n "${PI_CORE_DIR:-}" ]]; then
    core="$(cd "$PI_CORE_DIR" && pwd -P)"
    test -f "$core/libCraCore.dylib"
    CRACORE=(-I "$core" -L "$core" -lCraCore -Xlinker -rpath -Xlinker "$core" -j 5 Sources/Cra/App/CraCoreExports.swift)
else
    source scripts/harness-cracore.sh
fi
flow=Sources/Cra/UI/Onboarding/ImportFlow.swift
{
    cat "$here/Scope.in"
    echo
    sed -n '/^    private(set) var chosenHistoryParts:/,/^    private(set) var historySummaries:/p' "$flow"
    sed -n '/^    func historyParts(/,/^    var historyProfiles:/ { /^    var historyProfiles:/!p; }' "$flow" |
        sed '/let batch = PiHistoryBatch.read/i\
                    Self.record(root, folder, parts)
'
    sed -n '/^    var selectedHistory:/,/^    var historySelected:/p; /^    func chooseHistory(/,/^    }$/p' "$flow"
    echo '}'
} > "$testdir/Scope.swift"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh |
    sed 's@Tests/StoreTests.swift@"$here/History.swift" "$here/Timeline.swift" "$here/HistoryDelivery.swift" "$testdir/Scope.swift"@' > "$testdir/store.sh"
source "$testdir/store.sh"
python3 -IS "$here/timeline.py" setup
for phase in typed visits picks undo engine resume clean scope recheck pending review freeze cancel retry drained drained timeline timeline-recover timeline-restart timeline-restart timeline-clear timeline-privacy timeline-privacy-restart timeline-undo-backup timeline-uncommitted timeline-uncommitted-resume timeline-retired \
             delivery-stop delivery-filter delivery-retry delivery-quit delivery-interrupt delivery-resume timeline-retired; do
    if [[ "$phase" == timeline-recover ]]; then python3 -IS "$here/timeline.py" interrupt; fi
    if [[ "$phase" == delivery-interrupt ]]; then python3 -IS "$here/timeline.py" interrupt-delivery; continue; fi
    "$testdir/store-tests" "$phase" > "$testdir/$phase.log" 2>&1 || { tail -12 "$testdir/$phase.log"; exit 1; }
    grep '^PASS' "$testdir/$phase.log"
done
! grep -R -F --include='*.log' 'synthetic-query-for-pi' "$testdir"
if [[ "${1:-}" == --browser ]]; then
    bash Tests/PiAcceptance/pi18-history/browser.sh "$testdir/store-tests"
fi
