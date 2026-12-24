#!/bin/bash
# Test selection and a temporary, one-way folder using the real store and writers.
# Only the command catalog is stubbed. No browser, UI actions or network.
set -euo pipefail
cd "$(dirname "$0")/.."
home="$(mktemp -d "${TMPDIR:-/tmp}/pi-selection-XXXXXX")"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_DATA_DIR="$home/app" PI_DATA_DIR="$home/app"
export CRA_ARC_DIR="$home/no-arc" CRA_DIA_DIR="$home/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
mkdir -p "$home/app"
{
  echo 'import Foundation'
  echo 'import SwiftUI'
  echo 'enum KeyBindingRegistry { struct Key { let id: String }; static let defaults = [Key(id: "newWindow")] }'
  sed -n '/^struct PiSpaceFile: Codable {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
  sed -n '/^@MainActor private struct PiSelectedReview:/,$p' Sources/Cra/UI/Settings/SyncSection.swift
} >"$home/SelectionBridge.swift"
(
  sed -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@Sources/Cra/Services/PiDocumentArchive.swift Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/PiSelectiveSync.swift "$home/SelectionBridge.swift" Tests/PiSelectedSyncTests.swift@' scripts/test-store.sh >"$home/compile.sh"
  source "$home/compile.sh"
  "$TEST_DIR/store-tests"
)
