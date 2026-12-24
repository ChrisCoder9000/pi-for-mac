#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
home="$(mktemp -d "${TMPDIR:-/tmp}/pi-mapping-test.XXXXXX")"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_DATA_DIR="$home/app" PI_DATA_DIR="$home/app"
export CRA_ARC_DIR="$home/no-arc" CRA_DIA_DIR="$home/no-dia"
mkdir -p "$home/app"
# Use the production store harness's compile list, replacing only its entry point.
# No other suite or browser fixtures are invoked.
(
  sed -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@Sources/Cra/Services/PiImportProfileMemory.swift Tests/PiProfileMemoryTests.swift@' scripts/test-store.sh >"$home/compile.sh"
  source "$home/compile.sh"
  mkdir -p "$home/other"
  "$TEST_DIR/store-tests" write
  CRA_DATA_DIR="$home/other" PI_DATA_DIR="$home/other" "$TEST_DIR/store-tests" isolated
  "$TEST_DIR/store-tests" resume
)
