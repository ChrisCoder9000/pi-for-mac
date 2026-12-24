#!/bin/bash
# New routing checks use the same pane, DOM, console and request assertions as Preview 9.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
work="$(mktemp -d "$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)/pi10-network.XXXXXXXX")"
echo "Network checks in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
python3 -IS - "$work/Tests/Scenarios" <<'PY'
from pathlib import Path
import json,sys
source=Path('Tests/PiAcceptance/pi9-inspect/panes.scenario.in').read_text()
assert source.count('cra://action/networkPanel')==1
for side,other in [('left','right'),('right','left')]:
 s=source.replace('@pane@',side).replace('@other@',other).replace('@focus@','cra://action/focusPaneLeft' if side=='left' else '')
 key='N,45,1703936'
 if side=='right':
  prefix='seed keybindings.json '
  seed=next(l for l in s.splitlines() if l.startswith(prefix))
  settings=json.loads(seed[len(prefix):])
  settings['networkPanel']=[{'key':'y','modifiers':1835008,'priority':'overrideWebView'}]
  s=s.replace(seed,prefix+json.dumps(settings))
  key='y,16,1835008'
 s=s.replace('cra://action/networkPanel','cra://debug?key='+key+'&page=1&devtools=1')
 Path(sys.argv[1],'pi10-network-'+side+'.scenario').write_text(s)
PY
cd "$work"
if [[ $# == 0 ]];then set -- left right;fi
for side in "$@"; do
 name=pi10-network-$side
 bash test-local.sh "$name"
 grep -Fq "AfterClose?n=${side}trueKeyZ" "build/scenarios/$name/stdout.log"
 echo "PASS $side inspector released keyboard focus"
done
