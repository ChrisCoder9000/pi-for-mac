#!/bin/bash
# Keep Pi's reporting guards and the production scheduler. Stop at storage,
# notification, browser and crash dialog boundaries. No app is launched.
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi20-diagnostics
source scripts/harness-cracore.sh
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-disabled.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
python3 -IBS - "$tmp/Reporter.swift" <<'PY'
from pathlib import Path
import sys
src = Path("Sources/Cra")
s = (src / "Services/SharingService.swift").read_text()
assert "URLSession" not in s and "URLRequest" not in s
assert s.count("done(false)") == 1
# Replace dialog and manual TextEdit actions only. Instrument the sole post
# function, including a positive control call that must still fail closed.
s = s[:s.index("    private func ask(")] + """
    private func ask(_ reports: [(name: String, data: Data)]) { fatalError("unexpected crash dialog") }
    private(set) var attempts = 0
    func testPost(_ done: @escaping @MainActor (Bool) -> Void) {
        post(Data(), to: URL(string: "https://disabled.invalid/")!, done: done)
    }
""" + s[s.index("    private func post("):].replace("done(false)", "attempts += 1; done(false)")
assert "NSWorkspace" not in s and "NSPasteboard" not in s
assert "SharingService.shared.start(store: store, clock: composition.clock)" in (src / "App/AppDelegate.swift").read_text()
Path(sys.argv[1]).write_text(s)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/Services/Scheduler.swift Tests/Support/ManualScheduler.swift \
    "$fixture/Checks.swift" "$tmp/Reporter.swift" -o "$tmp/review"
nm -u "$tmp/review" >"$tmp/symbols"
if grep -E 'CKContainer|URLSession|_SecItem|_NSPasteboard' "$tmp/symbols"; then exit 8; fi
mkdir -p "$tmp/home/Library/Logs/DiagnosticReports"
HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" TMPDIR="$tmp/" \
    /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' "$tmp/review"
