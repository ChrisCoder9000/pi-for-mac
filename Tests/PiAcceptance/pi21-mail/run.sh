#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
source scripts/harness-cracore.sh
suite=Tests/PiAcceptance/pi21-mail
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi21-mail.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
# Compile the complete inbox view and its style. No provider, hover controller,
# window, profile, fetcher or account is included in this rendering harness.
python3 -IS - > "$tmp/Card.swift" <<'PY'
from pathlib import Path
src = Path("Sources/Cra/UI/Sidebar/FavoritePreviewCard.swift").read_text()
print("import SwiftUI\nimport AppKit\nimport CraCore")
print("private enum SystemAppearance { static let shared = Stub()\nstruct Stub { let isDark = true } }")
print(src[src.index("private enum CardStyle {"):src.index("/// A signed-out")])
print(src[src.index("private struct RoundButton:"):src.index("/// Recent pages on Linear")])
print(src[src.index("private struct MailRow:"):src.index("struct CalendarPreviewView:")])
PY
cat "$suite/Checks.in" >> "$tmp/Card.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$tmp/Card.swift" -o "$tmp/check"
mkdir "$tmp/home"
HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" CRA_DATA_DIR="$tmp/home" PI_DATA_DIR="$tmp/home" \
    /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' \
    "$tmp/check" docs/screenshots/arc-gmail-preview-empty.png -AppleLanguages "(en)"
