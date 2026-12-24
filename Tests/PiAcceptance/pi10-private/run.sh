#!/bin/bash
# Local profiles and disposable files only. No account, browser or clipboard.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
input="$(cd "$1" && pwd -P)"
[[ "$(basename "$input")" == pi9-private.* && -f "$input/Tests/Scenarios/pi9-private-export.scenario" ]]
mkdir -p build
work="$(mktemp -d "$PWD/build/pi10-private.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
export HOME="$work" CFFIXED_USER_HOME="$work" TMPDIR="$work/" CRA_ARC_DIR="$work/no-arc" CRA_DIA_DIR="$work/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
export CRA_DATA_DIR="$work/source" PI_DATA_DIR="$work/source"
mkdir -p "$work/source" "$work/destination"
source scripts/harness-cracore.sh
# Use the same command adapter and portable record as the selective sync harness.
sed -n '/^{$/,/^} >/p' scripts/test-pi-selected-sync.sh >"$work/SelectionBridge.sh"
home="$work"
source "$work/SelectionBridge.sh"
TEST_DIR="$work"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh | sed 's@Tests/StoreTests.swift@Sources/Cra/Services/PiDocumentArchive.swift Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/PiSelectiveSync.swift Sources/Cra/UI/Onboarding/PiImportInventory.swift "$work/SelectionBridge.swift" "$suite/Boundary.swift"@' >"$work/compile.sh"
source "$work/compile.sh"
"$work/store-tests" "$input/build/scenarios/pi9-private-export/checkpoints" "$work"
