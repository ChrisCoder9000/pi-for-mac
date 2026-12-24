#!/bin/bash
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
sourceRoot="$PWD"
export CRA_APP="$(cd "${CRA_APP:-$sourceRoot/build/Pi.app}" && pwd -P)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
plutil -extract CFBundleShortVersionString raw "$CRA_APP/Contents/Info.plist"
mkdir -p build
work="$(mktemp -d "${PI_BROWSER_ROOT:-$sourceRoot/build}/pi9-library.XXXXXX")"
echo "B11 results in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
cp "$suite"/pi9-download-rename.scenario Tests/Scenarios/downloads-tray-screenshots-need-media.scenario "$work/Tests/Scenarios/"
cd "$work"
python3 -IS - <<'PY'
from pathlib import Path
src=Path('scripts/scenario.sh')
s=src.read_text()
a=s.index('    wait) sleep "$2" ;;')
s=s[:a]+'''    pi-nine-rename)
      cp "$DATA/home/Downloads/Swatch.png" "$OUT/before.png" || problem "Missing saved file"
      cp "$DATA/drag.png" "$OUT/row.png" || problem "Missing drag preview"
      mv "$DATA/home/Downloads/Swatch.png" "$DATA/home/Downloads/Elsewhere.png" || problem "Cannot rename fixture"
      sleep 1 ;;
    pi-nine-restore)
      mv "$DATA/home/Downloads/Elsewhere.png" "$DATA/home/Downloads/Swatch.png" || problem "Cannot put fixture back"
      sleep 1 ;;
    pi-nine-export)
      cp "$DATA/home/Downloads/Swatch.png" "$OUT/after.png" || problem "Hiding the file deleted it" ;;
'''+s[a:]
src.write_text(s)
PY
bash test-local.sh pi9-download-rename downloads-tray-screenshots-need-media
python3 -IS - <<'PY'
from pathlib import Path
import base64, re, struct
folder=Path('build/scenarios/pi9-download-rename')
original=Path('Tests/Fixtures/Pages/downloads.html').read_text()
img=base64.b64decode(re.search('data:image/png;base64,([^"]+)',original).group(1))
assert (folder/'before.png').read_bytes()==(folder/'after.png').read_bytes()==img
row=(folder/'row.png').read_bytes()
assert row[:8]==b'\x89PNG\r\n\x1a\n'
width,height=struct.unpack('>II',row[16:24])
assert height in (48,96) and width>height*2
print('PASS B11 original bytes after external rename, hide and relaunch. Drag preview',width,height)
PY
