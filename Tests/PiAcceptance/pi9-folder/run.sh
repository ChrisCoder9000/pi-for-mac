#!/bin/bash
# S04. Two local profiles, one test folder, and fresh processes between each step.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
fixture="$(mktemp -d "${TMPDIR:-/tmp}/pi-folder-XXXXXXXX")"
trap 'rm -rf "$fixture"' EXIT
export HOME="$fixture" CFFIXED_USER_HOME="$fixture" CRA_ARC_DIR="$fixture/no-arc" CRA_DIA_DIR="$fixture/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR CRA_SYNC_CLOUDKIT CRA_SYNC_CLOUDKIT_ZONE
mkdir -p "$fixture"/{a,b,paired}
cp "$here/Checks.in" "$fixture/main.swift"
sed -e '/^cd /d' -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@"$fixture/main.swift"@' scripts/test-store.sh >"$fixture/compile.sh"
(
    source "$fixture/compile.sh"
    cp "$TEST_DIR/store-tests" "$fixture/check"
)
run(){
    local code=0
    export CRA_DATA_DIR="$fixture/$1" PI_DATA_DIR="$fixture/$1"
    "$fixture/check" "$fixture" "$1" "$2" || code=$?
    if [ "$code" != "${3:-0}" ];then
        echo "Unexpected status $code in $2" >&2
        exit 1
    fi
}
run a send-stage 47
run a send-interrupt 47
run b inspect-fragment
run a send-retry
run b receive-cancel
run b receive-stage 47
run b receive-interrupt 47
run b receive-retry
run b replay
run b replay
