#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
run="$(mktemp -d "${PI_TEST_ROOT:-$PWD/build}/pi9-capture.XXXXXX")"
echo "Checking split and capture in $run"
mkdir -p "$run/Tests/Scenarios"
cp -R scripts test-local.sh "$run/"
cp -R Tests/Fixtures "$run/Tests/"
python3 -IS "$here/verify.py" prepare "$run"
cd "$run"
bash test-local.sh pi9-split-capture
python3 -IS "$here/verify.py" check "$run"
