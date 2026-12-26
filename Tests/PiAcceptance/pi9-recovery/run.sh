#!/bin/bash
# Local profiles and disposable files only. No account, browser or clipboard.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
mkdir -p build
work="$(mktemp -d "$PWD/build/pi9-offline.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
export HOME="$work" CFFIXED_USER_HOME="$work" TMPDIR="$work/" CRA_ARC_DIR="$work/no-arc" CRA_DIA_DIR="$work/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
export CRA_DATA_DIR="$work/source" PI_DATA_DIR="$work/source"
mkdir -p "$work/source" "$work/destination"
source scripts/harness-cracore.sh
sed 's/let action = alert.runModal()/let action = ReviewProbe.answer(alert)/; s/let panel = NSSavePanel()/let panel = ReviewProbe.Destination()/' Sources/Cra/Services/PiImportCounts.swift >"$work/Review.swift"
grep -q 'let action = ReviewProbe.answer' "$work/Review.swift"
grep -q 'let panel = ReviewProbe.Destination' "$work/Review.swift"
cat "$suite/Review.in" >>"$work/Review.swift"
xcrun swiftc -swift-version 5 -parse-as-library "$work/Review.swift" -o "$work/review"
"$work/review" "$work/review.txt"

# Use the same command adapter and portable record as the selective sync harness.
sed -n '/^{$/,/^} >/p' scripts/test-pi-selected-sync.sh >"$work/SelectionBridge.sh"
home="$work"
source "$work/SelectionBridge.sh"
{
    echo 'import AppKit'
    echo 'import CryptoKit'
    echo 'import CraCore'
    echo '@MainActor'
    sed -n '/^enum PiSidebarHistory {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
    sed -n '/^struct PiWorkspaceFile: Codable {/,/^}/p' Sources/Cra/App/PiWindowRecovery.swift
    sed -n '/^struct PiMediaPlan {/,/^}/p' Sources/Cra/UI/Recovery/PiMediaRecovery.swift
    sed -n '/^extension PiWorkspaceFile {/,/^}/p' Sources/Cra/App/PiWindowRecovery.swift
    sed -n '/^extension PiMediaPlan {/,/^}/p' Sources/Cra/UI/Recovery/PiMediaRecovery.swift
    sed -n '/^private struct PiDocumentRow:/,/^    var title: String {/ { /^    var title: String {/!p; }' Sources/Cra/UI/Recovery/PiDocumentRecovery.swift
    echo '}'
    echo '@MainActor private enum ReportDocument {'
    sed -n '/^    static func counts(rows:/,/^    }$/p' Sources/Cra/UI/Recovery/PiDocumentRecovery.swift
    echo '}'
} >"$work/OtherPlans.swift"
# Exercise the exact review calculations against the disposable store.
python3 -IS - "$work/OtherPlans.swift" "$suite/Counts.in" <<'PY'
import sys
from pathlib import Path
src=Path('Sources/Cra/UI/Onboarding/ImportFlow.swift').read_text()
def section(a,b):
    i=src.index(a)
    return src[i:src.index(b,i)]
parts = [section('    func preferenceOutcomes(', '    func preferenceCounts('),
         section('    var proposedNames:', '    func reconcileExtensions()'),
         section('    var reviewedPlan:', '    func exportOverflow('),
         section('    func historyParts(for', '    func chooseHistoryPart('),
         section('    var selectedHistory:', '    var historySelected:'),
         section('    var passwordCount:', '    func destinationsChanged()'),
         section('    var previewCounts:', '    var reviewReceipt:')]
with Path(sys.argv[1]).open('a') as f:
    f.write(Path(sys.argv[2]).read_text().replace('    // MODEL','\n'.join(parts)))
PY
python3 -IS - "$work" <<'END'
import sqlite3,sys
from pathlib import Path
for profile in ("Default","Other"):
    root=Path(sys.argv[1])/"history"/profile
    root.mkdir(parents=True)
    with sqlite3.connect(root/"History") as conn:
        conn.execute("CREATE TABLE urls(url TEXT,title TEXT,visit_count INTEGER,typed_count INTEGER,last_visit_time INTEGER,hidden INTEGER)")
        conn.executemany("INSERT INTO urls VALUES(?,?,?,?,?,?)",[
            ("https://example.test/"+profile+"/first","First",25,3,13420000000200000,0),
            ("https://example.test/"+profile+"/second","Second",12,0,13420000000800000,0),
            ("https://example.test/"+profile+"/hidden","Hidden",5,3,13420000000900000,1)])
END
TEST_DIR="$work"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh | sed 's@Tests/StoreTests.swift@Sources/Cra/Services/PiDocumentArchive.swift Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/PiSelectiveSync.swift Sources/Cra/UI/Onboarding/PiImportInventory.swift Sources/Cra/UI/Onboarding/PiBrowserCounts.swift Sources/Cra/Services/{PiDocumentReader,PiImportCounts}.swift "$work/SelectionBridge.swift" "$work/OtherPlans.swift" "$suite/Inventory.swift" "$suite/Publish.swift"@' >"$work/compile.sh"
source "$work/compile.sh"
NSUnbufferedIO=YES "$work/store-tests" "$work"
cat Sources/Cra/UI/Recovery/PiDocumentRecovery.swift "$suite/Restore.in" >"$work/Restore.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
   Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/{PiDocumentArchive,PiImportCounts,PiDocumentReader,BoostStore,PiDocumentTransaction}.swift \
   Tests/Support/PiUnusedSpaces.swift Tests/PiDocumentRecoveryBridge.swift "$work/Restore.swift" -o "$work/check"
mkdir "$work/clean" "$work/fresh" "$work/damaged"
snapshot_report(){
  (cd "$work/destination" && find . -type f -print0 | xargs -0 shasum -a 256 | LC_ALL=C sort)
}
snapshot_report >"$work/before"
check(){
  CRA_DATA_DIR="$work/$1" PI_DATA_DIR="$work/$1" "$work/check" "$work/$1" "$2"
}
check damaged damage
status=0
check clean interrupt || status=$?
test "$status" = 91
check clean resume
check clean reopen
for action in restoreSidebar undoSidebar; do
  CRA_DATA_DIR="$work/clean" PI_DATA_DIR="$work/clean" NSUnbufferedIO=YES "$work/store-tests" "$work" "$action"
done
snapshot_report >"$work/after"
cmp "$work/before" "$work/after"
echo 'PASS Original published snapshot stayed byte-identical across all restarts'
