#!/bin/bash
# Run the production SidebarStore in two distinct, offline processes.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "${PI_SOURCE_ROOT:-$here/../../..}"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
scratch="$(mktemp -d "${PI_TEST_ROOT:-$PWD/build}/u10-store.XXXXXX")"
echo "U10 store evidence in $scratch"
export HOME="$scratch" TMPDIR="$scratch/" CFFIXED_USER_HOME="$scratch" CRA_ARC_DIR="$scratch/no-arc" CRA_DIA_DIR="$scratch/no-dia"
export CRA_DATA_DIR="$scratch/prefs" PI_DATA_DIR="$scratch/prefs" TEST_DIR="$scratch"
export CLANG_MODULE_CACHE_PATH="$scratch/cache"
mkdir -p "$CRA_DATA_DIR"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
if [[ -n "${PI_CORE_DIR:-}" ]]; then
    core="$(cd "$PI_CORE_DIR" && pwd -P)"
    test -f "$core/libCraCore.dylib"
    CRACORE=(-I "$core" -L "$core" -lCraCore -Xlinker -rpath -Xlinker "$core" -j 5 Sources/Cra/App/CraCoreExports.swift)
else
    source scripts/harness-cracore.sh
fi
cp "$here/Store.swift.in" "$scratch/Test.swift"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh |
  sed 's@Tests/StoreTests.swift@"$scratch/Test.swift"@' > "$scratch/compile.sh"
source "$scratch/compile.sh"
for stage in edit verify; do "$scratch/store-tests" "$stage"; done
