#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"/../../..
source scripts/harness-cracore.sh
suite=Tests/PiAcceptance/pi20-settings
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi20-preferences.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
ui=Sources/Cra/UI/Settings
python3 -IB "$suite/prepare.py" "$tmp/IconPicker.swift" > "$tmp/Panes.swift"
cp "$suite/Checks.in" "$tmp/Checks.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$ui"/SettingsKit.swift "$tmp"/*.swift -o "$tmp/probe"
for locale in en tr; do
    mkdir -p "$tmp/$locale/Library"
    HOME="$tmp/$locale" CFFIXED_USER_HOME="$tmp/$locale" CRA_DATA_DIR="$tmp/$locale" PI_DATA_DIR="$tmp/$locale" TMPDIR="$tmp/" \
      /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' \
      "$tmp/probe" "$locale" -AppleLanguages "($locale)"
done
