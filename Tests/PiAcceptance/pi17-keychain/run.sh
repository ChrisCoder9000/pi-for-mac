#!/bin/bash
# Opt-in local test. Only disposable marker values enter a fresh device-local namespace.
set -euo pipefail
cd "$(dirname "$0")/../../.."
: "${PI_TEST_IDENTITY:?Choose a Developer ID signing identity for this fixture}"
tmp=$(mktemp -d /tmp/pi-keys.XXXXXX)
uuid=$(uuidgen | tr '[:upper:]' '[:lower:]')
app="$tmp/Probe.app"
bin="$app/Contents/MacOS/Probe"
dirty=0
cleanup() {
  if [[ "$dirty" = 1 ]]; then
    "$bin" "$uuid" clean || true
    "$bin" "$uuid" empty || { echo "Check test namespace local.pi.fixture.keys.$uuid in $tmp" >&2; exit 1; }
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT
mkdir -p "$app/Contents/MacOS"
plutil -create xml1 "$app/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string "local.pi.fixture.keys.$uuid" "$app/Contents/Info.plist"
plutil -insert CFBundleExecutable -string Probe "$app/Contents/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$app/Contents/Info.plist"
xcrun swiftc -parse-as-library Sources/Cra/Services/PiAIProvider.swift Tests/PiAcceptance/pi17-keychain/Probe.swift -o "$bin"
codesign --sign "$PI_TEST_IDENTITY" --options runtime --timestamp=none "$app"
codesign --verify --strict "$app"
"$bin" "$uuid" empty
dirty=1
if [[ "${1:-}" = --expect-denied ]]; then
  "$bin" "$uuid" denied
else
  for stage in insert rotate relaunch clean empty; do "$bin" "$uuid" "$stage"; done
fi
dirty=0
