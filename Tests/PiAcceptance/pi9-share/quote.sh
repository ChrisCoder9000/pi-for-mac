#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi9-share
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-quote-cancel.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" PI_DATA_DIR="$tmp" CRA_DATA_DIR="$tmp"
python3 -I -S - "$tmp" <<'PY'
from pathlib import Path
import sys
tmp=Path(sys.argv[1])
# Use the actual selection controller with inert window support. Retain the
# SwiftUI row's closures verbatim and collect its actions through test buttons.
src=Path('Sources/Cra/UI/Windows/PiQuote.swift').read_text()
model,view=src.split('private struct PiQuoteView: View {')
row=view.split('HStack {',1)[1].split('}.padding(24)',1)[0].rsplit('}',1)[0]
review=view.split('let reviewed = ',1)[1].splitlines()[0]
assert 'Button("Cancel", action: close)' in row
assert 'Text(quote.text)' in view and 'Text(verbatim: reviewed.page)' in view and 'Text(verbatim: reviewed.jump)' in view
assert '@State private var includeDetails = false' in view
support=Path('Tests/PiOfflineQuoteTests.swift').read_text().split('@main @MainActor enum OfflineQuoteChecks')[0]
code='import CoreGraphics\n' + support + '\n' + model[model.index('struct PiQuote {'):] + '''
@MainActor extension PiQuoteView {
    var failed: Bool {
        get { false }
        nonmutating set { fatalError("Unexpected write failure") }
    }
    func installActions(includeDetails: Bool) {
        let reviewed = ''' + review + '\n' + row + '\n    }\n}\n'
(tmp/'Controller.swift').write_text(code)
PY
cp "$fixture/Quote.in" "$tmp/Checks.swift"
xcrun swiftc -swift-version 5 -parse-as-library Packages/CraCore/Sources/CraCore/CleanURL.swift \
  "$tmp/Controller.swift" "$tmp/Checks.swift" -o "$tmp/t"
nm -u "$tmp/t" > "$tmp/symbols"
if grep -E 'CKContainer|URLSession|NWConnection|_SecItem|_NSPasteboard' "$tmp/symbols"; then exit 8; fi
"$tmp/t"
