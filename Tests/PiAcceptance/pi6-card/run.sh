#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p build
temp="$(mktemp -d "$PWD/build/pi-card.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
export HOME="$temp" TMPDIR="$temp" CFFIXED_USER_HOME="$temp" CRA_DATA_DIR="$temp" PI_DATA_DIR="$temp"
source scripts/harness-cracore.sh
# Isolate the recent-pages branch from all providers. Supply the NSWindow
# eligibility bit directly. Skip only visible ordering of the panel so this
# can execute offscreen and with every external connection disabled.
python3 -I -S - "$temp" <<'PY'
from pathlib import Path
import sys
ui=Path('Sources/Cra/UI/Sidebar')
s=(ui/'FavoritePreviewCard.swift').read_text()
body=s[s.index('@MainActor'):s.index('    private init()')]
body+='    private init() {}\n'
body+=s[s.index('    // MARK: Pointer'):s.index('    private func beginPreview(')]
body+='    private func beginPreview(for target: Target, tile: NSView) {}\n'
body+=s[s.index('    func leave(_ tile: NSView)'):s.index('    private func fetchMail(')]
body+=s[s.index('    private func content()'):s.index('        if GmailPreview.feedURL(for: target.favorite) != nil {',s.index('    private func content()'))]
body+='        return nil\n    }\n'
body+=s[s.index('    private func open(_ url: String)'):s.index('    /// Arc\'s gear')]
body+=s[s.index('    private func showIfReady()'):s.index('    /// cra://debug?previewFill')]
body+='    var inspected: NSPanel? { panel }\n}\n'
body+=s[s.index('private final class PreviewPanel'):s.index('private struct GmailPreviewView')]
body+=s[s.index('private struct RecentPagesPreviewView'):s.index('private struct MailRow')]
# Preserve the SwiftUI action and retain a copy for selection in a non-key,
# unordered panel where macOS will not deliver physical button clicks.
row='PageRow(page: page, now: now, icon: favicon(page.url)) { open(page.url) }'
assert body.count(row)==1
body=body.replace(row, 'PageRow(page: page, now: now, icon: favicon(page.url), open: ActionProbe.save(page.url) { open(page.url) })')
panel=(ui/'HoverCardPanel.swift').read_text()
front='if let parent { order(.above, relativeTo: parent.windowNumber) } else { orderFront(nil) }'
assert panel.count(front)==1
panel=panel.replace(front,'// Offscreen test')
out=Path(sys.argv[1])
(out/'Card.swift').write_text('import AppKit\nimport SwiftUI\nimport CraCore\n'+body)
(out/'Panel.swift').write_text(panel)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$temp/Card.swift" "$temp/Panel.swift" Tests/PiAcceptance/pi6-card/Checks.swift -o "$temp/check"
"$temp/check"
