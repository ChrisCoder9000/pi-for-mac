#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
if [[ -f "$d/../../../scripts/harness-cracore.sh" ]]; then
    cd "$d/../../.."
else
    cd "$d/../../pi"
fi
home="$(mktemp -d "$d/restore.XXXXXX")"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" TMPDIR="$home/" CRA_ARC_DIR="$home/no-arc" CRA_DIA_DIR="$home/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
{
  echo 'import Foundation'
  echo 'import CraCore'
  echo 'enum KeyBindingRegistry { struct Key { let id: String }; static let defaults = [Key(id: "newWindow")] }'
  echo '@MainActor final class BoostStore { static func profile(_ id:UUID?) -> BoostStore { fatalError() }; func recoverAppearance(_ b: Boost) throws { fatalError() } }'
  sed -n '/^struct PiSpaceFile: Codable {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
  sed -n '/^@MainActor enum EaselFiles {/,/^}/p' Tests/PiDocumentRecoveryBridge.swift
  echo '@MainActor enum PiDocumentRecovery {'
  sed -n '/^    static func saveBoard(/,/^}/p' Sources/Cra/UI/Recovery/PiDocumentRecovery.swift
  sed -n '/^private struct PiDocumentRow:/,/^}/p' Sources/Cra/UI/Recovery/PiDocumentRecovery.swift
  sed -n '/^    static func snapshot(/,/^    }$/p' Tests/PiSelectedSyncTests.swift | sed 's/static func/func/;s/fs\./FileManager.default./g'
  cat "$d/Restore.in"
} > "$home/Recovery.swift"
(
  sed -e '/^cd /d' -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@Sources/Cra/Services/PiDocumentArchive.swift Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/PiSelectiveSync.swift Sources/Cra/Services/PiImportCounts.swift Sources/Cra/Services/PiDocumentReader.swift "$home/Recovery.swift"@' scripts/test-store.sh >"$home/compile.sh"
  source "$home/compile.sh"
  for stage in original clean reopen; do
      profile="$stage"
      [ "$stage" != reopen ] || profile=clean
      export CRA_DATA_DIR="$home/$profile" PI_DATA_DIR="$home/$profile"
      mkdir -p "$CRA_DATA_DIR"
      "$TEST_DIR/store-tests" "$home" "$stage"
  done
)
