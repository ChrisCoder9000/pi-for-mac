import AppKit
import SwiftUI

@main @MainActor enum WelcomeKeys {
    enum Action { case preview, sources, empty }
    static var tests = 0
    static var failures = 0

    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        for available in [true, false] {
            for loading in [false, true] { exercise(available: available, loading: loading) }
        }
        print("Welcome key equivalents passed \(tests - failures)/\(tests)")
        if failures > 0 { exit(1) }
    }

    static func exercise(available: Bool, loading: Bool) {
        var actions: [Action] = []
        let view = PiWelcome(sourceAvailable: available, loading: loading, error: nil, reducedMotion: true,
                             picker: Text("Test sidebar"), preview: { actions.append(.preview) },
                             moreSources: { actions.append(.sources) }, startEmpty: { actions.append(.empty) })
        let panel = PiImportPanel(contentRect: NSRect(x: -5000, y: -5000, width: 1280, height: 800),
                                  styleMask: [.titled], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: view)
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        panel.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))

        let shortcut: NSEvent.ModifierFlags = [.shift, .command]
        let imports: [Action] = available && !loading ? [.sources] : []
        func check(_ label: String, _ key: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags,
                   early: Bool = false, held: Bool = false, expected: [Action] = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                        timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: panel.windowNumber, context: nil,
                                        characters: key, charactersIgnoringModifiers: key,
                                        isARepeat: held, keyCode: code)!
            actions = []
            let handled = early ? panel.performImportShortcut(event) : panel.performKeyEquivalent(with: event)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.10))
            tests += 1
            let passed = actions == expected && handled == (held || !expected.isEmpty)
            if !passed { failures += 1 }
            print(passed ? "PASS" : "FAIL", "sidebar=\(available) loading=\(loading)", label,
                  "handled=\(handled)", "actions=\(actions)", "expected=\(expected)")
        }

        // The application checks this shortcut before AppKit routes the menu command.
        check("early ⇧⌘I", "I", 34, shortcut, early: true, expected: imports)
        check("⇧⌘i", "i", 34, shortcut, expected: imports)
        check("⇧⌘I", "I", 34, shortcut, expected: imports)
        check("held ⇧⌘I", "I", 34, shortcut, held: true)
        check("held ⇧⌘i", "i", 34, shortcut, early: true, held: true)
        check("i", "i", 34, [])
        check("⌘i", "i", 34, [.command])
        check("⇧I", "I", 34, [.shift])
        check("⇧⌘J", "J", 38, shortcut)
        check("⌥⇧⌘I", "I", 34, shortcut.union(.option))
        check("⌃⇧⌘I", "I", 34, shortcut.union(.control))
        check("fn⇧⌘I", "I", 34, shortcut.union(.function))
        check("⌥⇧⌘i", "i", 34, shortcut.union(.option))
        check("⌃⇧⌘i", "i", 34, shortcut.union(.control))
        check("fn⇧⌘i", "i", 34, shortcut.union(.function))
        check("Return", "\r", 36, [], expected: loading ? [] : [available ? .preview : .sources])
        check("Escape", "\u{1B}", 53, [], expected: [.empty])
    }
}
