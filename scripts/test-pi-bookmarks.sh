#!/bin/bash
# Test only the portable reader and actual ImportPlan definitions.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
TEST_DIR="$(mktemp -d "$PWD/build/pi-bookmarks.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
sed '/^private func refDate/,$d' Sources/Cra/Services/Import/Importers.swift > "$TEST_DIR/Plan.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$TEST_DIR/Plan.swift" \
  Sources/Cra/Services/Import/PiBookmarkFile.swift Sources/Cra/UI/Onboarding/PiImportInventory.swift Tests/PiBookmarkFileTests.swift -o "$TEST_DIR/run"
HOME="$TEST_DIR" CFFIXED_USER_HOME="$TEST_DIR" CRA_DATA_DIR="$TEST_DIR" "$TEST_DIR/run"
