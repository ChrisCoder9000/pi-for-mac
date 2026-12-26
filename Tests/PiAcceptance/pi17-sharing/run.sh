#!/bin/bash
# The default only lays out the SwiftUI reviews offscreen. --picker requires
# scripts/virtual-display.sh and refuses to present on the real desktop.
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi17-sharing
source scripts/harness-cracore.sh
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-picker.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
python3 -I -S - "$tmp" <<'PY'
from pathlib import Path
import sys
tmp=Path(sys.argv[1])
ui=Path("Sources/Cra/UI")
member=(ui/'Settings/MemberCardView.swift').read_text()
preview=member[member.index('struct MemberCardSharePreview: View'):member.index('/// The card and Arc')]
face=member[member.index('struct MemberCardFace: View'):member.index('/// '+chr(96)+'cra://debug?memberCardHover=')]
assert 'MemberCardSharePreview(image: image) { showingPreview = false }' in member
assert 'displayed name and date' in preview and 'does not invite anyone' in preview
(tmp/'Card.swift').write_text('import AppKit\nimport SwiftUI\n'+preview+face)
quote=(ui/'Windows/PiQuote.swift').read_text()
model=quote.split('@MainActor\nextension MainWindowController')[0]
view=quote[quote.index('private struct PiQuoteView: View'):].removeprefix('private ')
(tmp/'Quote.swift').write_text(model+view)
PY
cp "$fixture/Checks.in" "$tmp/Checks.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/UI/Windows/PiReviewedShareButton.swift "$tmp/"*.swift -o "$tmp/review"
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
# Allow AppKit IPC to the window server but deny outbound IP in this process.
exec_policy='(version 1)(allow default)(deny network-outbound (remote ip "*:*"))'
/usr/bin/sandbox-exec -p "$exec_policy" "$tmp/review" "$@"
