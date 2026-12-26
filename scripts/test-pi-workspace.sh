#!/bin/bash
# Compile the complete workspace panel and record reader against synthetic window adapters.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
TEST_DIR="$(mktemp -d "$PWD/build/pi-workspace-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library Sources/Cra/App/PiWindowRecovery.swift Sources/Cra/Services/PiImportCounts.swift \
  Tests/PiWindowRecoveryTests.swift -o "$TEST_DIR/run"
HOME="$TEST_DIR" CFFIXED_USER_HOME="$TEST_DIR" CRA_DATA_DIR="$TEST_DIR" "$TEST_DIR/run"
