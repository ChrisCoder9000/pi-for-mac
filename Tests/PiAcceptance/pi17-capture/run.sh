#!/bin/bash
# C07. Default: simulate the scale changes offscreen. With a 1x and a 2x display:
#   Tests/PiAcceptance/pi17-capture/run.sh --displays
# On a Retina Mac with a single display, create the 1x display just for the run:
#   scripts/virtual-display.sh 1728 1117 1 -- Tests/PiAcceptance/pi17-capture/run.sh --displays
# Set PI_CAPTURE_EVIDENCE to a new directory to retain the six synthetic PNGs.
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi17-capture
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-capture.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data"
export CRA_SWIFTC_JOBS="${CRA_SWIFTC_JOBS:-3}"
mkdir -p "$CRA_DATA_DIR"
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name CraEngine \
    Tests/BrowserManagerSupport/CraEngine.swift -o "$tmp/libCraEngine.dylib" -Xlinker -install_name -Xlinker @rpath/libCraEngine.dylib \
    -emit-module-path "$tmp/CraEngine.swiftmodule"

# Compile the production overlay and editor together. Leave the user's cursor alone
# and use the real Copy and PNG storage functions with isolated local destinations.
python3 -IS - "$tmp" <<'PY'
from pathlib import Path
import sys
tmp=Path(sys.argv[1])
windows=Path("Sources/Cra/UI/Windows")
overlay=(windows/"CaptureOverlay.swift").read_text()
(tmp/"CaptureOverlay.swift").write_text(overlay.replace("NSCursor.arrow.set()", "()"))
commands=(windows/"PageCommands.swift").read_text()
copy=commands[commands.index("    static func copyCapture("):commands.index("    static func saveCapture(")]
sheet=commands[commands.index("final class CaptureImageSaveSheet:"):commands.index("/// Save Page As's Format")]
support=Path("Tests/CaptureOverlaySupport/AppServices.swift").read_text()
support=support[support.index("final class SystemAppearance:"):]
(tmp/"Destinations.swift").write_text("import AppKit\n"+support+"\n@MainActor enum PageCommands {\n"+copy+"}\n@MainActor\n"+sheet)
PY
xcrun swiftc -swift-version 5 -parse-as-library \
    -I "$tmp" -L "$tmp" -lCraEngine "${CRACORE[@]}" \
    Sources/Cra/UI/Easel/EaselCanvasView.swift Sources/Cra/UI/Easel/EaselCards.swift \
    Sources/Cra/UI/Windows/CaptureEditing.swift Sources/Cra/UI/Windows/CaptureEditor.swift \
    Sources/Cra/UI/ReduceMotion.swift Sources/Cra/Services/PageScript.swift \
    Tests/EaselCanvasSupport/AppServices.swift "$tmp/CaptureOverlay.swift" "$tmp/Destinations.swift" \
    "$fixture/Checks.swift" -o "$tmp/capture"
"$tmp/capture" "$@"
if [ -n "${PI_CAPTURE_EVIDENCE:-}" ]; then
    mkdir "$PI_CAPTURE_EVIDENCE"
    cp "$CRA_DATA_DIR"/*.png "$PI_CAPTURE_EVIDENCE/"
fi
