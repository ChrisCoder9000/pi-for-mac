#!/bin/bash
# Prepare one release for GitHub and the Pi site. Never publish from this script.
set -euo pipefail
cd "$(dirname "$0")/.."
usage() { echo "Usage: $0 [--notarized BUILD] output-directory" >&2; exit 2; }
candidate=
app="$PWD/build/Pi.app"
if [[ "${1:-}" == --notarized ]]; then
    [[ $# -eq 3 && "$2" =~ ^[1-9][0-9]*$ ]] || usage
    candidate="$PWD/build/pi-developer-id/$2"
    app="$candidate/notary/Pi.app"
    shift 2
fi
[[ $# -eq 1 ]] || usage
plist="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
out=$(mkdir -p "$1" && cd "$1" && pwd -P)
zip=Pi-for-Mac-arm64.zip
dmg=Pi-for-Mac-arm64.dmg
for file in "$zip" "$dmg" arm64.xml SHA256SUMS.txt; do
    if [[ -e "$out/$file" || -L "$out/$file" ]]; then echo "Already exists at $out/$file" >&2; exit 1; fi
done
bash scripts/test-pi-isolation.sh "$plist"
if [[ -n "$candidate" ]]; then
    # Sign the exact ZIP made after stapling. Rebuilding the DMG would lose its own Apple ticket.
    scripts/verify-pi-developer-id.sh "$app"
    xcrun stapler validate "$app"
    xcrun stapler validate "$candidate/dist/$dmg"
    codesign --verify --strict -R="certificate leaf = H\"$PI_DEVELOPER_ID_SHA1\"" "$candidate/dist/$dmg"
    python3 - "$candidate" "$out" "$zip" "$dmg" <<'PY'
import json, plistlib, runpy, shutil, sys
from pathlib import Path
src, out = map(Path, sys.argv[1:3])
app = src / 'notary/Pi.app'
info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
receipt = json.loads((src / 'notary/verified.json').read_text())
pi = runpy.run_path("scripts/pi-appcast.py")
pi["require"](receipt["build"] == src.name == info["CFBundleVersion"], "Wrong notarization build")
for name in sys.argv[3:]:
    source = src / "dist" / name
    with source.open("rb") as stream:
        pi["require"](pi["digest"](stream).hex() == receipt["sha256"][name], f"Changed package: {name}")
    if name.endswith(".dmg"):
        pi["verify_archive"](source, app)
    shutil.copyfile(source, out / name)
    with (out / name).open("rb") as stream:
        pi["require"](pi["digest"](stream).hex() == receipt["sha256"][name], f"Copy differs: {name}")
PY
else
    bash scripts/package-pi.sh "$app" "$out"
    ditto -c -k --keepParent "$app" "$out/$zip"
fi
python3 scripts/pi-appcast.py --app "$app" --archive "$out/$zip" --output "$out/arm64.xml" \
    --url "https://github.com/ChrisCoder9000/pi-for-mac/releases/download/v$version/$zip"
(
    cd "$out"
    shasum -a 256 "$zip" "$dmg" arm64.xml > SHA256SUMS.txt
    shasum -a 256 -c SHA256SUMS.txt
)
