#!/bin/bash
# Compile the real manager against a deterministic bridge; no Chromium or profile I/O.
set -euo pipefail
cd "$(dirname "$0")/.."
MANAGER_SOURCE="${1:-Sources/Cra/Services/BrowserManager.swift}"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-lifecycle-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name CraEngine \
  Tests/BrowserManagerSupport/CraEngine.swift -o "$TEST_DIR/libCraEngine.dylib" -Xlinker -install_name -Xlinker @rpath/libCraEngine.dylib \
  -emit-module-path "$TEST_DIR/CraEngine.swiftmodule"
# Use the same profile-aware download identity map as the browser.
sed -n '/^struct PiTransferIndex {$/,/^}$/p' Sources/Cra/Services/DownloadHistory.swift > "$TEST_DIR/PiTransferIndex.swift"
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} "${CRACORE[@]}" -I "$TEST_DIR" -L "$TEST_DIR" -lCraEngine \
  -Xlinker -rpath -Xlinker @executable_path \
  Sources/Cra/Services/PageLoading.swift \
  Sources/Cra/Services/FaviconCache.swift \
  "$MANAGER_SOURCE" Sources/Cra/Services/PageStyle.swift Sources/Cra/Services/BoostZoomStore.swift Sources/Cra/Services/PageCloseAsk.swift Sources/Cra/Services/BrowserManager+AskOnPage.swift Sources/Cra/Services/AskOnPagePageSource.swift Sources/Cra/Services/NowPlaying.swift Sources/Cra/Services/NowPlayingArtwork.swift Sources/Cra/Services/PageScript.swift Sources/Cra/Services/Scheduler.swift Sources/Cra/Services/DevToolsToggle.swift Sources/Cra/Services/CraLog.swift Sources/Cra/Services/PageProbe.swift Sources/Cra/Services/Persistence.swift \
  Sources/Cra/Perf/Perf.swift Sources/Cra/Services/CaptureAccess.swift Sources/Cra/Services/SparePages.swift Sources/Cra/Services/PageHistoryStore.swift Sources/Cra/Services/WebKit/PageEngines.swift Tests/Support/ManualScheduler.swift "$TEST_DIR/PiTransferIndex.swift" Tests/BrowserManagerSupport/AppServices.swift \
  Sources/Cra/Services/OnDeviceTranslator.swift Sources/Cra/Services/SelectionTranslator.swift Sources/Cra/Services/BrowserManager+BlockedPopups.swift Sources/Cra/Services/BrowserManager+Translation.swift Sources/Cra/Services/BrowserManager+Reader.swift Sources/Cra/Services/ToolbarSampler.swift Sources/Cra/Services/PageCapture.swift Sources/Cra/Services/PageCaptureFreezeOverlay.swift Tests/BrowserManagerLifecycleTests.swift -o "$TEST_DIR/lifecycle-tests"
# A data folder of its own: PageEngines keeps protected-media.json there, not in the real Cra's.
# Translate goes to Chromium as on macOS 14, so #310's calls reach its stand-in browser at once (Apple's on-device
# translation, #1201, is translate-on-device.scenario's).
CRA_TEST_CHROMIUM_TRANSLATE=1 CRA_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/lifecycle-tests"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/lifecycle-tests" "$CRA_TEST_KEEP/"
