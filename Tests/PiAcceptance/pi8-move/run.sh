#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
sourceRoot="$PWD"
app="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test -x "$app/Contents/MacOS/Pi"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
unset PI_DATA_DIR CRA_DATA_DIR CRA_ARC_DIR CRA_DIA_DIR CRA_SCENARIO_SCREEN CRA_FLAGS CRA_MCP_ENABLED CRA_SHARING_ENDPOINT
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
testRoot="$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)"
[ "$#" -gt 0 ] || set -- single split folder batch little
for mode; do
    case "$mode" in single|split|folder|batch|little) ;; *) echo "Unexpected scenario" >&2; exit 2 ;; esac
    run="$(mktemp -d "$testRoot/pi8-$mode.XXXXXX")"
    echo "Testing $mode in $run"
    cd "$run"
    export CRA_APP="$app" CRA_SCENARIO_DATA="$run/data"
    export HOME="$run/data/home" TMPDIR="$run/" CFFIXED_USER_HOME="$run/data/home" CRA_BUDGETS=report
    mkdir -p "$HOME/Library/Logs/DiagnosticReports" Tests/Scenarios
    cp -R "$sourceRoot/scripts" .
    cp -R "$sourceRoot/Tests/Fixtures" Tests/
    name="pi8-move-$mode"
    python3 -I "$here/scenario.py" "$sourceRoot" "$mode" > "Tests/Scenarios/$name.scenario"
    scripts/scenario.sh "$name" > "$run/run.log" 2>&1 || { tail -18 "$run/run.log"; exit 1; }
    grep -F "$name: passed" "$run/run.log"
    python3 -I "$here/scenario.py" "$sourceRoot" "$mode" verify
done
