from pathlib import Path
import sys
ui=Path('Sources/Cra')
s=(ui/'Services/PageStyle.swift').read_text()
a=(ui/'App/AppDelegate.swift').read_text()
e=(ui/'UI/Boosts/BoostEditor.swift').read_text()
tool=(ui/'UI/Boosts/BoostPageTools.swift').read_text()
def seg(s, first, after):
    i=s.index(first)
    return s[i:s.index(after,i+len(first))]
def member(s, first): return seg(s,first,'\n    }')+'\n    }'
def line(s, first): return seg(s,first,'\n')
recovery=(ui/'UI/Recovery/PiDocumentRecovery.swift').read_text()
parts=dict(
    ROW=seg(recovery,'private struct PiDocumentRow:', '\n@MainActor\nprivate struct PiRecoveryView'),
    TARGETS=seg(recovery,'private struct BoostTarget:', '    @ViewBuilder private func targetPicker'),
    RESTORE=member(recovery,'private func restore()'),
    SCOPE=member(a,'func boosts(for browser:'),
    HOOKS=seg(a,'PageStyle.scopedBoost =', '        WebKitBrowser.boostFilter'),
    STORAGE=seg(s,'private var boostCSS =','    /// Queued stylesheet'),
    APPLY=member(s,'func applyBoost(to'),
    SITE=line(s,'private static func site('),
    ATTACH=member(s,'private static func adopt(_ css:'),
    GUARD=member(s,'private static func boostGuard('),
    UPDATE=member(s,'func reapplyBoost('),
    NEW=member(e,'init(boost: Boost, source:'),
    EDIT=member(e,'func change(_ edit:'),
    RESET=member(e,'func resetAll()'),
    UNDO=line(e,'func undo()'),
    MODEL=line(e,'var boost: Boost { didSet'),
    TOOLS=member(tool,'private func page()'),
)
template=Path(__file__).with_name('Probe.in').read_text()
for k,v in parts.items():
    assert template.count('@'+k+'@')==1,k
    template=template.replace('@'+k+'@',v)
assert all(x not in template for x in ('import AppKit', 'NSPasteboard','URLSession'))
Path(sys.argv[1]).write_text(template)
