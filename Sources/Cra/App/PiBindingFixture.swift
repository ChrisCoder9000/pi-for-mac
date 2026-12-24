import AppKit

/// Called only from the isolated, explicitly enabled keyboard scenario. User
/// events still travel through the ordinary window and page event handlers.
/// The fixture accepts neither paths, shortcut data nor command names.
@MainActor
enum PiBindingFixture {
    static func run(_ step: String, store: SidebarStore, bindings: KeyBindingRegistry) {
        switch step {
        case "notesOn", "notesOff", "notesRead", "notesConflict", "notesClearConflict", "notesRemove":
            switch step {
            case "notesOn": bindings.setNoteKeys(true)
            case "notesOff": bindings.setNoteKeys(false)
            case "notesConflict": bindings.setShortcuts([Shortcut("n", [.control, .option])], for: "newTab")
            case "notesClearConflict": bindings.resetShortcuts(for: "newTab")
            case "notesRemove": bindings.setShortcuts([], for: "piNewNoteSplit")
            default: break
            }
            let single = bindings.action("piNewNote")?.primary != nil
            let split = bindings.action("piNewNoteSplit")?.primary != nil
            let commands = ["piNewNote", "piNewNoteSplit"].allSatisfy { bindings.action($0)?.inCommandBar == true }
            CraLog.note("Pi Notes enabled=\(bindings.usesNoteKeys) single=\(single) split=\(split) commands=\(commands)")
        case "apply":
            do {
                let payload = Data(#"""
                {"format":"pi.shortcuts.v1","shortcuts":{
                    "newWindow":[{"key":"n","modifiers":1703936,"priority":"overrideWebView"}],
                    "newLittleWindow":[{"key":"k","modifiers":1441792,"priority":"promptAfterConsumedByWebView"}],
                    "openLibrary":[{"key":"l","modifiers":1179648,"priority":"low"}]
                }}
                """#.utf8)
                var plan = PiShortcutPlan(file: try PiShortcutFile(data: payload), registry: bindings,
                                          gestures: [:], menu: NSApp.mainMenu)
                plan.selected = plan.available
                let result = plan.result()
                guard result.conflicts.isEmpty, result.count == 3 else {
                    return CraLog.note("Pi binding fixture refused a collision or an unexpected profile")
                }
                try PiShortcutChange(before: plan.before, after: result.state).commit(
                    registry: bindings, gestures: { [:] }, write: { _ in false })
                CraLog.note("Pi binding fixture applied three choices")
            } catch { CraLog.note("Pi binding fixture could not apply the sample") }
        case "clear": bindings.setShortcuts([], for: "newWindow")
        case "single": bindings.resetShortcuts(for: "newWindow")
        case "all": bindings.resetOverrides()
        case "read":
            guard let window = bindings.action("newWindow"), let little = bindings.action("newLittleWindow"),
                  let menu = NSApp.mainMenu else { return }
            func menuMatches(_ action: KeyAction) -> Bool {
                guard let row = menu.items.compactMap({ $0.submenu }).flatMap({ $0.items })
                    .first(where: { $0.representedObject as? String == action.id }) else { return false }
                guard let key = action.primary else { return row.keyEquivalent.isEmpty }
                return key.matchesMenuEquivalent(row.keyEquivalent, modifiers: row.keyEquivalentModifierMask.rawValue)
            }
            let engine = SuggestionEngine(store: store, bindings: bindings)
            let suggestion = engine.suggestions(forActionsMatching: "New Little Window", currentTabID: nil)
                .items.first { $0.id == "cmd:newLittleWindow" }
            let help = EssentialShortcutsWindow.displayedKey(little.id, bindings: bindings)
            let matches = PiClassicControls.matches("little arc", action: little)
                && PiClassicControls.matches("new little window", action: little)
                && menuMatches(window) && menuMatches(little) && help == little.primary
                && suggestion?.trailing == little.primary?.display
            let priorities = [window.id, little.id, "openLibrary"].map { bindings.priority(of: $0).rawValue }
            CraLog.note("Pi binding fixture read window=\(window.primary?.display ?? "-") little=\(little.primary?.display ?? "-") consistent=\(matches) priorities=\(priorities.joined(separator: ","))")
        default: break
        }
    }
}
