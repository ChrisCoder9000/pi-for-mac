#!/bin/bash
# Run the original macOS scenario executable in an isolated root containing
# historical Pi controls. No generated screenshot is ever used as its own test.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
sourceRoot="$PWD"
controls=0
if [[ "${1:-}" == "--controls" ]]; then controls=1; shift; fi
if [[ $# == 0 ]]; then set -- library-media-welcome toolbar-pinned-extensions; fi
for name; do
    case "$name" in library-media-welcome|toolbar-pinned-extensions) ;; *) echo "Unexpected scenario" >&2; exit 2 ;; esac
done
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
root="$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)"
work="$(mktemp -d "$root/pi11-visual.XXXXXXXX")"
echo "Visual checks in $work"
mkdir -p "$work/Tests/Scenarios" "$work/Tests/Snapshots" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/" CRA_SNAPSHOTS=strict
unset CRA_SNAPSHOT_RECORD CRA_SCENARIO_SCREEN CRA_TEST_ACTIVATE
xcrun swiftc -O scripts/compare-png.swift -o "$work/compare-png"
xcrun swiftc -O "$suite/Inspect.swift" -o "$work/inspect"
python3 -I "$suite/verify.py" prepare "$work" "$@" | tee "$work/controls.log"
if [[ "$controls" == 1 ]]; then exit 0; fi
export CRA_APP="$(cd "${CRA_APP:-$sourceRoot/build/Pi.app}" && pwd -P)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
for name; do cp "Tests/Scenarios/$name.scenario" "$work/Tests/Scenarios/"; done
# Pi and Cra see the same pixels. Keep the two separate verdicts even when
# the first comparison fails or the renderer supplies no image.
status=0
(cd "$work"; bash test-local.sh "$@") >"$work/scenario.log" 2>&1 || status=$?
echo "$status" > "$work/pi.status"
if [[ "$status" != 0 ]]; then cat "$work/scenario.log"; fi
python3 -I "$suite/verify.py" report "$work" "$@" | tee "$work/report.log"
if [[ "$status" != 0 ]]; then exit "$status"; fi
for name; do
    grep -Fxq "PASS $name" "$work/scenario.log" || exit 1
done
# This is the only success marker used by test-pi-browser.sh.
for name; do echo "PASS $name"; done
