import AppKit

@MainActor private final class Recipient: NSObject {
    var count = 0
    @objc func selected(_ item: NSMenuItem) { count += 1 }
}

@main @MainActor enum MenuProbe {
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let registry = KeyBindingRegistry.shared
        let routing = Recipient()
        let root = NSMenu(title: "Probe")
        let group = NSMenuItem()
        let tabs = NSMenu(title: "Tabs")
        root.addItem(group)
        group.submenu = tabs
        let row = NSMenuItem(title: "Peek Email", action: #selector(Recipient.selected(_:)), keyEquivalent: "")
        row.target = routing
        row.isHidden = true
        row.allowsKeyEquivalentWhenHidden = true
        tabs.addItem(row)
        row.showShortcut(of: "peekEmail")
        print("Menu letter", row.keyEquivalent, "mask", row.keyEquivalentModifierMask.rawValue)

        func key(_ value: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                             context: nil, characters: value, charactersIgnoringModifiers: value,
                             isARepeat: false, keyCode: code)!
        }
        let plain = key("e", 14, .command)
        let shifted = key("E", 14, [.shift, .command])
        var failures = 0
        func check(_ result: Bool, _ label: String) {
            print(result ? "PASS" : "FAIL", label)
            if !result { failures += 1 }
        }
        check(registry.action(for: plain)?.id == "openExtensions", "registry ⌘E")
        check(registry.action(for: shifted)?.id == "peekEmail", "registry ⇧⌘E")
        check(!root.performKeyEquivalent(with: plain) && routing.count == 0, "hidden Peek Email leaves ⌘E alone")
        routing.count = 0
        check(root.performKeyEquivalent(with: shifted) && routing.count == 1, "hidden Peek Email takes ⇧⌘E exactly once")
        check(registry.action("peekEmail")?.primary?.key == "e", "stored key stays lowercase")

        // Exercise every default ⇧⌘ letter as an independent menu row. Installing
        // a competing ⌘ row in front would mask an overly broad AppKit match.
        let codes: [Character: UInt16] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7,
            "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
            "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37,
            "j": 38, "k": 40, "n": 45, "m": 46
        ]
        for action in registry.actions {
            guard let chord = action.primary, chord.flags == [.command, .shift],
                  chord.key.count == 1, let initial = chord.key.first, let code = codes[initial] else { continue }
            row.showShortcut(of: action.id)
            row.isHidden = action.id == "peekEmail"
            routing.count = 0
            let lower = key(chord.key, code, .command)
            let upper = key(chord.key.uppercased(), code, [.command, .shift])
            check(!root.performKeyEquivalent(with: lower) && routing.count == 0, "\(action.id) ignores ⌘\(chord.key.uppercased())")
            routing.count = 0
            check(root.performKeyEquivalent(with: upper) && routing.count == 1, "\(action.id) handles ⇧⌘\(chord.key.uppercased()) once")
        }
        row.isHidden = true

        let remap = KeyChord("y", [.command, .shift])
        registry.setShortcuts([remap], for: "peekEmail")
        row.showShortcut(of: "peekEmail")
        routing.count = 0
        check(!root.performKeyEquivalent(with: shifted), "old key released")
        check(!root.performKeyEquivalent(with: key("y", 16, .command)), "personal ⇧⌘Y leaves ⌘Y alone")
        routing.count = 0
        check(root.performKeyEquivalent(with: key("Y", 16, [.shift, .command])) && routing.count == 1, "personal ⇧⌘Y")
        for chord in [KeyChord("n", [.command, .shift, .option]), KeyChord("+", [.command, .shift]), KeyChord("ü", [.command, .shift])] {
            registry.setShortcuts([chord], for: "peekEmail")
            row.showShortcut(of: "peekEmail")
            check(row.keyEquivalent == chord.key && row.keyEquivalentModifierMask == chord.flags, "preserved " + chord.key)
        }
        registry.setShortcuts([], for: "peekEmail")
        row.showShortcut(of: "peekEmail")
        check(row.keyEquivalent.isEmpty && row.keyEquivalentModifierMask.isEmpty, "cleared assignment")
        if failures > 0 { exit(1) }
    }
}
