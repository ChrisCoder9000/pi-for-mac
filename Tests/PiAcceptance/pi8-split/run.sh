#!/bin/bash
# Test an isolated copy of the scenario driver. No system clipboard, human input or foreground window is needed.
set -euo pipefail
cd "$(dirname "$0")/../../.."
here="$PWD/Tests/PiAcceptance/pi8-split"
app="$(cd "${CRA_APP:-build/Pi.app}" && pwd -P)"
export CRA_APP="$app"
mkdir -p build
work=$(mktemp -d "$PWD/build/pi8-split.XXXXXX")
echo "U33 local logs in $work"
mkdir -p "$work/Tests/Scenarios"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
cp "$here"/*.scenario "$work/Tests/Scenarios/"
for name in split-pinned-keeps-page expand-current-split split-pane-move split-keyboard split-row-line; do
    cp "Tests/Scenarios/$name.scenario" "$work/Tests/Scenarios/"
done
# This sound is present on the test Mac. Only the test process reads this temporary copy.
audio="$work/Tests/Fixtures/Pages/pi-alert-local.wav"
trap 'if [[ -f "$audio" ]]; then /bin/unlink "$audio"; fi' EXIT
grep -qx 'arg --disable-audio-output' "$here/pi8-split-dual.scenario"
afconvert -f WAVE -d LEI16 /System/Library/Sounds/Pop.aiff "$audio"
cd "$work"
bash test-local.sh pi8-split-history split-keyboard expand-current-split split-row-line > first.log 2>&1 &
first=$!
bash test-local.sh pi8-split-group pi8-split-dual split-pinned-keeps-page split-pane-move pi8-split-keyboard-default > second.log 2>&1 &
second=$!
status=0
wait "$first" || status=1
wait "$second" || status=1
cat first.log second.log
if [[ $status -ne 0 ]]; then exit "$status"; fi
python3 -I -S "$here/verify.py" "$work/build/scenarios"
