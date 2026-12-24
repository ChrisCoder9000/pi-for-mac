#!/bin/bash
# Compile the production ordering code without opening a browser, reading a live
# desktop or displaying a window. Only synthetic window identifiers enter the checks.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
work=$(mktemp -d "$PWD/build/pi-little-stack.XXXXXX")
trap 'rm -rf "$work"' EXIT
source scripts/harness-cracore.sh
# Check the actual AppKit signatures and closure isolation separately from the
# fake window doubles used to execute the exact same controller methods below.
python3 -I -B - "$work" <<'PY'
from pathlib import Path
import sys
ui=Path('Sources/Cra/UI/Windows')
root=Path(sys.argv[1])
source=(ui/'LittleWindowController.swift').read_text()
methods=source[source.index('    var openingStackID:'):source.index('    /// Cra coming forward for a link raises the browser window')]
checks=source[source.index('    func putBrowserWindowsBackOnceShown()'):source.index('    /// The page window is an ordinary window')]
if checks.count('settleOpeningStack()') != 2 or 'openingStackID = nil' not in (ui/'LittleWindowController+Delegates.swift').read_text():
    raise SystemExit('Check foreground, background and close paths')
(root/'RealSignatures.swift').write_text('''import AppKit
import CraCore
extension StackedWindow {
    static func onScreen() -> [StackedWindow] { [] }
}
@MainActor final class App {
    var littleWindows = [LittleWindowController]()
    var mainWindows = [LittleWindowController]()
}
@MainActor final class LittleWindowController: NSWindowController {
    let app = App()
    var isIncognito = false, isPeek = false, promoted = false
'''+methods+'\n}\n')
(root/'FakeController.swift').write_text('import Foundation\nimport CraCore\n@MainActor final class SampleController: SampleBase {\n'+methods.replace('    private func ', '    func ')+'\n}\n')
PY
xcrun swiftc -swift-version 5 -typecheck "${CRACORE[@]}" Sources/Cra/UI/Windows/PiLittleWindowStack.swift "$work/RealSignatures.swift"
echo 'PASS Little Window actual AppKit ordering signatures, show and close hooks'
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/UI/Windows/PiLittleWindowStack.swift "$work/FakeController.swift" \
    Tests/PiLittleWindowStackTests.swift -o "$work/check"
export HOME="$work" CFFIXED_USER_HOME="$work" CRA_DATA_DIR="$work" PI_DATA_DIR="$work"
"$work/check"
