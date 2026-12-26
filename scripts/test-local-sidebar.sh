#!/bin/bash
# Exercise the local sidebar sheet and persist its result in a temporary profile.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-store-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
# Render the real gradients, symbols and folder glyphs without linking the browser's
# window controllers. Keep the SwiftUI renderer through the end of SpaceBackground.
awk '/^struct SpaceBackground: View/ { renderer = 1 } { print } renderer && /^}/ { exit }' Sources/Cra/UI/Theme.swift >"$TEST_DIR/SheetTheme.swift"
grep -q 'static func showsOverlay' "$TEST_DIR/SheetTheme.swift"
mkdir -p "$TEST_DIR/fonts"
cp resources/fonts/Ionicons.ttf "$TEST_DIR/fonts/"
# Same-file access to the private details view, without changing its visibility in Pi.
cat Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift Tests/LocalSidebarUITests.swift >"$TEST_DIR/SheetTest.swift"
python3 -IS - "$TEST_DIR/appearance.json" <<'FIXTURE'
import json, sys
sample = json.load(open("Tests/Fixtures/Arc/StorableSidebar.json"))
themes = json.load(open("Packages/CraCore/Tests/CraCoreTests/Fixtures/arc-window-themes.json"))
main = sample["sidebar"]["containers"][1]
home = main["spaces"][1]
home["customInfo"].update(themes["gradientAppearanceBasedDark"]["customInfo"])
home["customInfo"]["iconType"] = {"icon": "flash"}
folder = next(item for item in main["items"][1::2] if item["id"] == "home-folder")
folder["data"]["list"]["customInfo"] = {"iconType": {"icon": "star"}}
with open(sys.argv[1], "w") as file:
    json.dump(sample, file)
FIXTURE

xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
  "${CRACORE[@]}" Sources/Cra/Perf/Perf.swift \
  Sources/Cra/Services/Import/*.swift Sources/Cra/Services/PiImportCounts.swift Sources/Cra/UI/Onboarding/{PiBrowserCounts,PiImportInventory}.swift \
  Sources/Cra/Services/SidebarStore.swift Sources/Cra/Services/SidebarIntegrity.swift Sources/Cra/Services/Persistence.swift \
  Sources/Cra/Services/SettingsSyncService.swift Sources/Cra/Services/CloudSyncMirror.swift Sources/Cra/Services/CloudSyncTransport.swift Sources/Cra/Services/EaselFolder.swift Sources/Cra/Services/BundleDirectory.swift \
  Tests/Support/LegacyLiveFolderResults.swift Sources/Cra/Services/FaviconCache.swift Sources/Cra/Services/SafeStorage.swift Sources/Cra/App/EngineFramework.swift \
  Sources/Cra/Services/CraLog.swift Sources/Cra/Services/Scheduler.swift \
  Sources/Cra/App/AppComposition.swift Sources/Cra/App/FeatureFlags.swift \
  Sources/Cra/UI/{Colors,ThemeNoise,Tuning}.swift "$TEST_DIR/SheetTheme.swift" \
  Sources/Cra/UI/Sidebar/{IoniconSpaceGlyph,FolderSymbolImages}.swift \
  Tests/Support/ManualScheduler.swift "$TEST_DIR/SheetTest.swift" Sources/Cra/UI/Onboarding/PiWelcome.swift -o "$TEST_DIR/sheet-test"
for ((run = 1; run <= ${PI_REPEATS:-1}; run++)); do
mkdir -p "$TEST_DIR/$run/sheet-fixture" "$TEST_DIR/home"
env HOME="$TEST_DIR/home" CFFIXED_USER_HOME="$TEST_DIR/home" CRA_ARC_DIR="$PWD/Tests/Fixtures/Arc" CRA_DATA_DIR="$TEST_DIR/$run/sheet-fixture" "$TEST_DIR/sheet-test" "$TEST_DIR/appearance.json"

if [ -n "${PI_SHEET_SCREENSHOTS:-}" ]; then
    mkdir -p "$PI_SHEET_SCREENSHOTS"
    cp "$TEST_DIR/$run"/sheet-fixture/sheet-*.png "$PI_SHEET_SCREENSHOTS/"
fi
done
