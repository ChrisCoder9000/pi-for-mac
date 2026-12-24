"""Compile the production handler and routing code against in-memory, synthetic fixtures."""
from pathlib import Path
import sys
src = Path(sys.argv[1])/'Sources/Cra'
tmp = Path(sys.argv[2])
win = src/'UI/Windows'
a = (src/'App/AppDelegate.swift').read_text()
s = (src/'Services/SidebarStore.swift').read_text()
e = (tmp/'Sources/Cra/Services/SuggestionEngine.swift').read_text()
m = (win/'MainWindowController.swift').read_text()
c = (win/'MainWindowController+CommandBar.swift').read_text()
t = (win/'ShinyToast.swift').read_text()
def seg(s, first, after):
    i = s.index(first)
    return s[i:s.index(after, i+len(first))]
def member(s, first):
    return seg(s, first, '\n    }')+'\n    }'
def line(s, first): return seg(s, first, '\n')
def make(name, fragments):
    out=Path(name+'.swift.in').read_text()
    for k,v in fragments.items():
        assert out.count('@'+k+'@')==1,k
        out=out.replace('@'+k+'@',v)
    if name=='Paste':
        assert 'import AppKit' not in out and 'import Cocoa' not in out
        assert 'final class NSPasteboard' in out and 'enum NSApp ' in out and 'enum NSSound ' in out
    if name=='Toast':
        assert 'NSPasteboard' not in out and 'NSApplication' not in out and 'NSSharingServicePicker' not in out
    (tmp/(name+'.swift')).write_text(out)
make('Paste',dict(
    PASTEBOARD=member(a,'static let pasteboard: NSPasteboard')+'()',
    CASE=seg(a,'case "pasteAndGo":', '        case "savePageAs"'),
    HANDLER=member(a,'func pasteAndGo(clipboard:'),
    FIELD=member(a,'private func textFieldHasKey(in window:'),
    PAGE=member(a,'private func pageFieldHasKey(in window:'),
    OPEN=seg(m,'sidebarActions.openTyped = ','        sidebarActions.focusPane'),
    FOCUSED=line(m,'var focusedSpaceID: UUID { store.focusedSpaceID'),
    TYPING=line(c,'var typingProfile: UUID?'),
    CHECK=line(c,'func isAddress(_ typed: String)'),
    HISTORY=member(s,'func typedHosts(profile:'),
    ISADDRESS=member(s,'func isAddress(_ typed: String, profile:'),
    ACTIVE=member(s,'private func windowIndex('),
    WINDOW=line(s,'func window(_ id: UUID?'),
    SPACE=member(s,'func focusedSpaceID(window'),
    PROFILE=member(s,'func profileID(space'),
    PROFILE_PATH=member(s,'func profilePath(space:') if 'func profilePath(space:' in s else member(s,'func profilePath(space sid:'),
    PROFILE_DIR=member(s,'func profilePath(profile id:'),
    FIND=line(s,'func profile(_ id:'),
    CONTAINER=member(s,'private func newTabContainer('),
    GET_CONTAINER=line(s,'func container(_ id:'),
    CREATE=member(s,'func createTab(url:'),
    SEARCH=member(e,'func searchURL(_ text:'),
    ADDRESS=line(e,'static func urlFromInput(_ s:'),
    ENGINECACHE=line(e, 'private var enginesReadScope:') if 'private var enginesReadScope:' in e else '',
    ENGINES=member(e,'private var engines: (default:'),
))
# TOAST
def fake_window(v): return v.replace('window: NSWindow','window: SyntheticWindow')
make('Toast', dict(
    GLYPH=seg(t,'Action(title: L10n.tr("Share")', ', run: {}')+')',
    CONSTANTS=seg(t,'static let glyphHeight:', '    private let panel:'),
    VARIABLES=seg(t,'private let pill =', '    private var hide:')+
        seg(t,'private var buttonTint =', '    init() {'),
    INIT=seg(t,'pill.cornerRadius = Self.cornerRadius', '        view.layer?.addSublayer(pill)'),
    COLORS=line(t,'typealias Colors =')+'\n'+member(t,'static func colors(_ tones:'),
    FRAME=fake_window(member(t,'private func panelFrame(')),
    LAYOUT=fake_window(member(t,'private func layOut(page:')),
    CARET=member(t,'private func layOutCaret('),
    COPY_TEXT=seg(a[a.index('case "copyURL":'):],'L10n.tr("Copied Current URL")',', action:'),
))
