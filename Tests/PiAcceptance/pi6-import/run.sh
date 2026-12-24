#!/bin/bash
# Real importer and local store. A recording adapter stands in for Chromium.
set -euo pipefail
out="$(cd "$(dirname "$0")" && pwd)"
cd "$out/../../.."
mkdir -p build
sandbox="$(mktemp -d "$PWD/build/pi-import-structure.XXXXXX")"
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/home" CFFIXED_USER_HOME="$sandbox/home" CRA_ARC_DIR="$sandbox/source" CRA_DIA_DIR="$sandbox/nodia" CRA_DATA_DIR="$sandbox/fresh" PI_DATA_DIR="$sandbox/fresh" TMPDIR="$sandbox"
mkdir -p "$HOME" "$CRA_ARC_DIR" "$CRA_DATA_DIR"
{
    cat "$out/Adapter.in"
    sed -n '/^    var searchSources:/,/^    func setupMapping()/ { /^    func setupMapping()/!p; }' Sources/Cra/UI/Onboarding/ImportFlow.swift
    echo '}'
} > "$sandbox/Review.swift"
source scripts/harness-cracore.sh
TEST_DIR="$sandbox"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh | sed 's@Tests/StoreTests.swift@"$TEST_DIR/Review.swift" "$out/Acceptance.swift"@' > "$sandbox/compile.sh"
source "$sandbox/compile.sh"
for phase in first restart reopen; do
    "$sandbox/store-tests" "$phase"
done
