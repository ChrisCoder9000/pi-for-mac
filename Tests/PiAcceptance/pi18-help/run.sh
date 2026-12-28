#!/bin/bash
# Test Pi’s user-visible Help and About controls offscreen. Each pass gets
# a disposable home and the dialogs cannot open an external site or file.
set -euo pipefail
cd "$(dirname "$0")"/../../..
fixture=Tests/PiAcceptance/pi18-help
source scripts/harness-cracore.sh
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-help.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
contents="$tmp/Pi.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources/licenses"
cp -R resources/l10n "$contents/Resources/"
python3 -IB scripts/l10n.py infoplist resources/Info.plist "$contents/Resources"
python3 -IB "$fixture/audit.py" "$contents"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" Sources/Cra/App/PiHelp.swift \
    Sources/Cra/UI/Windows/PiAboutPanel.swift "$fixture/Checks.swift" -o "$contents/MacOS/Pi"
for locale in en tr; do
    mkdir -p "$tmp/$locale/Library"
    HOME="$tmp/$locale" CFFIXED_USER_HOME="$tmp/$locale" \
      /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' \
        "$contents/MacOS/Pi" "$locale"
done
