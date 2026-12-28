#!/bin/bash
# CRA_APP=/path/to/Pi.app PI_TEST_ROOT=/path/to/scratch bash Tests/PiAcceptance/pi21-history-stop/run.sh
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../.."
: "${CRA_APP:?Set CRA_APP to a disposable ad hoc build}" "${PI_TEST_ROOT:?Choose a scratch directory}"
mkdir -p "$PI_TEST_ROOT"
scratch="$(mktemp -d "$(cd "$PI_TEST_ROOT" && pwd -P)/history-stop.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT
here="$PWD/Tests/PiAcceptance/pi21-history-stop"
export TMPDIR="$scratch/" CRA_VDISPLAY_BIN="$scratch/display"
clang -fobjc-arc -fno-modules -framework AppKit -framework ApplicationServices "$here/Press.m" -o "$scratch/press"
clang -fobjc-arc -fno-modules -framework Foundation -framework CoreGraphics -Wno-objc-property-no-attribute \
    scripts/virtual-display/vdisplay.m -o "$CRA_VDISPLAY_BIN"
python3 -IBS "$here/stop.py" --preflight
bash scripts/virtual-display.sh 1728 1117 1 -- python3 -uIBS "$here/stop.py" "$scratch"
