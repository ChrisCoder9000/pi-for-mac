#!/bin/bash
# Real sidebar, conflict writer and reader, and local approval paths. Substitute offline refresh dispatch.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "${PI_SOURCE_ROOT:-$here/../../..}"
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
scratch="$(mktemp -d "${PI_TEST_ROOT:-$PWD/build}/pi7-live.XXXXXX")"
echo "Live Folder and conflict evidence in $scratch"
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
src=Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
{
  echo 'import AppKit'
  echo 'import CryptoKit'
  echo 'import Observation'
  sed -n '/^private struct SidebarSnapshot:/,/^}/p; /^struct PiSpaceFile: Codable {/,/^}/p' "$src"
  cat <<'STUB'
@MainActor final class LiveFolderPluginStore {
    static let shared = LiveFolderPluginStore()
    func cancelInvalidSessions() {}
}
@MainActor @Observable final class AccessTest {
    var store: SidebarStore?
    var pendingRefresh: Set<UUID> = []
    var signInChecks: [UUID: DispatchWorkItem] = [:]
    var checksCaches: [String: Int] = [:]
    var inFlightRefreshes: [RefreshKey: Task<LiveFolderPluginSnapshot, Error>] = [:]
    struct RefreshKey: Hashable { var grant: UUID }
    var starts: [UUID] = []
    func refresh(_ id: UUID, force: Bool) { starts.append(id) }
    init(_ store: SidebarStore) { self.store = store; self.access = permissions.load(or: { [:] }) }
STUB
  sed -n '/^    struct LocalGrant:/,/^    func requestAccess(/{ /func requestAccess(/!p; }' Sources/Cra/Services/LiveFolderManager.swift
  echo '}'
  cat "$here/Checks.in"
} > "$scratch/Test.swift"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh |
  sed 's@Tests/StoreTests.swift@"$scratch/Test.swift"@' > "$scratch/compile.sh"
source "$scratch/compile.sh"
"$scratch/store-tests"
