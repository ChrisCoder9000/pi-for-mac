#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
fixture="$(mktemp -d "${TMPDIR:-/tmp}/pi-privacy-XXXXXXXX")"
trap 'rm -rf "$fixture"' EXIT
export HOME="$fixture/home" CFFIXED_USER_HOME="$fixture/home" TMPDIR="$fixture/temp/"
export CRA_DATA_DIR="$HOME/app" PI_DATA_DIR="$HOME/app" CRA_ARC_DIR="$HOME/no-arc" CRA_DIA_DIR="$HOME/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR CRA_SYNC_CLOUDKIT CRA_SYNC_CLOUDKIT_ZONE
mkdir -p "$fixture"/{home/app,temp,Import}
{
    echo 'import Foundation'
    echo 'import SwiftUI'
    echo 'enum KeyBindingRegistry { struct Key { let id: String }; static let defaults = [Key(id: "newWindow")] }'
    sed -n '/^struct PiSpaceFile: Codable {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
} >"$fixture/Bridge.swift"
cat Tests/PiAcceptance/pi8-ai/Browser.in >"$fixture/Origin.swift"
sed '/^import CraEngine$/d' Sources/Cra/UI/Settings/PiAIOrigin.swift >>"$fixture/Origin.swift"
cp "$here/Vault.in" "$fixture/Vault.swift"
cp "$here/Checks.in" "$fixture/main.swift"
cp Sources/Cra/Services/Import/*.swift "$fixture/Import/"
python3 "$here/prepare.py" "$fixture"
sed -e '/^cd /d' -e '/^# The slowest tests/,$d' \
    -e 's@Sources/Cra/Services/Import/\*.swift@"$fixture"/Import/*.swift@' \
    -e 's@Sources/Cra/Services/SafeStorage.swift@"$fixture/SafeStorage.swift"@' \
    -e 's@Tests/StoreTests.swift@Sources/Cra/Services/PiDocumentArchive.swift Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/PiSelectiveSync.swift Sources/Cra/UI/Settings/PiAI.swift "$fixture"/{Bridge,Origin,Vault,Provider,Diagnostics,Reporter,main}.swift@' \
    scripts/test-store.sh >"$fixture/compile.sh"
(
    source "$fixture/compile.sh"
    nm -u "$TEST_DIR/store-tests" >"$fixture/symbols"
    if grep -E '_SecItem|_SecKeychain|URLSession' "$fixture/symbols"; then exit 8; fi
    "$TEST_DIR/store-tests" >"$HOME/probe.log" 2>&1 || { cat "$HOME/probe.log"; exit 1; }
)
cat "$HOME/probe.log"
python3 "$here/audit.py" "$HOME"
