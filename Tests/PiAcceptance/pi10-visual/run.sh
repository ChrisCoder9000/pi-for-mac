#!/bin/bash
# Keep the original scenario runner and strict snapshot policy. "strict.status"
# and the command exit status contain the upstream result, even if the
# independent Pi comparison succeeds.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
sourceRoot="$PWD"
export CRA_APP="$(cd "${CRA_APP:-$sourceRoot/build/Pi.app}" && pwd -P)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
mkdir -p "${PI_TEST_ROOT:-$sourceRoot/build}"
root="$(cd "${PI_TEST_ROOT:-$sourceRoot/build}" && pwd -P)"
work="$(mktemp -d "$root/pi10-visual.XXXXXXXX")"
echo "Visual checks in $work"
mkdir -p "$work/Tests/Scenarios" "$work/Tests/Snapshots" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
export CRA_SNAPSHOTS=strict
unset CRA_SNAPSHOT_RECORD CRA_SCENARIO_SCREEN CRA_TEST_ACTIVATE
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
cp Tests/Scenarios/{toolbar-pinned-extensions,library-media-welcome}.scenario "$work/Tests/Scenarios/"
cp Tests/Snapshots/{library-media-welcome,toolbar-pinned-developer,toolbar-pinned-split-pane,toolbar-pinned-extensions}.png "$work/Tests/Snapshots/"
cd "$work"
status=0
bash test-local.sh library-media-welcome toolbar-pinned-extensions >"$work/scenario.log" 2>&1 || status=$?
cat "$work/scenario.log"
echo "$status" >strict.status
for file in Tests/Snapshots/*.png; do cmp -s "$file" "$sourceRoot/$file"; done
bash "$suite/audit.sh" "$work"
exit "$status"
