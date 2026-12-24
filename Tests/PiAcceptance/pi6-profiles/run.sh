#!/bin/bash
# Browser integration on an entirely disposable home, synthetic profiles and a loopback page.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
root="$(cd "${PI_SOURCE_ROOT:-$here/../../..}" && pwd -P)"
app="$(cd "${CRA_APP:-$root/build/Pi.app}" && pwd -P)"
test -x "$app/Contents/MacOS/Pi"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"
unset PI_DATA_DIR CRA_DATA_DIR CRA_ARC_DIR CRA_DIA_DIR CRA_SCENARIO_SCREEN CRA_FLAGS CRA_MCP_ENABLED CRA_SHARING_ENDPOINT
mkdir -p "${PI_TEST_ROOT:-$root/build}"
run="$(mktemp -d "${PI_TEST_ROOT:-$root/build}/u10.XXXXXX")"
echo "U10 evidence in $run"
cd "$run"
export CRA_APP="$app" CRA_SCENARIO_DATA="$run/data"
export HOME="$run/data/home" TMPDIR="$run/" CFFIXED_USER_HOME="$run/data/home" CRA_BUDGETS=report
mkdir -p "$HOME/Library/Logs/DiagnosticReports" "$HOME/default-dir" "$HOME/work-dir" Tests/Scenarios
cp -R "$root/scripts" .
cp -R "$root/Tests/Fixtures" Tests/
sed -n 's/^seed sidebar.json //p' "$root/Tests/Scenarios/profile-search-engine.scenario" > play.json
python3 -I "$here/scenario.py" > Tests/Scenarios/u10-controls.scenario
scripts/scenario.sh u10-controls > "$run/log" 2>&1 || { tail -19 "$run/log"; exit 1; }
grep -q 'u10-controls: passed' "$run/log"
python3 -I "$here/scenario.py" verify
