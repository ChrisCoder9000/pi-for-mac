#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
sourceRoot="$PWD"
app="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
testRoot="$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)"
run="$(mktemp -d "$testRoot/pi8-find.XXXXXX")"
echo "Testing Find in $run"
cd "$run"
mkdir -p Tests/Scenarios
cp -R "$sourceRoot/scripts" "$sourceRoot/test-local.sh" .
cp -R "$sourceRoot/Tests/Fixtures" Tests/
export CRA_APP="$app"
[ "$#" -gt 0 ] || set -- fields document reverse-page reverse-key reverse-lowercase website both browser
names=()
for mode; do
    case "$mode" in fields|document|website|both|browser|reverse-key|reverse-lowercase|reverse-page) ;; *) echo "Unexpected scenario" >&2; exit 2 ;; esac
    name="pi8-find-$mode"
    python3 -I "$here/scenario.py" "$mode" > "Tests/Scenarios/$name.scenario"
    names+=("$name")
done
bash test-local.sh "${names[@]}" 2>&1 | tee "$run/run.log"
