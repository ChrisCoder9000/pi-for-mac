#!/bin/bash
set -euo pipefail
umask 077
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
root="${PI_TEST_ROOT:-$PWD/build}"
mkdir -p "$root"
work="$(mktemp -d "$(cd "$root" && pwd -P)/pi10-all-keys.XXXXXX")"
mkdir -p "$work/home/data" "$work/temp"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
export CRA_DATA_DIR="$work/home/data" PI_DATA_DIR="$work/home/data"
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
  Sources/Cra/Perf/Perf.swift "${PI_KEYS_SOURCE:-Sources/Cra/App/KeyBindings.swift}" \
  Sources/Cra/Services/{KeyboardLayoutCharacters,Persistence,CraLog}.swift \
  "$here/MenuMatrix.swift" -o "$work/check"
"$work/check"
