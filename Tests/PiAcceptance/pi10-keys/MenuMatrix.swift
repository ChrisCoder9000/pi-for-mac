import AppKit

@MainActor private final class Sink: NSObject {
    private(set) var received: [String] = []
    @objc func selectRow(_ item: NSMenuItem) {
        received.append(item.representedObject as? String ?? "")
    }
    func reset() { received.removeAll() }
}

/// Use Pi's real shortcut registry to assign native rows. Deliver to a recording
/// recipient so the test cannot open a URL, quit, share or change the system.
@main @MainActor enum MenuMatrix {
    static func main() {
        let home = ProcessInfo.processInfo.environment
        guard let root = home["PI_DATA_DIR"], root.contains("/pi10-all-keys."),
              root == home["CRA_DATA_DIR"], root.hasSuffix("/home/data") else { exit(2) }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let registry = KeyBindingRegistry.shared
        let target = Sink()
        let main = NSMenu(title: "Main")
        let group = NSMenuItem()
        let menu = NSMenu(title: "Commands")
        main.addItem(group)
        group.submenu = menu
        let row = NSMenuItem(title: "", action: #selector(Sink.selectRow(_:)), keyEquivalent: "")
        row.target = target
        menu.addItem(row)
        func event(_ key: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                             context: nil, characters: key, charactersIgnoringModifiers: key,
                             isARepeat: false, keyCode: code)!
        }
        let codes: [UInt16] = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6]
        var total = 0, failed = 0
        for classic in [false,true] {
            if registry.usesNoteKeys != classic { precondition(registry.setNoteKeys(classic)) }
            let baseline = registry.actions
            precondition(baseline.count == 186)
            precondition(baseline.first { $0.id == "piImportedHistory" }?.shortcuts.isEmpty == true)
            for (index, item) in baseline.enumerated() {
                let key = String(UnicodeScalar(97 + index % 26)!)
                let code = codes[index % 26]
                let plain = event(key, code, .command)
                let shift = event(key.uppercased(), code, [.command, .shift])
                let chord = Shortcut(key,[.shift,.command])
                row.title = item.id
                row.representedObject = item.id
                registry.setShortcuts([chord],for: item.id)
                row.showShortcut(of: item.id)
                for hidden in [false, true] {
                    row.isHidden = hidden
                    row.allowsKeyEquivalentWhenHidden = hidden
                    target.reset()
                    let rejected = !main.performKeyEquivalent(with: plain) && target.received.isEmpty
                    let accepted = main.performKeyEquivalent(with: shift) && target.received == [item.id]
                    let stored = registry.action(item.id)?.primary == chord
                    let ok = rejected && accepted && stored
                    print(ok ? "PASS" : "FAIL", classic ? "Classic" : "Default", item.id,
                          key.uppercased(), hidden ? "Hidden" : "Visible", rejected, accepted, stored)
                    total += 1
                    if !ok { failed += 1 }
                }
                registry.setShortcuts([],for: item.id)
                row.showShortcut(of: item.id)
                target.reset()
                precondition(row.keyEquivalent.isEmpty && !main.performKeyEquivalent(with: shift) && target.received.isEmpty)
                registry.setShortcuts(item.shortcuts,for: item.id)
            }
        }
        print("Examined", total, "combinations. Failed",failed)
        precondition(total == 744)
        if failed > 0 { exit(1) }
    }
}
