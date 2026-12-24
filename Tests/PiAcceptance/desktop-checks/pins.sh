#!/bin/bash
# Real SidebarStore and controller branches with a manual clock, disposable
# profiles and in-memory dialogs and page counters. No application or web engine.
set -euo pipefail
out="$(cd "$(dirname "$0")" && pwd)"
cd "$out/../../.."

work=$(mktemp -d "$out/pi-sidebar-workflows.XXXXXX")
trap 'rm -rf "$work"' EXIT
source scripts/harness-cracore.sh
python3 -I -B - "$work/Controller.swift" <<'PY'
from pathlib import Path
import sys
ui=Path('Sources/Cra/UI/Windows')
tabs=(ui/'MainWindowController+Tabs.swift').read_text()
creation=(ui/'MainWindowController+Library.swift').read_text()
app=Path('Sources/Cra/App/AppDelegate.swift').read_text()
def method(text, signature):
    a=text.index('    '+signature)
    b=text.index('\n    }',a)+6
    return text[a:b]+'\n'
body='import Foundation\nimport CraCore\nextension SampleWindowController {\n'
for sig in ['func beginSpaceCreation(', 'func cancelSpaceCreation(', 'func leaveSpaceCreation(',
            'func commitSpaceCreation(', 'private func finishSpaceCreation(']:
    body += method(creation,sig)
for sig in ['func closeTab(', 'private func isAudible(', 'func resetPinnedTab(', 'func resetAllPinnedTabs(', 'private var pinnedTabsAway:', 'func separateFavorite(']:
    body += method(tabs,sig)
body+='}\nextension SampleApplication {\n' + method(app,'func confirmDeleteSpace(')+'}\n'
rows=Path('Sources/Cra/UI/Sidebar/List/SpaceListView.swift').read_text()
body+='extension SampleDrag {\n' + method(rows,'func dragExited()') + method(rows,'func dragEnded(') + '}\n'
Path(sys.argv[1]).write_text(body)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/Perf/Perf.swift Sources/Cra/Services/Import/*.swift \
    Sources/Cra/Services/{SidebarStore,SidebarIntegrity,Persistence,SettingsSyncService,CloudSyncMirror,CloudSyncTransport,EaselFolder,BundleDirectory}.swift \
    Tests/Support/LegacyLiveFolderResults.swift Sources/Cra/Services/{FaviconCache,SafeStorage,CraLog,Scheduler}.swift \
    Sources/Cra/App/{EngineFramework,AppComposition,FeatureFlags}.swift \
    Tests/Support/ManualScheduler.swift "$work/Controller.swift" "$out/PinWorkflow.swift" -o "$work/check"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" CRA_DATA_DIR="$work/data" PI_DATA_DIR="$work/data" TMPDIR="$work/tmp"
mkdir -p "$HOME" "$CRA_DATA_DIR" "$TMPDIR"
# Reopen in a separate process to rule out in-memory state surviving the check.
"$work/check" create
"$work/check" reopen
