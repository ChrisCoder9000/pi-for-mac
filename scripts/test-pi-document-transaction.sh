#!/bin/bash
# New process per operation. Use production JSONStore, BoostStore and recovery
# with a private root, a synthetic profile and no Chromium or live data.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/harness-cracore.sh
tmp="$(mktemp -d "$PWD/build/pi-batch.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp"
export CRA_ARC_DIR="$tmp/no-arc" CRA_DIA_DIR="$tmp/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
{
    echo 'import AppKit'
    echo 'import CryptoKit'
    echo '@MainActor'
    sed -n '/^enum PiSidebarHistory {/,/^}/p; /^struct PiSpaceFile: Codable {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
} >"$tmp/History.swift"
TEST_DIR="$tmp"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh |
    sed 's@Tests/StoreTests.swift@Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/{PiDocumentArchive,PiImportCounts,PiDocumentReader,PiDocumentTransaction,PiRecoverySpaces,BoostStore}.swift "$tmp/History.swift" Tests/PiDocumentTransactionTests.swift@' >"$tmp/compile.sh"
source "$tmp/compile.sh"
mv "$tmp/store-tests" "$tmp/recover"
interrupted() {
    local status=0
    "$tmp/recover" "$@" || status=$?
    [[ "$status" == 91 ]]
}
for step in 1 2 3 4 5 6 7; do
    export CRA_DATA_DIR="$tmp/crash-$step" PI_DATA_DIR="$tmp/crash-$step"
    "$tmp/recover" prepare
    interrupted resume "$step"
    "$tmp/recover" resume
    "$tmp/recover" verify
    interrupted undo "$((step%6+1))"
    "$tmp/recover" undo
    "$tmp/recover" clean
    "$tmp/recover" clean
    echo "PASS process exit at restore write $step, resume, interrupted undo and two restarts"
done
for test in edits discard redirected orphan corrupt sidebar stale finish hold disk profile; do
    export CRA_DATA_DIR="$tmp/$test" PI_DATA_DIR="$tmp/$test"
    "$tmp/recover" prepare
    if [[ "$test" == corrupt || "$test" == disk || "$test" == profile ]]; then "$tmp/recover" "$test"; continue; fi
    if [[ "$test" == hold ]]; then "$tmp/recover" hold; fi
    "$tmp/recover" resume
    if [[ "$test" == hold ]]; then "$tmp/recover" release; continue; fi
    if [[ "$test" == finish ]]; then interrupted finish; "$tmp/recover" finished; continue; fi
    "$tmp/recover" "$test"
done

for test in pending complete missing; do
    export CRA_DATA_DIR="$tmp/receipt-$test" PI_DATA_DIR="$tmp/receipt-$test"
    "$tmp/recover" prepare
    if [[ "$test" == pending ]]; then interrupted resume 1; else "$tmp/recover" resume; fi
    if [[ "$test" == missing ]]; then "$tmp/recover" remove-receipt; else "$tmp/recover" break-receipt; fi
    "$tmp/recover" damaged-spaces
done
