#!/bin/bash
set -euo pipefail
out="$(cd "$(dirname "$0")" && pwd)"
cd "$out/../../.."
mkdir -p build
sandbox="$(mktemp -d "$PWD/build/reader.XXXXXX")"
trap 'rm -rf "$sandbox"' EXIT
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/Library/Caches/ms-playwright}"
export HOME="$sandbox/home" CFFIXED_USER_HOME="$sandbox/home" CRA_ARC_DIR="$sandbox/noarc" CRA_DIA_DIR="$sandbox/nodia" CRA_DATA_DIR="$sandbox/data" PI_DATA_DIR="$sandbox/data" TMPDIR="$sandbox/tmp"
mkdir -p "$HOME" "$CRA_DATA_DIR" "$TMPDIR"
source scripts/harness-cracore.sh
(cd "$sandbox" && node "$out/reader.js")
cmp "$sandbox/webkit.json" "$sandbox/chromium.json"
cmp "$sandbox/webkit.html" "$sandbox/chromium.html"
TEST_DIR="$sandbox"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh | sed 's@Tests/StoreTests.swift@"$TEST_DIR/Offers.swift" "$TEST_DIR/Store.swift" "$TEST_DIR/Portable.swift" "$out/Probe.swift"@' > "$sandbox/compile.sh"
{ echo 'import Foundation'; echo '@MainActor'; sed -n '/^enum BoostInstall {/,/^    static func offer(/p; /^    static func offer(/,/^    }/ { /^    static func offer(/!p; }' Sources/Cra/Services/BoostInstall.swift; echo '}'; } > "$sandbox/Offers.swift"
sed '/^    func recoverAppearance(/,/^    }/d' Sources/Cra/Services/BoostStore.swift > "$sandbox/Store.swift"
{ echo 'import Foundation'; sed -n '/^struct PiSpaceFile: Codable {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift; } > "$sandbox/Portable.swift"
source "$sandbox/compile.sh"
"$sandbox/store-tests" "$sandbox"
