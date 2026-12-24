# Offscreen canvas build shared by the Easel verification scripts. Source after setting p to the test directory.
mkdir -p build
temp="$(mktemp -d "$PWD/build/pi-easels.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
export HOME="$temp" TMPDIR="$temp" CFFIXED_USER_HOME="$temp" CRA_DATA_DIR="$temp" PI_DATA_DIR="$temp"
source scripts/harness-cracore.sh
# The canvas runs offscreen. The browser bridge is inert and no test reads or writes the general pasteboard.
python3 -I -S - "$temp" <<'EOT'
from pathlib import Path
import sys
ui=Path("Sources/Cra/UI/Easel/EaselCanvasView.swift").read_text()
ui=ui.replace("NSPasteboard.general", "canvasTestBoard")
ui+="\n@MainActor let canvasTestBoard = NSPasteboard.withUniqueName()\n"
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
fetch=Path("Sources/Cra/UI/Easel/EaselServices.swift").read_text()
player=fetch[fetch.index("@MainActor\nfinal class EaselVideoView"):fetch.index("extension EaselLivePage: EaselLive {}")]
a=fetch.index("enum EaselLinkFetcher {")
b=fetch.index("\n}",a)+2
(tmp/"Fetcher.swift").write_text("import AppKit\nimport CraCore\nimport WebKit\n"+player+fetch[a:b]+"\n")
EOT
cp Tests/EaselCanvasSupport/BrowserBridge.h Sources/CraEngine/include/CraEngine.h "$temp/"
cp Tests/EaselCanvasSupport/BrowserBridge.m "$temp/BrowserBridge.m"
if [[ -f "$p/Drag.h" ]]; then
    cat "$p/Drag.h" >> "$temp/BrowserBridge.h"
    cat "$p/Drag.m" >> "$temp/BrowserBridge.m"
fi
printf 'module CraEngine { header "BrowserBridge.h" export * }\n' > "$temp/module.modulemap"
xcrun clang -fobjc-arc -Wno-incomplete-implementation -Wno-protocol -Wno-objc-property-implementation \
   -I "$temp" -c "$temp/BrowserBridge.m" -o "$temp/bridge.o"
xcrun swiftc -I "$temp" -swift-version 5 -parse-as-library "${CRACORE[@]}" \
  "$temp/EaselCanvasView.swift" Sources/Cra/UI/Easel/{EaselCards,EaselArchive}.swift \
  Sources/Cra/UI/Windows/{CaptureEditing,CaptureEditor}.swift Sources/Cra/UI/ReduceMotion.swift \
  Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/PiDocumentArchive.swift \
  Sources/Cra/UI/Easel/EaselBrowser.swift "$temp/Bridge.swift" "$temp/bridge.o" "$temp/Fetcher.swift" "$p/Canvas.swift" -o "$temp/check"
