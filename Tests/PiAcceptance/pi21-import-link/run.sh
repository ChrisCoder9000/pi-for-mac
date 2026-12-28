#!/bin/bash
# Only a disposable SidebarStore and queue. Exit 92 simulates a process
# interruption at a transaction boundary. No Chromium, windows, or real profiles.
set -euo pipefail
umask 077
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
TEST_DIR="$(mktemp -d "${PI_TEST_ROOT:-/tmp}/pi-history-link.XXXXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
export HOME="$TEST_DIR" CFFIXED_USER_HOME="$TEST_DIR" TMPDIR="$TEST_DIR/"
export CRA_ARC_DIR="$TEST_DIR/no-arc" CRA_DIA_DIR="$TEST_DIR/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
if [[ -n "${PI_CORE_DIR:-}" ]]; then
    core="$(cd "$PI_CORE_DIR" && pwd -P)"
    CRACORE=(-I "$core" -L "$core" -lCraCore -Xlinker -rpath -Xlinker "$core" -j 2 Sources/Cra/App/CraCoreExports.swift)
else
    export CRA_SWIFTC_JOBS=2 CRA_CRACORE_BUILD_JOBS=2
    source scripts/harness-cracore.sh
fi
{
    echo 'import AppKit'
    echo 'import CryptoKit'
    echo '@MainActor'
    sed -n '/^enum PiSidebarHistory {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
    echo 'extension LinkReview {'
    sed -n '/^    private func linkedHistory(/,/^    var linkedHistoryReview:/p' Sources/Cra/UI/Onboarding/ImportFlow.swift
    echo '}'
} > "$TEST_DIR/Checkpoint.swift"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh |
    sed 's@Tests/StoreTests.swift@"$here/Linked.swift" "$TEST_DIR/Checkpoint.swift"@' > "$TEST_DIR/compile.sh"
source "$TEST_DIR/compile.sh"
for phase in staged saved finalized published; do
    export PI_DATA_DIR="$TEST_DIR/$phase" CRA_DATA_DIR="$TEST_DIR/$phase"
    mkdir "$PI_DATA_DIR"
    status=0
    "$TEST_DIR/store-tests" "$phase" || status=$?
    [[ "$status" == 92 ]]
    "$TEST_DIR/store-tests" "resume-$phase"
    "$TEST_DIR/store-tests" clean
    "$TEST_DIR/store-tests" clean
done
for phase in review damaged denied stale active waiting accepted; do
    export PI_DATA_DIR="$TEST_DIR/$phase" CRA_DATA_DIR="$TEST_DIR/$phase"
    mkdir "$PI_DATA_DIR"
    "$TEST_DIR/store-tests" "$phase"
    "$TEST_DIR/store-tests" clean
done
