#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../.."
mkdir -p build
scratch="$(mktemp -d "$PWD/build/link-order.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
export HOME="$scratch" TMPDIR="$scratch/" CFFIXED_USER_HOME="$scratch" CRA_ARC_DIR="$scratch/no-arc" CRA_DIA_DIR="$scratch/no-dia"
export CRA_DATA_DIR="$scratch/prefs" PI_DATA_DIR="$scratch/prefs"
mkdir -p "$CRA_DATA_DIR"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
source scripts/harness-cracore.sh
{
cat <<'EOT'
import SwiftUI
import CraCore
@main @MainActor private final class Air {
    let store = SidebarStore(clock:ManualScheduler())
    var focusedRoute: UUID?
    func timer(_ profileID: UUID?) -> Binding<AutoArchiveChoice> {
        let store = self.store
EOT
sed -n '/let archive = Binding<AutoArchiveChoice>(/,+2p' Sources/Cra/UI/Settings/ProfilesPane.swift
echo 'return archive'
echo '}'
sed -n '/^    private func binding<T>/,/^    }$/p;/^    private func addRoute()/,/^    }$/p;/^    private func removeRoute(/,/^    }$/p' Sources/Cra/UI/Settings/AirTrafficControlView.swift | sed 's/^        Binding($/        let store = self.store; return Binding(/'
cat "$d/controls.in"
} > "$scratch/Controls.swift"
sed -e '/^cd /d' -e '/^source scripts\/harness-cracore.sh/d' -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@"$scratch/Controls.swift"@' scripts/test-store.sh > "$scratch/compile.sh"
source "$scratch/compile.sh"
trap 'rm -rf "$scratch" "$TEST_DIR"' EXIT
for stage in edit verify reset; do
    "$TEST_DIR/store-tests" "$stage"
done
