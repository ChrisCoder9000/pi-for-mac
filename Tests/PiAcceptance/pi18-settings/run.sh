#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"/../../..
source scripts/harness-cracore.sh
suite=Tests/PiAcceptance/pi18-settings
work="$(mktemp -d /private/tmp/pi18-settings.XXXXXX)"
trap 'rm -rf "$work"' EXIT
out="${1:-$work}"
mkdir -p "$out" "$work/home"
ui=Sources/Cra/UI/Settings
python3 -IB "$suite/fixture.py" > "$work/Check.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$ui"/../SpaceMenuTitle.swift "$ui"/{PiClassicSettings,SettingsKit,KeepActiveSitesView,ShareAcrossProfilesSheet,AirTrafficControlView,QuickActionsView}.swift "$work/Check.swift" -o "$work/check"
mkdir -p "$work/Pi.app/Contents/MacOS"
mv "$work/check" "$work/Pi.app/Contents/MacOS/Pi"
plutil -create xml1 "$work/Pi.app/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string local.pi.desktop "$work/Pi.app/Contents/Info.plist"
plutil -insert CFBundleExecutable -string Pi "$work/Pi.app/Contents/Info.plist"
plutil -insert LSUIElement -bool YES "$work/Pi.app/Contents/Info.plist"
for lang in tr en; do
    mkdir -p "$work/$lang"
    HOME="$work/$lang" CFFIXED_USER_HOME="$work/$lang" CRA_DATA_DIR="$work/$lang" PI_DATA_DIR="$work/$lang" TMPDIR="$work/" \
       /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' "$work/Pi.app/Contents/MacOS/Pi" "$lang" "$out" -AppleLanguages "($lang)"
done
