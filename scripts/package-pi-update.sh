#!/bin/bash
# Prepare one release for GitHub and the Pi site. Never publish from this script.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# -eq 1 ]] || { echo "Usage: $0 output-directory" >&2; exit 2; }
app="$PWD/build/Pi.app"
plist="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
out=$(mkdir -p "$1" && cd "$1" && pwd -P)
zip=Pi-for-Mac-arm64.zip
dmg=Pi-for-Mac-arm64.dmg
for file in "$zip" "$dmg" arm64.xml SHA256SUMS.txt; do
    if [[ -e "$out/$file" ]]; then echo "Already exists at $out/$file" >&2; exit 1; fi
done
bash scripts/test-pi-isolation.sh "$plist"
bash scripts/package-pi.sh "$app" "$out"
ditto -c -k --keepParent "$app" "$out/$zip"
python3 scripts/pi-appcast.py --app "$app" --archive "$out/$zip" --output "$out/arm64.xml" \
    --url "https://github.com/ChrisCoder9000/pi-for-mac/releases/download/v$version/$zip"
(
    cd "$out"
    shasum -a 256 "$zip" "$dmg" arm64.xml > SHA256SUMS.txt
    shasum -a 256 -c SHA256SUMS.txt
)
