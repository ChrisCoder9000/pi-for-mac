#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
sourceRoot="$PWD"
app="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
testRoot="$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)"
run="$(mktemp -d "$testRoot/pi9-edit.XXXXXXXX")"
echo "Isolated editing checks in $run"
# Both the app and its Chromium framework must understand the private
# pasteboard variable. Reject another engine before sending any command.
python3 -I - "$app" <<'PY'
from pathlib import Path
import mmap,sys
app = Path(sys.argv[1]) / 'Contents'
for binary in (app / 'MacOS/Pi',app / 'Frameworks/Cra Framework.framework/Cra Framework'):
    with binary.open('rb') as file, mmap.mmap(file.fileno(),0,access=mmap.ACCESS_READ) as data:
        if data.find(b'CRA_TEST_PASTEBOARD') < 0:
            raise SystemExit('Missing the named pasteboard hook in ' + binary.name)
PY
cd "$run"
mkdir -p Tests/Scenarios
cp -R "$sourceRoot/scripts" "$sourceRoot/test-local.sh" .
cp -R "$sourceRoot/Tests/Fixtures" Tests/
grep -Fq 'app_env+=("$kv")' scripts/scenario.sh
export CRA_APP="$app"
unset CRA_TEST_ACTIVATE CRA_SCENARIO_SCREEN
[ "$#" -gt 0 ] || set -- styled fields
names=()
for mode; do
    case "$mode" in styled|fields) ;; *) echo "Unexpected scenario" >&2; exit 2 ;; esac
    name="pi9-edit-$mode"
    path="Tests/Scenarios/$name.scenario"
    python3 -I "$here/scenario.py" "$mode" > "$path"
    grep -Eq '^env CRA_TEST_PASTEBOARD=local.pi.synthetic.edit.[0-9a-f]{32}$' "$path"
    names+=("$name")
done
bash test-local.sh "${names[@]}" 2>&1 | tee "$run/run.log"
