#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
home="$(mktemp -d "${TMPDIR:-/tmp}/pi-migration-XXXXXX")"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_DATA_DIR="$home/app" PI_DATA_DIR="$home/app"
export CRA_ARC_DIR="$home/no-arc" CRA_DIA_DIR="$home/no-dia"
mkdir -p "$home/app"
# Compile the production checkpoint in isolation. No AppKit windows or discovery.
{
  echo 'import Foundation'
  echo 'import CryptoKit'
  echo '@MainActor'
  sed -n '/^enum PiSidebarHistory {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
} >"$home/Recovery.swift"
# Use the production store harness's compile list, replacing only its entry point.
# No other suite or browser fixtures are invoked.
(
  sed -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@Sources/Cra/UI/Onboarding/PiImportInventory.swift Tests/PiMigrationRecoveryTests.swift "$home/Recovery.swift"@' scripts/test-store.sh >"$home/compile.sh"
  source "$home/compile.sh"
  "$TEST_DIR/store-tests"
)
