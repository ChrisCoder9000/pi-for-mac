#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi10-capture
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-destinations.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data"
export CRA_TEST_DOWNLOADS_DIR="$tmp/downloads" CRA_TEST_PASTEBOARD=local.pi.synthetic.pi-ten-destinations
mkdir -p "$CRA_TEST_DOWNLOADS_DIR" "$CRA_DATA_DIR"
python3 -IS - "$tmp" "$fixture" <<'PY'
from pathlib import Path
import sys
tmp=Path(sys.argv[1])
fixtures=Path(sys.argv[2])
import os
windows=Path(os.environ.get("PI_TEST_CAPTURE_SOURCE", "Sources/Cra/UI/Windows"))
commands=(windows/"PageCommands.swift").read_text()
save=commands[commands.index("    static func saveCapture("):commands.index("/// Save Page As's Format")]
save=save.replace('host: PageCommandHost','host: MainWindowController')
share=commands[commands.index("final class CaptureShare:"):]
tabs=(windows/"MainWindowController+Tabs.swift").read_text()
message=tabs[tabs.index('    func sendCaptureViaMessages('):]
message=message[:message.index('\n    }')+6]
message=message.replace('FileManager.default.temporaryDirectory','URL(fileURLWithPath:NSHomeDirectory())')
message=message.replace('func sendCaptureViaMessages(', 'func composeForTesting(')
support=Path("Tests/CaptureOverlaySupport/AppServices.swift").read_text()
support=support.replace('    var captureActions:', '    var exerciseDestinations = false\n    var completions = 0\n    var captureActions:')
support=support.replace('''        captureActions.append(.save);''','''        if exerciseDestinations, let window {
            PageCommands.saveCapture(png, over: window, host: self) { self.completions += 1; done() }
            return
        }
        captureActions.append(.save);''')
support=support.replace('''        captureActions.append(.message);''','''        if exerciseDestinations {
            composeForTesting(png, in: peek, from: window) { self.completions += 1; done() }
            return
        }
        captureActions.append(.message);''')
support += '\n@MainActor enum PageCommands {\n' + save
support += '\n@MainActor extension MainWindowController {\n' + message + '\n}\n@MainActor\n' + share
support=support.replace('NSSharingService','FixtureService')
support += (fixtures/"Service.in").read_text()
assert 'NSSharingService' not in support
(tmp/'AppServices.swift').write_text(support)
test=Path("Tests/CaptureOverlayTests.swift").read_text()
test=test.replace('        checkSaveToLibrary()', '''        checkSaveToLibrary()
        checkDestinations(ordinary: false)
        checkDestinations(ordinary: true)
        checkAttachmentLifecycle()
        for delay in [0.0, 0.05, 0.3, 0.6] {
            checkImmediateEscape(delay,sendEvent:false)
            checkImmediateEscape(delay,sendEvent:true)
        }''')
test += (fixtures/"Integration.in").read_text()
assert '"Pi-Message-"' in message, "This test requires attachment isolation."
(tmp/'CaptureOverlayTests.swift').write_text(test)
PY
sed -e '/^cd /d' -e 's@Tests/CaptureOverlaySupport/AppServices.swift Tests/CaptureOverlayTests.swift@"$tmp/AppServices.swift" "$tmp/CaptureOverlayTests.swift"@' \
    -e '/^CRA_DATA_DIR=/i\
nm -u "$TEST_DIR/capture-tests" > "$tmp/symbols"\
if grep -E "NSSharingService|NSPasteboard|URLSession" "$tmp/symbols"; then exit 8; fi' \
    scripts/test-capture-overlay.sh > "$tmp/compile.sh"
( source "$tmp/compile.sh" )
