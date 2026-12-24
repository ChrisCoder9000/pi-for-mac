#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
p=Tests/PiAcceptance/pi6-easel
mkdir -p build
temp="$(mktemp -d "$PWD/build/pi-easels.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/Library/Caches/ms-playwright}"
export HOME="$temp" TMPDIR="$temp" CFFIXED_USER_HOME="$temp" CRA_DATA_DIR="$temp" PI_DATA_DIR="$temp"
source scripts/harness-cracore.sh
# This offscreen test drives the context menu. Supply false for the unrelated Paste
# validation so opening it never reads the system clipboard.
python3 -I -S - "$temp" <<'EOT'
from pathlib import Path
import sys
ui=Path("Sources/Cra/UI/Easel/EaselCanvasView.swift").read_text()
a=ui.index("    var canPaste: Bool {")
b=ui.index("    func canvasMenu(",a)
ui=ui[:a]+"    var canPaste: Bool { false }\n\n"+ui[b:]
(Path(sys.argv[1])/"EaselCanvasView.swift").write_text(ui)
# Provide the existing in-process engine adapter. The file receives the same
# boolean save result that the app's recovery routine checks.
tmp=Path(sys.argv[1])
bridge=Path("Tests/EaselCanvasSupport/BrowserServices.swift").read_text()
a=bridge.index("    func saveNow(")
b=bridge.index("\n",a)
bridge=bridge[:a]+"""    @discardableResult func saveNow(_ value:T) -> Bool {
        do { try JSONEncoder().encode(value).write(to: url); return true } catch { return false }
    }"""+bridge[b:]
source=Path("Sources/Cra/UI/Recovery/PiDocumentRecovery.swift").read_text()
a=source.index("    static func saveBoard(")
b=source.index("\n}",a)
bridge+="\n@MainActor enum PiDocumentRecovery {\n"+source[a:b]+"\n}\n"
(tmp/"Bridge.swift").write_text(bridge)
EOT
cp Tests/EaselCanvasSupport/BrowserBridge.h Sources/CraEngine/include/CraEngine.h "$temp/"
printf 'module CraEngine { header "BrowserBridge.h" export * }\n' > "$temp/module.modulemap"
xcrun clang -fobjc-arc -Wno-incomplete-implementation -Wno-protocol -Wno-objc-property-implementation \
   -I "$temp" -c Tests/EaselCanvasSupport/BrowserBridge.m -o "$temp/bridge.o"
xcrun swiftc -I "$temp" -swift-version 5 -parse-as-library "${CRACORE[@]}" \
  "$temp/EaselCanvasView.swift" Sources/Cra/UI/Easel/{EaselCards,EaselArchive}.swift \
  Sources/Cra/UI/Windows/{CaptureEditing,CaptureEditor}.swift Sources/Cra/UI/ReduceMotion.swift \
  Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/PiDocumentArchive.swift \
  Sources/Cra/UI/Easel/EaselBrowser.swift "$temp/Bridge.swift" "$temp/bridge.o" "$p"/Checks.swift -o "$temp/check"
export PI_EASEL_FIXTURE="$temp/gallery"
"$temp/check" "$temp"
"$temp/check" "$temp" reopen
if [ -n "${PI_PLAYWRIGHT_CORE:-}" ]; then node "$p/offline.js" "$temp/gallery"; fi
