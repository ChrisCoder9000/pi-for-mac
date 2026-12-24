#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
if [[ -f "$d/../../../scripts/harness-cracore.sh" ]]; then
    cd "$d/../../.."
else
    cd "$d/../../pi"
fi
export HOME="$(mktemp -d "$d/isolated.XXXXXX")" CFFIXED_USER_HOME=
export CFFIXED_USER_HOME="$HOME" CRA_ARC_DIR="$HOME/no-arc" CRA_DIA_DIR="$HOME/no-dia" CRA_TIDY_FAKE_MODEL=1
unset CRA_SYNC_ICLOUD_DIR CRA_SYNC_DEVICE
echo 'import Foundation' >"$HOME/Bridge.swift"
sed -n '/^struct PiSpaceFile: Codable {/,/^}/p' Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift >>"$HOME/Bridge.swift"
sed -n 's/^    static let versionOneLink =/let versionOneLink =/p' Packages/CraCore/Tests/CraCoreTests/FolderShareLinkTests.swift >>"$HOME/Bridge.swift"
sed -e '/^cd /d' -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@Sources/Cra/Services/TidyTitlesService.swift Sources/Cra/Services/TidyTitlesModel.swift Sources/Cra/Services/TidyTabsService.swift Sources/Cra/Services/TidyGroupNamesService.swift Sources/Cra/Services/TidyTabsModel.swift Sources/Cra/Services/LanguageModelFailure.swift Sources/Cra/UI/Sidebar/List/TidyTitleLayout.swift Tests/Support/TidyTitlesServiceSupport.swift Sources/Cra/Services/PiDocumentArchive.swift Sources/Cra/UI/Notes/PiNoteStore.swift "$HOME/Bridge.swift" "$d/Offline.swift"@' scripts/test-store.sh >"$HOME/compile.sh"
trap 'rm -rf "$HOME"' EXIT
(
source "$HOME/compile.sh"
for mode in group title verify-title undo-title merge sender recipient reopen; do
  root="$mode"
  case "$mode" in
      reopen) root=recipient;;
      verify-title|undo-title) root=title;;
  esac
  mkdir -p "$HOME/$root"
  CRA_DATA_DIR="$HOME/$root" PI_DATA_DIR="$HOME/$root" "$TEST_DIR/store-tests" "$mode" "$HOME"
  if [ "$mode" = sender ]; then node "$d/reader.js" "$HOME"; fi
done
)
