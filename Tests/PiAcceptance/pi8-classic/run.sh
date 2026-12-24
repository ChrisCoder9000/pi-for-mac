#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "${PI_SOURCE_ROOT:-$here/../../..}"
src="$PWD"
app="$(cd "${CRA_APP:-$src/build/Pi.app}" && pwd -P)"
mkdir -p "${PI_TEST_ROOT:-$src/build}"
root="$(cd "${PI_TEST_ROOT:-$src/build}" && pwd -P)"
run="$(mktemp -d "$root/classic.XXXXXX")"
echo "Testing in $run"
cd "$run"
mkdir -p Tests/Scenarios
cp -R "$src/scripts" "$src/test-local.sh" .
cp -R "$src/Tests/Fixtures" Tests/
export CRA_APP="$app" CRA_SNAPSHOT_RECORD=1
unset CRA_TEST_INPUT_WINDOW
[ "$#" -gt 0 ] || set -- edge plus default
names=()
for mode; do
    case "$mode" in edge|plus|default) ;; *) exit 2 ;; esac
    name="pi8-classic-$mode"
    names+=("$name")
    python3 -I "$here/scenario.py" "$mode" > "Tests/Scenarios/$name.scenario"
done
bash test-local.sh "${names[@]}" 2>&1 | tee "$run/run.log"
python3 -I "$here/verify.py" "$@" | tee "$run/verification.log"
