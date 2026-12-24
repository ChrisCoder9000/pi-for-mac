#!/bin/bash
# Add personalized and in-window variants to the exact three-marker Find regressions.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
sourceRoot="$PWD"
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
run="$(mktemp -d "${PI_TEST_ROOT:-$PWD/build}/pi9-find.XXXXXX")"
echo "Testing additional Find variants in $run"
mkdir -p "$run/Tests/Scenarios"
cp -R scripts test-local.sh "$run/"
cp -R Tests/Fixtures "$run/Tests/"
python3 -IS "$here/variants.py" "$run/Tests/Scenarios"
cd "$run"
[ "$#" -gt 0 ] || set -- embedded cleared reassigned
for mode; do
    bash test-local.sh "pi9-find-$mode"
done
