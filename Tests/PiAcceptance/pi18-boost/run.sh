#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
work=$(mktemp -d "${PI_TEST_ROOT:-$PWD/build}/pi-boost.XXXXXX")
mkdir -p "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" CRA_SCENARIO_DATA="$work/data"
bash scripts/scenario.sh pi18-boost-reference
xcrun swift Tests/PiAcceptance/pi18-boost/Compare.swift "$work/data"
echo "Boost evidence in $work"
