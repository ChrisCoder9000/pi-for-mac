#!/bin/bash
# Render the actual updater window without network, Sparkle, or a browser profile.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
root="$(cd "$suite/../../.." && pwd -P)"
out="$(mkdir -p "${1:-$root/build/pi13-ui}" && cd "${1:-$root/build/pi13-ui}" && pwd -P)"
work="$(mktemp -d "${TMPDIR:-/tmp}/pi13-ui.XXXXXX")"
trap 'rm -rf "$work"' EXIT
contents="$work/Preview.app/Contents"
mkdir -p "$work/home" "$contents/MacOS" "$contents/Resources"
icon="$root/build/Pi.app/Contents/Resources/AppIcon.icns"
[[ -s "$icon" ]] || icon="$root/build/app-icon/AppIcon.icns"
[[ -s "$icon" ]] || { echo "Build Pi first to generate AppIcon.icns." >&2; exit 1; }
cp "$icon" "$contents/Resources/AppIcon.icns"
cp "$root/resources/PiChangelog.txt" "$contents/Resources/"
version=$(sed -n 's/^export .* CRA_VERSION=\([0-9.]*-pi\.[0-9]*\)$/\1/p' "$root/build-local.sh")
[[ "$version" =~ ^[0-9.]+-pi\.[0-9]+$ ]]
build=202612251312
plist="$root/build/Pi.app/Contents/Info.plist"
if [[ -f "$plist" && "$(plutil -extract CFBundleShortVersionString raw "$plist")" == "$version" ]]; then
    build=$(plutil -extract CFBundleVersion raw "$plist")
fi
cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Preview</string>
<key>CFBundleIdentifier</key><string>local.pi.update-window-test</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>CFBundleVersion</key><string>$build</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>LSBackgroundOnly</key><true/>
</dict></plist>
PLIST
sed '/^import CraCore$/d' "$root/Sources/Cra/UI/Updates/UpdaterWindow.swift" > "$work/UpdaterWindow.swift"
cp "$suite/Render.in" "$work/Test.swift"
xcrun swiftc -parse-as-library "$work/Test.swift" "$work/UpdaterWindow.swift" \
  "$root/Sources/Cra/UI/Windows/DialogClick.swift" -o "$contents/MacOS/Preview"
HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/" CRA_COMMAND_FILE="$work/no-commands" \
  "$contents/MacOS/Preview" "$out" -AppleLanguages '(en)' -AppleLocale en_US
