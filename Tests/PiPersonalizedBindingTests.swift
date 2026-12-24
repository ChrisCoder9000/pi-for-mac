import AppKit

// No window is opened. Key events are constructed in memory, keyboard layouts
// are process-local substitutions, and system hotkey registration is simulated.
enum TestScreen { static var screen: NSScreen? { nil } }

@main @MainActor enum PiPersonalizedBindingTests {
    static var count = 0
    static func check(_ condition: Bool, _ why: String) {
        guard condition else {
            FileHandle.standardError.write(Data(("FAIL " + why + "\n").utf8))
            exit(1)
        }
        count += 1
        print("PASS " + why)
    }

    static let id = UUID(uuidString: "B0000000-0000-0000-0000-000000000127")!
    static var pin: String { PinnedTabShortcut.actionID(for: id) }
    static let pinKey = KeyChord("p", [.control, .option, .command, .shift])
    static let alt = KeyChord("n", [.option, .command, .shift])
    static let little = KeyChord("k", [.control, .shift, .command])
    static let original = KeyChord("n", .command)
    static var registry: KeyBindingRegistry { .shared }
    static func event(_ key: KeyChord, code: UInt16, char: String? = nil) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: key.flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: char ?? key.key, charactersIgnoringModifiers: char ?? key.key, isARepeat: false,
            keyCode: code)!
    }

    static func plan(_ record: String, pinVisible: Bool = false) throws -> PiShortcutPlan {
        let file = try PiShortcutFile(data: Data(record.utf8))
        var preview = PiShortcutPlan(file: file, registry: registry, gestures: [:], pinTitle: { tab in
            pinVisible && tab == id ? "Same title" : nil
        })
        preview.selected = preview.available
        return preview
    }
    static func apply(_ model: PiShortcutPlan) throws {
        let result = model.result()
        check(result.conflicts.isEmpty && result.count > 0, "reviewed import is conflict-free")
        try PiShortcutChange(before: model.before, after: result.state).commit(
            registry: registry, gestures: { [:] }, write: { _ in false })
    }
    static func checkMenu(_ item: NSMenuItem, _ expected: KeyChord?) {
        item.showShortcut(of: "newWindow")
        check(item.keyEquivalent == (expected?.key ?? "") && item.keyEquivalentModifierMask == (expected?.flags ?? []),
              "reused New Window menu row shows " + (expected?.display ?? "no key"))
    }

    static func main() throws {
        let env = ProcessInfo.processInfo.environment
        guard let data = env["CRA_DATA_DIR"], let home = env["CFFIXED_USER_HOME"],
              data == home + "/data", URL(fileURLWithPath: home).lastPathComponent.hasPrefix("pi-bindings.") else {
            fatalError("isolated test directory required")
        }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let phase = CommandLine.arguments.last!
        let row = NSMenuItem(title: "New Window", action: nil, keyEquivalent: "")
        let pinRecord = #"{"format":"pi.shortcuts.v1","shortcuts":{"\#(pin)":[{"key":"p","modifiers":1966080}]}}"#
        let missing = #"{"format":"pi.shortcuts.v1","shortcuts":{"space:missing":[{"key":"p","modifiers":1966080}],"extension:missing":[{"key":"p","modifiers":1966080}]}}"#
        let unavailable = try plan(missing)
        check(unavailable.entries.count == 2 && unavailable.available.isEmpty && unavailable.result().state == unavailable.before,
              "unmapped Space and extension references remain inert")
        let blocked = try plan(pinRecord)
        check(blocked.available.isEmpty && blocked.result().state == blocked.before, "missing pin cannot be imported")
        let global = GlobalHotkeyRegistration()
        var attempts = 0, removals = 0
        func request(_ key: KeyChord, _ code: UInt32?, _ granted: Bool, enabled: Bool = true) {
            let choice = GlobalShortcut.registrable([key], enabled: enabled)
            global.update(choice, code: choice == nil ? nil : code, remove: { removals += 1 }, register: { _, _ in
                attempts += 1
                return granted
            })
        }
        request(little, 40, true, enabled: false)
        check(global.active == nil && attempts == 0, "disabled global shortcut stays unregistered")
        request(little, 40, false)
        check(global.active == nil && global.unavailable == little && attempts == 1, "simulated system conflict leaves no registration")
        request(little, 40, true)
        request(little, 40, true)
        check(global.active == little && global.unavailable == nil && attempts == 2, "retry succeeds and repeated preference is idempotent")
        request(alt, 45, false)
        check(global.active == nil && global.unavailable == alt && removals == 1, "failed replacement releases the previous global key")
        request(alt, nil, true)
        check(global.active == nil && attempts == 3, "missing layout mapping cannot register")
        request(little, 40, true, enabled: false)
        check(global.unavailable == nil, "turning off a failed request clears its warning")

        switch phase {
        case "apply":
            checkMenu(row, original)
            let importSource = #"""
            {"format":"pi.shortcuts.v1","shortcuts":{
                "newWindow":[{"key":"n","modifiers":1703936,"priority":"overrideWebView"}],
                "newLittleWindow":[{"key":"k","modifiers":1441792,"priority":"promptAfterConsumedByWebView"}],
                "openLibrary":[{"key":"l","modifiers":1179648,"priority":"low"}]
            }}
            """#
            try apply(plan(importSource))
            checkMenu(row, alt)
            for (layout, char) in [("US","N"), ("Russian","Т")] {
                KeyboardLayoutCharacters.testLayout = "com.apple.keylayout." + layout
                check(registry.action(for: event(alt, code: 45, char: char))?.id == "newWindow", "remap on " + layout)
                check(registry.displacedWindowDefault(event(original, code: 45, char: char)), "retired window key on " + layout)
                check(!registry.displacedWindowDefault(event(alt, code: 45, char: char)), "keep alternate on " + layout)
                check(registry.action(for: event(original, code: 45)) == nil, "former key inactive on " + layout)
            }
            KeyboardLayoutCharacters.testLayout = nil
            let collision = try plan(pinRecord.replacingOccurrences(of: #""p","modifiers":1966080"#, with: #""t","modifiers":1048576"#), pinVisible: true)
            check(!collision.result().conflicts.isEmpty, "pin cannot take an existing command")
            let invalid = try plan(pinRecord.replacingOccurrences(of: "1966080", with: "524288"), pinVisible: true)
            check(invalid.available.isEmpty, "option-only pin refused")
            let arc = try plan(#"[{"action":{"identifier":"\#(pin)"},"binding":{"keyEquivalent":"p","deviceIndependentModifierFlags":1966080}}]"#, pinVisible: true)
            check(arc.available.isEmpty, "an Arc row cannot claim a Pi pin by name")
            let mapped = try plan(pinRecord, pinVisible: true)
            check(mapped.title(pin).contains("Same title"), "preview identifies the matching pin")
            try apply(mapped)
            registry.canSwitchToTab = { $0 == id }
            check(registry.action(for: event(pinKey, code: 35))?.id == pin, "mapped pin receives the chord")
            registry.canSwitchToTab = { _ in false }
            check(registry.action(for: event(pinKey, code: 35)) == nil, "removed pin does not redirect")
        case "clear":
            registry.canSwitchToTab = { _ in false }
            check(registry.action(for: event(pinKey, code: 35)) == nil, "missing pin remains inactive after process restart")
            check(registry.tabActions.first?.id == pin, "missing pin stays available for user review")
            registry.canSwitchToTab = { $0 == id }
            check(registry.action(for: event(pinKey, code: 35))?.id == pin, "restoring the exact pin reactivates its key")
            checkMenu(row, alt)
            check(registry.priority(of: "newWindow") == .preferCra && registry.priority(of: "newLittleWindow") == .useBoth
                  && registry.priority(of: "openLibrary") == .preferWebsites, "all three page priorities survive restart")
            let littleAction = registry.action("newLittleWindow")!
            check(PiClassicControls.matches("little arc", action: littleAction) && PiClassicControls.matches("New Little Window", action: littleAction)
                  && PiClassicControls.matches("⌃⇧⌘K", action: littleAction), "find customized action by old name, new name and effective key")
            check(EssentialShortcutsWindow.displayedKey(littleAction.id, bindings: registry) == little, "Essential Shortcuts shows the customized key")
            try apply(plan(#"{"format":"pi.shortcuts.v1","shortcuts":{"newWindow":[],"\#(pin)":[]}}"#, pinVisible: true))
            checkMenu(row, nil)
            check(registry.action(for: event(alt, code: 45)) == nil && registry.action(for: event(original, code: 45)) == nil, "neither key triggers cleared New Window")
            check(registry.tabActions.isEmpty && registry.importSnapshot.shortcuts[pin] == nil, "cleared pin has no stale override")
        case "reset":
            checkMenu(row, nil)
            check(registry.action("newWindow")?.shortcuts == [], "explicit clear survives process restart")
            registry.resetShortcuts(for: "newWindow")
            checkMenu(row, original)
            check(registry.action(for: event(original, code: 45))?.id == "newWindow", "one reset restores Command N")
            check(!registry.displacedWindowDefault(event(original, code: 45)), "full dispatch after reset")
            check(EssentialShortcutsWindow.displayedKey("newLittleWindow", bindings: registry) == little, "one reset preserves unrelated customization")
            registry.setShortcuts([], for: "newLittleWindow")
            check(EssentialShortcutsWindow.displayedKey("newLittleWindow", bindings: registry) == nil, "Help never reinstates a cleared shortcut")
            registry.resetOverrides()
        case "fresh":
            checkMenu(row, original)
            check(registry.importSnapshot == KeyBindingOverrides() && registry.tabActions.isEmpty, "reset all persists after another restart")
            check(registry.action(for: event(original, code: 45))?.id == "newWindow", "restored key resolves after restart")
        default: fatalError("unknown fixture phase")
        }
        print("Pi binding " + phase + " · " + String(count) + " checks passed")
    }
}
