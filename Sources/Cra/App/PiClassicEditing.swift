import AppKit

@MainActor enum PiClassicEditing {
    static func install(in menu: NSMenu, registry: KeyBindingRegistry) {
        let shortcuts = Set((registry.actions + registry.tabActions).flatMap(\.shortcuts))
        func group(_ title: String, in parent: NSMenu) -> NSMenu {
            let child = NSMenu(title: title)
            parent.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = child
            return child
        }
        func add(_ menu: NSMenu, _ title: String, _ key: String, _ action: String, tag: Int = 0) {
            // The nib uses the literal colon. Pi records Shift-semicolon on a US layout.
            let chord = key == ":" ? Shortcut(";", [.command, .shift]) : Shortcut(key, .command)
            let row = menu.addItem(withTitle: title, action: NSSelectorFromString(action),
                                   keyEquivalent: shortcuts.contains(chord) ? "" : key)
            row.keyEquivalentModifierMask = .command
            row.identifier = .init("PiClassicEditing")
            if tag != 0 { row.tag = tag; row.target = NSFontManager.shared }
        }
        let spelling = group("Spelling and Grammar", in: menu)
        add(spelling, "Show Spelling and Grammar", ":", "showGuessPanel:")
        add(spelling, "Check Document Now", ";", "checkSpelling:")
        let format = group("Format", in: menu)
        let font = group("Font", in: format)
        // The font manager interprets these tags as NSFontTraitMask values.
        add(font, "Bold", "b", "addFontTrait:", tag: 2)
        add(font, "Italic", "i", "addFontTrait:", tag: 1)
        add(font, "Underline", "u", "underline:")
    }
}
