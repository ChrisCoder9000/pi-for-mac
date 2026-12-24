import AppKit

// All account slots, windows and profiles below are synthetic. openPeek is a recorder.
extension PiShortcutTests {
    @MainActor static func classicActionChecks(registry: KeyBindingRegistry) throws {
        let app = AppDelegate()
        let main = MainWindowController()
        let source = UUID(), account = UUID(), work = UUID(), folder = UUID()
        let scoped = "https://mail.google.com/mail/u/2/#inbox"
        let generic = "https://mail.google.com/mail/"
        let favorites = main.focusedSpace.favoritesContainerID
        main.selectedTabID = source
        main.focusedSpace.profileID = work
        app.store.profiles[source] = work
        app.store.profiles[account] = work
        let fav = PiTestStore.EmailRow(id: account, tab: .init(savedURL: "https://mail.google.com/mail/u/2/#drafts"))
        app.store.favorites[favorites] = [fav]
        app.store.favorites[UUID()] = [.init(id: UUID(), tab: .init(savedURL: "https://mail.google.com/mail/u/9/#inbox"))]
        check(app.opened.isEmpty && app.store.consulted.isEmpty, "no activity before deliberate activation")
        func invoke(_ expected: String, _ label: String) {
            let count = app.opened.count
            PiClassicEmail.open(in: main, using: app)
            check(app.opened.count == count + 1 && app.opened.last?.0 == expected &&
                  app.opened.last?.1 == main.selectedTabID, label)
        }
        main.currentBrowser = .init(currentURL: "https://mail.google.com/mail/u/3/?compose=sample#sent/demo")
        invoke("https://mail.google.com/mail/u/3/#inbox", "active Gmail account wins and message details stay out")
        check(app.store.consulted.isEmpty, "current Gmail skips favorite lookup")
        main.currentBrowser = .init(currentURL: "https://local.example/")
        invoke(scoped, "same-profile Gmail favorite")
        check(app.store.consulted == [favorites], "consult only the focused Space's Favorites")
        app.store.profiles[account] = UUID()
        invoke(generic, "never use another profile's Gmail favorite")
        app.store.profiles[account] = work
        app.store.containers[source] = .init(id: folder)
        invoke(generic, "never borrow from another tab container")
        app.store.containers[account] = .init(id: folder)
        invoke(scoped, "same-container Gmail favorite")
        let second = UUID()
        app.store.profiles[second] = work
        app.store.containers[second] = .init(id: folder)
        app.store.favorites[favorites] = [fav, .init(id: second, tab: .init(savedURL: "https://mail.google.com/mail/u/6/"))]
        invoke(generic, "no arbitrary account guess between distinct favorites")
        main.isStandalone = true
        let prior = app.opened.count, reads = app.store.consulted.count
        PiClassicEmail.open(in: main, using: app)
        main.isIncognito = true
        PiClassicEmail.open(in: main, using: app)
        main.isStandalone = false
        main.isIncognito = false
        main.window?.attachedSheet = true
        PiClassicEmail.open(in: main, using: app)
        main.window = nil
        PiClassicEmail.open(in: main, using: app)
        PiClassicEmail.open(in: nil, using: app)
        check(app.opened.count == prior && app.store.consulted.count == reads, "no private, blank, sheet or missing-window side effect")
        for bad in ["http://mail.google.com/mail/u/0/", "https://mail.google.com.invalid/",
                    "https://mail.google.com@elsewhere.example/", "https://x@mail.google.com/",
                    "https://mail.google.com:8080/", "data:text/html,test", ""] {
            check(PiClassicEmail.inbox(bad) == nil, "only exact secure Gmail origins")
        }
        for suffix in ["not-a-slot", "0%2fother", "0000000000000", "0%3fquery"] {
            check(PiClassicEmail.inbox(generic + "u/" + suffix + "/") == generic, "never replay untrusted path components")
        }

        _ = NSApplication.shared
        func edit() -> NSMenu {
            let menu = NSMenu(title: "Edit")
            PiClassicEditing.install(in: menu, registry: registry)
            return menu
        }
        let menu = edit()
        let spelling = menu.item(withTitle: "Spelling and Grammar")?.submenu
        let font = menu.item(withTitle: "Format")?.submenu?.item(withTitle: "Font")?.submenu
        let definitions: [(NSMenu?, String, String, String, Int)] = [
            (spelling, "Show Spelling and Grammar", ":", "showGuessPanel:", 0),
            (spelling, "Check Document Now", ";", "checkSpelling:", 0),
            (font, "Bold", "b", "addFontTrait:", 2),
            (font, "Italic", "i", "addFontTrait:", 1),
            (font, "Underline", "u", "underline:", 0)
        ]
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 120, height: 48))
        editor.isRichText = true
        editor.string = "Local fixture"
        editor.setSelectedRange(NSRange(location: 0, length: 5))
        for (group, title, key, action, tag) in definitions {
            let row = group?.item(withTitle: title)
            check(row?.action == NSSelectorFromString(action) && row?.tag == tag, "Arc action and tag for " + title)
            check(row?.keyEquivalent == key && row?.keyEquivalentModifierMask == .command, "Arc key for " + title)
            check(tag == 0 ? row?.target == nil : row?.target === NSFontManager.shared, "Arc responder for " + title)
            let receiver: NSObject = tag == 0 ? editor : NSFontManager.shared
            check(receiver.responds(to: NSSelectorFromString(action)), "native selector supported for " + title)
        }
        let underline = font!.item(withTitle: "Underline")!
        check(NSApp.sendAction(underline.action!, to: editor, from: underline), "native underline action delivered")
        check(editor.textStorage?.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int == 1, "selected text underlined")
        check(editor.textStorage?.attribute(.underlineStyle, at: 7, effectiveRange: nil) == nil, "unselected text intact")
        let email = Shortcut("e", [.command, .shift])
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift, .command], timestamp: 0,
                                    windowNumber: 0, context: nil, characters: "E", charactersIgnoringModifiers: "E",
                                    isARepeat: false, keyCode: 14)!
        check(registry.action(for: event)?.id == "peekEmail", "Shift-Command-E dispatch")
        check(registry.action("peekEmail")?.inCommandBar == true, "mail command searchable")
        check(PiClassicControls.matches("gmail", action: registry.action("peekEmail")!), "search by Gmail")
        check(registry.action("peekEmail")?.primary == email, "email default")
        check(registry.action("newIncognitoWindow")?.primary == Shortcut("n", [.command, .shift])
              && registry.action("newFolder")?.shortcuts == [], "Incognito retains the conflicting New Folder key")
        let importFile = try PiShortcutFile(data: Data(#"{"newFolder":[{"key":"b","modifiers":1048576}]}"#.utf8))
        let imported = PiShortcutPlan(file: importFile, registry: registry, gestures: [:], menu: menu)
        check(imported.available == [0], "native formatting key yields to imported personal command")
        registry.setShortcuts([Shortcut("b", .command), Shortcut(";", [.command, .shift]), email], for: "newFolder")
        let custom = edit()
        let bold = custom.item(withTitle: "Format")?.submenu?.item(withTitle: "Font")?.submenu?.item(withTitle: "Bold")
        check(bold?.keyEquivalent == "" && bold?.action == NSSelectorFromString("addFontTrait:"), "personal assignment keeps the menu command without its key")
        let grammar = custom.item(withTitle: "Spelling and Grammar")?.submenu
        check(grammar?.item(withTitle: "Show Spelling and Grammar")?.keyEquivalent == "", "personal Shift-semicolon wins")
        check(grammar?.item(withTitle: "Check Document Now")?.keyEquivalent == ";", "other spelling key untouched")
        check(registry.action("peekEmail")?.shortcuts.isEmpty == true, "personal shortcuts win over historical mail")
        check(registry.action(for: event)?.id == "newFolder", "personal assignment receives key event")
        registry.resetShortcuts(for: "newFolder")
        check(registry.action("peekEmail")?.primary == email, "reset restores default mail key")
        registry.setShortcuts([], for: "peekEmail")
        check(registry.action("peekEmail")?.shortcuts.isEmpty == true, "explicit clear stays clear")
        check(registry.action(for: event) == nil, "cleared email shortcut is inert")
        registry.resetShortcuts(for: "peekEmail")
        print("Pi registry · \(registry.actions.count) actions · \(registry.actions.filter(\.inCommandBar).count) in Command Bar")
    }
}
