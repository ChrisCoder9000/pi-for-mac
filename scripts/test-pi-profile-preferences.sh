#!/bin/bash
# U49. Three independent processes use one temporary Pi store. No live engine,
# browser, external document, existing preference file or download is accessed.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
tmp="$(mktemp -d "$PWD/build/pi-pref.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp"/{home,data,downloads,cache}
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data"
export CRA_TEST_DOWNLOADS_DIR="$tmp/downloads" TMPDIR="$tmp/cache"
export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
source scripts/harness-cracore.sh
# Compile the actual AppDelegate switch arm and download path lookup unmodified,
# omitting all code that creates a window or connects to a web renderer.
python3 -I - "$tmp/Routing.swift" <<'PY'
from pathlib import Path
import sys
base = Path("Sources/Cra")
app = (base / "App/AppDelegate.swift").read_text()
download = (base / "Services/DownloadDestinations.swift").read_text()
begin = "        case NewDocumentApp.commandID:"
assert app.count(begin) == 1
arm = app[app.index(begin):app.index('        case "editTheme":', app.index(begin))]
assert "store.createTab(" in arm
folder = download.index("    static func folder(profileID:")
end = download.index("\n    }", folder) + len("\n    }")
lookup = download[download.index("    static var downloadsFolder:"):end]
assert "static func folder(profileID:" in lookup
Path(sys.argv[1]).write_text("""
import Foundation
@MainActor enum ProfileFixtureDispatch {
    static func perform(_ action: String, store: SidebarStore) {
        let main = (isIncognito: store.window().isIncognito, focusedSpaceID: store.focusedSpaceID, windowID: store.window().id)
        switch action {
""" + arm + """
        default: fatalError("unexpected action")
        }
    }
}
@MainActor enum ProfileFixtureDownloads {
    static weak var store: SidebarStore?
""" + lookup + """
}
""")
PY
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name CraEngine Tests/PiProfilePreferenceEngine.swift \
    -o "$tmp/libCraEngine.dylib" -Xlinker -install_name -Xlinker @rpath/libCraEngine.dylib -emit-module-path "$tmp/CraEngine.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} -I "$tmp" -L "$tmp" -lCraEngine \
    "${CRACORE[@]}" Sources/Cra/Perf/Perf.swift Sources/Cra/Services/Import/*.swift \
    Sources/Cra/Services/{SidebarStore,SidebarIntegrity,Persistence,SettingsSyncService,CloudSyncMirror,CloudSyncTransport,EaselFolder,BundleDirectory}.swift \
    Tests/Support/LegacyLiveFolderResults.swift Sources/Cra/Services/{FaviconCache,SafeStorage,CraLog,Scheduler}.swift \
    Sources/Cra/App/{EngineFramework,AppComposition,FeatureFlags,KeyBindings}.swift \
    Sources/Cra/Services/{KeyboardLayoutCharacters,PageWatchCommand,SearchSuggestions,ChromiumHistory,SearchEngines,SuggestionEngine}.swift \
    Tests/Support/ManualScheduler.swift "$tmp/Routing.swift" Tests/PiProfilePreferenceTests.swift -o "$tmp/test"
for phase in seed override reset; do
    "$tmp/test" "$phase" "$tmp"
done
