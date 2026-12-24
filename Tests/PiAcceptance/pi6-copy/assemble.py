"""Inject real handler arms into the Swift-only test adapter. Fail closed if sources change."""
from pathlib import Path
import sys
src = Path(sys.argv[3])/'Sources/Cra'
win = src/'UI/Windows'
a = (src/'App/AppDelegate.swift').read_text()
l = Path(sys.argv[2]).read_text()
w = (win/'LittleWindowController.swift').read_text()
m = (win/'MainWindowController.swift').read_text()
p = (win/'MainWindowController+PageWindows.swift').read_text()
h = (win/'PeekInWindow.swift').read_text()
def seg(s, first, after):
    i = s.index(first)
    return s[i:s.index(after, i+len(first))]
def member(s, first):
    return seg(s, first, '\n    }')+'\n    }'
def line(s, first): return seg(s, first, '\n')
fragments = dict(
    PASTE=member(a,'static let pasteboard: NSPasteboard')+'()',
    MAIN_COPY=member(a,'private func copy(_ s: String)'),
    KEYS=seg(a,'var keyLittleWindow: LittleWindowController?', '        // No key window')+' return nil }',
    ROUTE=line(a,'if let little = keyLittleWindow, little.handle(action: id)'),
    MAIN_SWITCH=seg(a,'let current = store.selectedTabID\n        switch id {','        case "newLittleWindow"'),
    MAIN_CASE=seg(a,'case "copyURL":','        case "copyURLQuote"'),
    RELOAD=seg(a,'case "reload":','        case "hardReload":'),
    FRONT=member(p,'var frontPeek:'),
    SIDE_PEEK=member(p,'var sidebarPeek:'),
    SYNC=member(p,'func syncPeekAddress()'),
    SIDE_RELOAD=seg(m,'sidebarActions.reload = ', '        // A new space'),
    SIDE_COPY=seg(m,'if id == "copyURL", let peek = self?.sidebarPeek','\n        }'),
    KEYS_IN=member(h,'var hasKeysInWindow:'),
    LITTLE_ROUTE=seg(l,'if PeekBrowserWindowActions.goesToBrowserWindow','        // ⌘W on the card'),
    LITTLE_RELOAD=line(l,'case "reload":'),
    LITTLE_CASE=seg(l,'case "copyURL":','        case "viewSource"'),
    LITTLE_COPY=member(l,'private func copy(_ s: String)'),
    LITTLE_URL=member(l,'func copyURL()'),
    URL=line(w,'var currentURL: String'),
    CARD_RELOAD=seg(w,'bar.onReload = ', '            bar.onEditURL'),
    CARD_COPY=line(w,'bar.onCopy = ')
)
s=Path('Adapter.swift.in').read_text()
for k,v in fragments.items():
    assert s.count('@'+k+'@')==1,k
    s=s.replace('@'+k+'@',v)
assert 'import AppKit' not in s and 'import Cocoa' not in s
assert 'final class NSPasteboard' in s
Path(sys.argv[1]).write_text(s)
