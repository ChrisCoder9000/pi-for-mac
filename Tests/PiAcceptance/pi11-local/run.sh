#!/bin/bash
# Keep the original assertions with Pi labels and a reproducible sidebar pointer.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
run="$(mktemp -d "$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)/pi11-local.XXXXXX")"
mkdir -p "$run/Tests/Scenarios" "$run/logs"
cp -R scripts test-local.sh "$run/"
cp -R Tests/Fixtures Tests/Snapshots "$run/Tests/"
python3 -I - "$run" <<'PY'
from pathlib import Path
import sys
prefix='arg --disable-background-networking\narg --host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost\n'
for name,before,after,times in [
 ('settings-extension-group-titles','Added to Cra','Added to Pi',1),
 ('floating-sidebar-quit-sheet-hides','Quit Cra','Quit Pi',1),
 ('floating-sidebar-sheet-blank-window','Quit Cra','Quit Pi',1),
 ('library-gift','Share Cra with a friend','Share Pi with a friend',2)]:
 src=Path('Tests/Scenarios')/(name+'.scenario')
 lines=src.read_text().splitlines(True)
 modified=[s.replace(before,after) if s.startswith('expect-log ') else s for s in lines]
 assert sum(a!=b for a,b in zip(lines,modified))==times
 if name == 'floating-sidebar-quit-sheet-hides':
  # The edge timer polls the pointer independently of incoming hover events.
  # Rest a synthetic pointer at the edge until the quit sheet arrives.
  # Leave automatic hiding, both sidebar assertions and the 50 ms limit intact.
  i = modified.index('cra://debug?floatingSidebar=1\n')
  modified[i:i] = ['cra://debug?floatingSidebar=restPointerEdge\n',
                   'expect-log floating sidebar rest pointer: at the edge\n']
 (Path(sys.argv[1])/'Tests/Scenarios'/('pi11-'+src.name)).write_text(prefix+''.join(modified))
PY
cd "$run"
echo "Local labels in $run"
status=0
for n in Tests/Scenarios/*.scenario; do
 caseName="$(basename "$n" .scenario)"
 if bash test-local.sh "$caseName" > "logs/$caseName.log" 2>&1;then echo "PASS $caseName";else echo "FAIL $caseName"; status=1;fi
done
exit "$status"
