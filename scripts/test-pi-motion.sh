#!/bin/bash
# Compile the original motion policy with a synthetic NSWorkspace. Each launch uses
# the same temporary preferences directory and a unique executable name.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
TEST_DIR="$(mktemp -d "$PWD/build/pi-motion-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
BINARY="$TEST_DIR/$(basename "$TEST_DIR")"
xcrun swiftc -swift-version 5 -parse-as-library Sources/Cra/UI/ReduceMotion.swift \
  Tests/PiMotionTests.swift -o "$BINARY"
export HOME="$TEST_DIR" CFFIXED_USER_HOME="$TEST_DIR" CRA_DATA_DIR="$TEST_DIR"
unset CRA_TEST_REDUCE
"$BINARY" matrix
test -s "$TEST_DIR/PiMotionTests.plist"
CRA_TEST_REDUCE=off "$BINARY" override
"$BINARY" relaunch
"$BINARY" global
