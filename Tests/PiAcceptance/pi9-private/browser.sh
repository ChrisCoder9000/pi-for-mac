#!/bin/bash
set -euo pipefail
umask 077
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
plutil -extract CFBundleShortVersionString raw "$CRA_APP/Contents/Info.plist"
root="${PI_TEST_ROOT:-$PWD/build}"
mkdir -p "$root"
work="$(mktemp -d "$(cd "$root" && pwd -P)/pi9-private.XXXXXX")"
echo "Private test results in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home" "$work/Tests/Fixtures/Pages" "$work/Tests/Fixtures/Arc"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp "$suite"/pi9-private-*.scenario Tests/Scenarios/download-incognito-stays.scenario "$work/Tests/Scenarios/"
cd "$work"
python3 -IS - <<'PY'
from pathlib import Path
import re,zipfile
t=Path('test-local.sh')
runner=t.read_text()
assert 'if env HOME=' in runner
t.write_text(runner.replace('if env HOME=', 'if env CRA_SCENARIO_DATA="$PWD/build/qa/${name/pi9-private-search/pi9-private-export}-profile" HOME='))
f=Path('scripts/scenario.sh')
s=f.read_text()
base=Path('Tests/Fixtures')
for directory in re.findall(r'cat "\$FIXTURES/([A-Za-z0-9]+)/ID"',s):
    (base/directory).mkdir(exist_ok=True)
    (base/directory/'ID').write_text('a'*32+'\n')
(base/'Pages/page.html').write_text('<!DOCTYPE html><title>Local fixture</title><p>Local fixture</p>')
with zipfile.ZipFile(base/'Pages/pack.zip','w') as archive:
    archive.writestr('sample.txt','Pi private fixture')
a=s.index('    wait) sleep "$2" ;;')
s=s[:a]+'''    pi-nine-snapshot)
      mkdir -p "$OUT/checkpoints/$2"
      for name in sidebar.json data-export.md downloads.json settings.json archive.json archive-recent.json windows.json history.json commandbar.json; do
        if [ -f "$DATA/$name" ]; then cp "$DATA/$name" "$OUT/checkpoints/$2/"; fi
      done
      if [ -f "$DATA/data-export.md" ]; then rm "$DATA/data-export.md"; fi ;;
'''+s[a:]
f.write_text(s)
PY
if [[ $# == 0 ]]; then set -- pi9-private-export pi9-private-search download-incognito-stays; fi
bash test-local.sh "$@"
