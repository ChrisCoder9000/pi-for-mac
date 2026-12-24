#!/bin/bash
# Exercise AppKit selection formats on a unique test pasteboard. Never send
# cut:, copy:, paste: or performTextFinderAction: to the operating system.
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
run="$(mktemp -d "${PI_TEST_ROOT:-$PWD/build}/pi8-edit.XXXXXX")"
echo "Testing AppKit in $run"
mkdir "$run/home"
python3 -I - "$run/main.swift" <<'PY'
from pathlib import Path
import sys
src=Path("Sources/Cra/App/AppDelegate.swift").read_text()
builder=src[src.index("    private func std(_ title:"):src.index("    /// Cra ▸ Services, AppKit")]
replace=src[src.index('        let replace = std("Find and Replace…",'):src.index('        for id in ["findNext", "findPrevious"')]
selection=Path("Sources/Cra/UI/Windows/MainWindowController.swift").read_text()
method=selection[selection.index('    func useSelectionForFind()'):selection.index('    /// Find… (⌘F)')]
assert method.count("NSPasteboard(name: .find)")==1
method=method.replace("NSPasteboard(name: .find)","self.board")
Path(sys.argv[1]).write_text('''import AppKit

@MainActor final class Probe {
    func verify(_ value: Bool, line: Int = #line) { if !value { print("FAIL line",line) ; exit(1) } }
    var nativePageShortcuts = [NSMenuItem]()
    let board = NSPasteboard.withUniqueName()
    var selection: String?
    var query: String?
    func readPageSelection(_ done: (String?)->Void) { done(selection) }
    func showFindBar(searching text: String) { query = text }
''' + method + builder + '''
    func check() {
        defer { board.releaseGlobally() }
        let find = NSMenu(title: "Find")
''' + replace + '''
        verify(find.items.count==1 && replace.keyEquivalent=="f")
        verify(replace.keyEquivalentModifierMask == [.command,.option])
        verify(replace.action == #selector(NSTextView.performTextFinderAction(_:)))
        verify(replace.tag == NSTextFinder.Action.showReplaceInterface.rawValue)
        selection = "   "
        useSelectionForFind()
        verify(query == nil)
        selection = "  π 漢字  "
        useSelectionForFind()
        verify(query == "π 漢字" && board.string(forType: .string) == query)
        print("PASS replace menu and selection-to-find with private board")

        let source = NSTextView(frame: .init(x:0,y:0,width:400,height:120))
        source.isRichText = true
        source.string = "A Blue Z"
        source.textStorage!.addAttribute(.font,value:NSFont.systemFont(ofSize:31),range:NSRange(location:2,length:4))
        source.setSelectedRange(NSRange(location:2,length:4))
        board.declareTypes([.string,.rtf], owner:nil)
        let selectionRange = source.selectedRange()
        let plain = (source.string as NSString).substring(with: selectionRange)
        guard let rich = source.rtf(from:selectionRange) else { exit(1) }
        verify(board.setString(plain,forType:.string))
        verify(board.setData(rich,forType:.rtf))
        verify(board.string(forType:.string) == "Blue" && source.string == "A Blue Z")
        source.insertText("", replacementRange:source.selectedRange())
        verify(source.string == "A  Z")
        for type in [NSPasteboard.PasteboardType.string, .rtf] {
            let target = NSTextView(frame:.init(x:0,y:0,width:400,height:120))
            target.isRichText = true
            target.string = "Before: red."
            target.font = NSFont.systemFont(ofSize:15)
            target.setSelectedRange(NSRange(location:8,length:3))
            verify(target.readSelection(from:board,type:type))
            verify(target.string=="Before: Blue.")
            let font = target.textStorage!.attribute(.font,at:9,effectiveRange:nil) as! NSFont
            verify(font.pointSize == (type == .string ? 15 : 31))
        }
        print("PASS private rich/plain selection transfers, source deletion, destination formats")
    }
}
_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
MainActor.assumeIsolated { let probe = Probe(); probe.check() }
''')
PY
xcrun swiftc -swift-version 5 "$run/main.swift" -o "$run/Probe"
HOME="$run/home" CFFIXED_USER_HOME="$run/home" TMPDIR="$run/" "$run/Probe" | tee "$run/run.log"
