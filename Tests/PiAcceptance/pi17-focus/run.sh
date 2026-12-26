#!/bin/bash
# B03. The browser test driver delivers shortcuts only inside its own Pi process.
# No hardware events or system pasteboard. Require the temporary display.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd)"
cd "$suite/../../.."
test "${CRA_TEST_SCREEN:-}" = 'Cra Test Display'
export CRA_APP="${CRA_APP:-$PWD/build/Pi.app}"
work="$(mktemp -d "${PI_TEST_ROOT:-/tmp}/pi-focus.XXXXXX")"
echo "Focus checks in $work"
mkdir -p "$work"/{home,tmp,Tests/Scenarios}
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
python3 -IBS - "$suite" "$work" <<'PY'
from pathlib import Path
import mmap,subprocess,sys,uuid
suite,work = map(Path,sys.argv[1:])
sys.path.insert(0,str(suite.parent/'pi16-windows'))
import session
for binary in (session.exe, session.app/'Contents/Frameworks/Cra Framework.framework/Cra Framework'):
    with binary.open('rb') as f, mmap.mmap(f.fileno(),0,access=mmap.ACCESS_READ) as app:
        if app.find(b'CRA_TEST_PASTEBOARD')<0:
            raise RuntimeError("Named clipboard support required")
p=work/'scripts/scenario.sh'
s=p.read_text()
needle='CRA_DATA_DIR="$APP_DATA" CRA_COMMAND_FILE="$CMD"'
assert s.count(needle) == 1
p.write_text(s.replace(needle,'PI_TEST_FOREGROUND=1 PI_DATA_DIR="$APP_DATA" '+needle))
for source,mode in [('pi8-find','reverse-key'),('pi9-edit','fields'),('pi9-edit','styled')]:
    scenario=subprocess.check_output([sys.executable,'-IS',str(suite.parent/source/'scenario.py'),mode],text=True)
    if 'env CRA_TEST_PASTEBOARD=' not in scenario:
        scenario='env CRA_TEST_PASTEBOARD=local.pi.synthetic.focus.'+uuid.uuid4().hex+'\n'+scenario
    assert 'env CRA_TEST_PASTEBOARD=local.pi.synthetic.' in scenario
    marker='wait 1\n'
    assert marker in scenario
    scenario=scenario.replace(marker,marker+'''cra://debug?mainFrame=100,0,1100,720
cra://debug?activate=1
wait 1
click page-top
wait 0.6
cra://debug?keyMismatch=before
expect-log key window before: app says main, window says key
''',1)
    scenario+='''cra://debug?keyMismatch=after
expect-log key window after: app says main, window says key
reject-log fault:
'''
    (work/'Tests/Scenarios'/('pi17-'+mode+'.scenario')).write_text(scenario)
PY
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/tmp/"
cd "$work"
if [[ $# = 0 ]]; then set -- reverse-key fields styled; fi
for mode; do
    case "$mode" in reverse-key|fields|styled) ;; *) exit 2;; esac
    bash test-local.sh "pi17-$mode"
done
