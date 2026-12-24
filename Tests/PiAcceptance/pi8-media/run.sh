#!/bin/bash
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd)"
cd "${PI_MEDIA_SOURCE:-$suite/../../..}"
sourceRoot="$PWD"
export CRA_APP="${CRA_APP:-$PWD/build/Pi.app}"
work="$(mktemp -d "${PI_MEDIA_ROOT:-$PWD/build}/pi8-media.XXXXXX")"
echo "U42 results in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
cp "$suite"/pi-media-*.scenario "$work/Tests/Scenarios/"
python3 -IS "$suite/denial.py" "$sourceRoot" "$work"
python3 -IS "$suite/setup.py" "$work"
cd "$work"
bash test-local.sh pi-media-decline >decline.log 2>&1 & first=$!
bash test-local.sh pi-media-scroll >scroll.log 2>&1 & second=$!
wait "$first"; wait "$second"
python3 -IS "$suite/verify.py" "$work"
