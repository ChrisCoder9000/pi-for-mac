#!/bin/bash
# Exercise production row and Favorite click handlers without creating any windows.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
work=$(mktemp -d "$PWD/build/pi-sidebar-interactions.XXXXXX")
trap 'rm -rf "$work"' EXIT
source scripts/harness-cracore.sh
# Copy each method verbatim, omitting only the NSView override qualifier.
# Use the row's post-activation branch only. Stop Favorite drags before they
# would put data on a pasteboard or start a system dragging session.
python3 -I -B - "$work/Handlers.swift" <<'PY'
from pathlib import Path
import sys
ui = Path('Sources/Cra/UI')
sidebar = ui / 'Sidebar/List'
tabs = (ui/'Windows/MainWindowController+Tabs.swift').read_text()
rows = (sidebar/'SidebarRowViews.swift').read_text()
column = (sidebar/'SpaceColumnView.swift').read_text()
listing = (sidebar/'SpaceListView.swift').read_text()
def method(text, head, start=0):
    a=text.index('    '+head, start)
    b=text.index('\n    }', a)+6
    return text[a:b].replace('    override func ', '    func ',1)+'\n'
output = 'import AppKit\nimport CraCore\n'
output += 'extension MainWindowController {\n'
output += method(tabs,'static func piOpenModifiedClick(')
output += method(tabs,'func openTabInLittleWindow(')
output += '}\nextension SampleList {\n'+method(listing,'func clickTab(')+'}\n'
output += 'extension SampleRow {\n'
rid=rows.index('class SidebarRowView: NSView')
down = method(rows, 'override func mouseDown(with event:',rid)
output += '    func mouseDown(with event: NSEvent) {\n'+down[down.index('        let point = convert(event.locationInWindow, from: nil)\n        press = (event, point)'):]
output += method(rows,'override func mouseDragged(with event:',rid)
output += method(rows,'override func mouseUp(with event:',rid)
tabid = rows.index('final class TabRowView:')
output += method(rows,'override func pressDown(',tabid)+method(rows,'override func click(',tabid)
output += '}\nextension SampleFavorite {\n'
fav=column.index('if MainWindowController.piOpenModifiedClick(')
begin=column.rindex('    override func mouseDown(with event:',0,fav)
output += method(column,'override func mouseDown(with event:',begin)
drag=method(column,'override func mouseDragged(with event:',begin)
output += drag[:drag.index('        let pb = NSPasteboardItem()')]+'    }\n'
output += method(column,'override func mouseUp(with event:',begin)
output += '}\n'
assert output.count("if MainWindowController.piOpenModifiedClick(")==2
assert 'NSPasteboard' not in output and 'NSApp.activate(' not in output
Path(sys.argv[1]).write_text(output)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/UI/ReduceMotion.swift \
    Sources/Cra/UI/Sidebar/{SidebarHoverFade,SidebarPressFill,List/PiSidebarClick}.swift \
    "$work/Handlers.swift" Tests/PiSidebarInteractionTests.swift -o "$work/check"
export HOME="$work" CFFIXED_USER_HOME="$work" CRA_DATA_DIR="$work" PI_DATA_DIR="$work"
unset CRA_TEST_REDUCE
"$work/check"
