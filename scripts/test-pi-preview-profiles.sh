#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-preview-profiles.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
source scripts/harness-cracore.sh
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
python3 -I -S - "$tmp" <<'PY'
from pathlib import Path
import re,sys
d = Path(sys.argv[1])
sidebar = Path('Sources/Cra/UI/Sidebar')
src = (sidebar/'FavoritePreviewCard.swift').read_text()
# Compile real presentation and data logic against an inert surface and mock providers.
# Omit only the menu that would pop up onscreen, demo content, and NSPanel implementation.
body = src[src.index('@MainActor'):src.index('    private func gearMenu')]
body += '    private func gearMenu(_ target: Target, at: CGPoint) {}\n'
body += src[src.index('    private func showIfReady()'):src.index('    /// cra://debug?previewFill')]
body += src[src.index('    private func refreshPanel()'):src.index('    // MARK: Testing')]
body += '    var snapshot: Any? { panel?.content.value }\n}\n'
(d/'Card.swift').write_text('import Foundation\nimport CoreGraphics\n'+body)
ui = Path('Sources/Cra/UI/Settings/TabsLinksPages.swift').read_text()
keys = re.findall(r'\$store\.settings\.(\w+)\)',ui.split('.toggleStyle(.checkbox)')[0])
expected = ['folderPreviews','calendarHoverPreview','favoritePreviews','outlookCalendarPreviews','outlookMailPreviews','recentPagesPreviews','notionCalendarPreviews']
assert keys[:7] == expected,keys
assert 'list.store.settings.folderPreviews' in (sidebar/'FolderPreview.swift').read_text()
for f in ['SpaceColumnView','SpaceListView']:
    assert 'SidebarTabPreview.kind(for: url, settings: store.settings)' in (sidebar/f'List/{f}.swift').read_text()
print("PASS B32 — archived seven checkboxes mapped in order, folders, favorite tiles and pinned rows consult the settings")
PY
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} "${CRACORE[@]}" \
    "$tmp/Card.swift" Tests/PiPreviewProfiles.swift -o "$tmp/probe"
"$tmp/probe"
