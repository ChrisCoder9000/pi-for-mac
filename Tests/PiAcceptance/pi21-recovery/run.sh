#!/bin/bash
# Compile only the sidebar checkpoint and production store. The processes that
# terminate deliberately own disposable data roots and never start Chromium.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
home="$(mktemp -d /tmp/pi21-recovery.XXXXXXXX)"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" TMPDIR="$home/" CRA_ARC_DIR="$home/no-arc" CRA_DIA_DIR="$home/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
source scripts/harness-cracore.sh
{
    echo 'import AppKit'
    echo 'import CryptoKit'
    echo '@MainActor'
    sed -n '/^enum PiSidebarHistory {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
    echo 'extension UndoSheetProbe {'
    sed -n '/^    private func showPiRestoreIssue(/,/^    func restoreArcSidebar(/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift | sed '$d'
    echo '}'
} > "$home/Checkpoint.swift"
TEST_DIR="$home"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh |
  sed 's@Tests/StoreTests.swift@"$suite/Undo.swift" "$home/Checkpoint.swift"@' > "$home/compile.sh"
source "$home/compile.sh"
for step in 0 1 2 3; do
    export CRA_DATA_DIR="$home/run-$step" PI_DATA_DIR="$home/run-$step"
    mkdir "$CRA_DATA_DIR"
    "$home/store-tests" prepare
    status=0
    "$home/store-tests" undo "$step" || status=$?
    if [[ "$step" == 0 ]]; then
        [[ "$status" == 0 ]]
    else
        [[ "$status" == 91 ]]
        "$home/store-tests" resume
    fi
    "$home/store-tests" verify
    "$home/store-tests" verify
    echo "PASS sidebar and archive undo step $step, preserved edits, offline reopen twice"
done
for mode in conflict shared stale folder space interrupted replacement sheet; do
    export CRA_DATA_DIR="$home/$mode" PI_DATA_DIR="$home/$mode"
    mkdir "$CRA_DATA_DIR"
    "$home/store-tests" "$mode"
done
