#!/bin/bash
# Exercise production folder sync in two disposable, process-isolated app homes.
set -euo pipefail
fixture="$(cd "$(dirname "$0")" && pwd)"
cd "${1:-$fixture/../../..}"
home="$(mktemp -d "${TMPDIR:-/tmp}/pi12-sync.XXXXXX")"
work="$home"
trap 'rm -rf "$work"' EXIT
export CRA_SWIFTC_JOBS="${CRA_SWIFTC_JOBS:-2}"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
# Reuse the store harness's complete compiler inputs, substituting only the test entry point.
TEST_DIR="$home"
source scripts/harness-cracore.sh
cat "$fixture/Pairing.swift" "$fixture/Selected.in" > "$home/Pairing.swift"
sed -n '/^xcrun swiftc /,/Tests\/StoreTests.swift/{
  s@Tests/StoreTests.swift@"$home/Pairing.swift"@
  p
}' scripts/test-store.sh > "$home/compile.sh"
source "$home/compile.sh"

run_device() {
  local profile="$home/$1"
  mkdir -p "$profile/app"
  HOME="$profile" CFFIXED_USER_HOME="$profile" CRA_DATA_DIR="$profile/app" PI_DATA_DIR="$profile/app" \
    CRA_ARC_DIR="$profile/no-arc" CRA_DIA_DIR="$profile/no-dia" \
    "$work/store-tests" "$home" "$1" "$2" "${3:-}"
}
run_device Studio publish
run_device Laptop preview
run_device Laptop merge
run_device Laptop replay
run_device Studio replay
run_device Laptop replay
run_device Studio keysOnly
run_device Laptop keysReplay

for mask in {1..14}; do
  home="$work/pi12-sync.$mask"
  run_device Studio selectedPublish "$mask"
  run_device Laptop selectedPair "$mask"
  run_device Studio selectedReceive "$mask"
  run_device Laptop selectedReplay "$mask"
  run_device Laptop selectedEdit "$mask"
  run_device Studio selectedConfirm "$mask"
done
home="$work"
