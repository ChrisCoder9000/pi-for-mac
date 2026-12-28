import AppKit

// Isolate the settings adapter in PiShortcutImport. No browser, application profile or Chromium process.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var store = PiTestStore()
    func perform(_ id: String) {}
    var opened: [(String, UUID?)] = []
    func openPeek(url: String, over parent: MainWindowController, fromTab source: UUID?) -> Bool {
        opened.append((url, source))
        return true
    }
}
@MainActor final class PiTestStore {
    var settings = AppSettings()
    func flushSaves() {}
    struct Bucket { var id: UUID }
    struct EmailTab { let savedURL: String; var url = "" }
    struct EmailRow { let id: UUID; let tab: EmailTab? }
    var profiles: [UUID: UUID] = [:]
    var containers: [UUID: Bucket] = [:]
    var favorites: [UUID: [EmailRow]] = [:]
    var consulted: [UUID] = []
    func item(_ id: UUID) -> SidebarItem? { nil }
    func profileID(item id: UUID) -> UUID? { profiles[id] }
    func container(ofItem id: UUID) -> Bucket? { containers[id] }
    func tabs(under id: UUID) -> [EmailRow] {
        consulted.append(id)
        return favorites[id] ?? []
    }
}
@MainActor final class MainWindowController {
    struct Window { var attachedSheet: Bool? }
    struct Space { var profileID: UUID?; var favoritesContainerID = UUID() }
    struct Browser { let currentURL: String }
    var isStandalone = false
    var isIncognito = false
    var window: Window? = Window()
    var selectedTabID: UUID?
    var focusedSpace = Space()
    var currentBrowser: Browser?
}

@main
enum PiShortcutTests {
    static var count = 0
    static func check(_ condition: Bool, _ why: String) {
        count += 1
        if !condition { print("FAIL \(why)"); exit(1) }
    }
    static func rejects(_ why: String, _ block: () throws -> Void) {
        do { try block(); check(false, why) } catch { check(true, why) }
    }

    @MainActor static func main() throws {
        let registry = KeyBindingRegistry()
        var settings = AppSettings()
        let settingsSnapshot = { PiShortcutState.gestureValues(settings) }
        let write: ([String: Bool]) -> Bool = { values in
            PiShortcutState.setGestures(values, on: &settings)
            return true
        }
        let data = AppPaths.file("keybindings.json")
        let cmdN = Shortcut("n", .command)
        let altN = Shortcut("n", [.command, .option, .shift])
        let note = Shortcut("n", [.control, .shift])
        let split = Shortcut("n", [.option, .control])
        func plan(_ content: String, pi: Bool = false) throws -> PiShortcutPlan {
            let file = try PiShortcutFile(data: Data(content.utf8), isPiBackup: pi)
            var p = PiShortcutPlan(file: file, registry: registry, gestures: settingsSnapshot())
            p.selected = p.available
            return p
        }
        func mainKey(_ chars: String, _ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                             context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: 45)!
        }
        check(registry.action("newWindow")?.primary == cmdN, "untouched New Window")
        check(!registry.usesNoteKeys && registry.action("piNewNote")?.primary == nil
            && registry.action("piNewNoteSplit")?.primary == nil, "Notes use modern defaults until explicitly enabled")
        check(registry.setNoteKeys(true), "enable classic keys")
        check(KeyBindingRegistry().usesNoteKeys, "opt-in survives a fresh registry")
        check(registry.action("piNewNote")?.primary == note && registry.action("piNewNoteSplit")?.primary == split, "Note keys")
        check(!PiNewWindowChooser.enabled, "chooser stays opt-in in a fresh profile")
        let windows = PiWindowChoice.ordered(["blank", "incognito", "blank", "unknown"])
        check(windows == [.blank, .incognito, .regular, .little], "window order repairs missing and duplicate entries")
        let moved = PiWindowChoice.moving(.regular, by: -1, in: windows)
        check(moved == [.blank, .regular, .incognito, .little], "window reordering")
        check(PiWindowChoice.ordered(moved.map(\.id)) == moved, "window order round-trip")
        for id in ["piNewWindowChooser", "piDirectWindow", "newBlankWindow", "newIncognitoWindow", "newLittleWindow"] {
            check(registry.action(id)?.inCommandBar == true, "\(id) searchable")
        }
        for id in ["piShortcutImport", "piNotes", "piNewNote", "piNewNoteSplit", "arcSidebarRestore", "piUndoSidebarRestore", "piAI"] {
            check(registry.action(id)?.inCommandBar == true, "\(id) discoverable")
        }
        rejects("malformed file") { _ = try plan("{") }
        let resolved = try arcVersionOneChecks(registry: registry)
        let clear = try plan(#"{"newWindow":[]}"#, pi: true)
        check(clear.result().state.keys.shortcuts["newWindow"] == [], "explicit Pi clear")
        check(try plan(#"{"newWindow":[]}"#).available.isEmpty, "unconfirmed Arc removal stays pending")
        let sample = PiShortcutPlan(file: try PiShortcutFile(data: PiShortcutFile.sample), registry: registry, gestures: settingsSnapshot())
        check(sample.entries.count == 5 && sample.available.count == 4 && sample.selected.isEmpty, "sample yields four supported choices")
        let counts = sample.counts()
        check(counts.total(.shortcuts) + counts.total(.gestures) == 5 &&
              counts.count(.shortcuts, .exclude) + counts.count(.gestures, .exclude) == 4,
              "counts preserve unselected shortcut and gesture candidates")
        check(clear.counts().count(.shortcuts, .replace) == 1, "counts identify an explicit shortcut clear")
        check(!FileManager.default.fileExists(atPath: data.path), "preview does not write")
        let invalid = try plan(#"[{"action":{"identifier":"newTab"},"binding":{"keyEquivalent":"b","deviceIndependentModifierFlags":true}},{"action":{"identifier":"newWindow"},"binding":{"keyEquivalent":"n","deviceIndependentModifierFlags":1048576},"priority":"later"}]"#)
        check(invalid.available.isEmpty, "invalid flags and priority")
        let aliases = try plan(#"[{"action":{"identifier":"viewHistory"},"binding":{"keyEquivalent":"k","deviceIndependentModifierFlags":1048576}},{"action":{"identifier":"viewArchive"},"binding":{"keyEquivalent":"j","deviceIndependentModifierFlags":1048576}},{"action":{"identifier":"newNote"},"binding":{"keyEquivalent":"i","deviceIndependentModifierFlags":262144}}]"#)
        check(aliases.entries.map(\.target) == [HistoryPage.action, "showArchive", "piNewNote"], "Arc aliases")
        try classicActionChecks(registry: registry)
        let collision = try plan(#"{"newTab":[{"key":"n","modifiers":1048576}],"newBlankWindow":[{"key":"n","modifiers":1048576}]}"#)
        check(!collision.result().conflicts.isEmpty, "two personal assignments")
        let swap = try plan(#"{"newWindow":[{"key":"n","modifiers":1310720}],"newBlankWindow":[{"key":"n","modifiers":1048576}]}"#)
        check(swap.result().conflicts.isEmpty && swap.result().displaced.isEmpty, "true swap")
        let move = try plan(#"{"newBlankWindow":[{"key":"n","modifiers":1048576}]}"#)
        check(move.result().state.keys.shortcuts["newWindow"] == [] && move.result().displaced.count == 1, "personal beats inherited")

        let bindingFile = try JSONEncoder().encode(resolved.keys)
        let backup = try plan(String(decoding: bindingFile, as: UTF8.self), pi: true)
        check(backup.result().state == resolved && backup.result().conflicts.isEmpty,
              "Pi backup restores resolved key, priority and explicit removal")
        let exported = try JSONSerialization.data(withJSONObject: [
            "format": "pi.shortcuts.v1",
            "shortcuts": try JSONSerialization.jsonObject(with: bindingFile),
            "gestures": resolved.gestures
        ])
        let reimport = try plan(String(decoding: exported, as: UTF8.self))
        check(reimport.result().state == resolved && reimport.result().conflicts.isEmpty,
              "resolved selection round-trips through Pi's export envelope")
        let transaction = PiShortcutChange(before: reimport.before, after: reimport.result().state)
        try transaction.commit(registry: registry, gestures: settingsSnapshot, write: write)
        let reopened = KeyBindingRegistry()
        check(reopened.action("newWindow")?.primary == altN && reopened.priority(of: "newWindow") == .useBoth
              && reopened.action("newBlankWindow")?.shortcuts == [], "resolution survives registry reload")
        let second = try plan(String(decoding: exported, as: UTF8.self))
        check(second.result().count == 0 && second.result().conflicts.isEmpty, "repeated review is idempotent")
        let prior = try transaction.inverse(current: second.before, defaults: registry.importDefaults)
        try PiShortcutChange(before: second.before, after: prior).commit(
            registry: registry, undo: true, gestures: settingsSnapshot, write: write)
        check(KeyBindingRegistry().importSnapshot == reimport.before.keys && settingsSnapshot() == reimport.before.gestures,
              "undo removes only the resolution and restores the original defaults")
        print("PASS Synthetic resolution, Pi backup, export, reimport, reload and undo")

        // Both actions have ⇧⌘N in Arc's static menu. These v1 overrides are synthetic.
        // Confirm that a selected personal choice can take ownership from the inherited
        // Incognito binding and that undo restores only the inherited owner.
        let ambiguous = #"""
        {"version":1,"userOverrides":[
          {"action":{"identifier":"newFolder"},"source":"userDefined","priority":"overrideWebView",
           "state":{"valid":{"_0":{"keyEquivalent":"N","deviceIndependentModifierFlags":1179648}}}},
          {"action":{"identifier":"newIncognitoWindow"},"source":"userDefined","priority":"overrideWebView",
           "state":{"valid":{"_0":{"keyEquivalent":"n","deviceIndependentModifierFlags":1179648}}}}
        ]}
        """#
        var choices = try plan(ambiguous)
        let shiftN = mainKey("n", [.command, .shift])
        check(choices.available.count == 2 && !choices.result().conflicts.isEmpty,
              "an imported pair of personal Shift-Command-N claims requires a choice")
        choices.selected = []
        check(choices.result().state == choices.before && registry.action(for: shiftN)?.id == "newIncognitoWindow",
              "cancelled selection leaves the inherited winner in place")
        choices.selected = Set(choices.entries.filter { $0.target == "newFolder" }.map(\.id))
        let chosen = choices.result()
        check(chosen.conflicts.isEmpty && chosen.displaced.count == 1 && chosen.state.keys.shortcuts["newIncognitoWindow"] == [],
              "one selected Folder claim displaces the inherited Incognito key")
        let folderChange = PiShortcutChange(before: choices.before, after: chosen.state)
        try folderChange.commit(registry: registry, gestures: settingsSnapshot, write: write)
        let folderOwner = KeyBindingRegistry()
        check(folderOwner.action(for: shiftN)?.id == "newFolder" && folderOwner.action("newIncognitoWindow")?.shortcuts == [],
              "the selected Folder owner survives reload")
        var newClaim = try plan(ambiguous)
        newClaim.selected = Set(newClaim.entries.filter { $0.target == "newIncognitoWindow" }.map(\.id))
        check(!newClaim.result().conflicts.isEmpty, "a later import cannot silently take the personal Folder key")
        let active = PiShortcutState(keys: folderOwner.importSnapshot, gestures: settingsSnapshot())
        let restoredOwner = try folderChange.inverse(current: active, defaults: folderOwner.importDefaults)
        try PiShortcutChange(before: active, after: restoredOwner).commit(
            registry: registry, undo: true, gestures: settingsSnapshot, write: write)
        check(KeyBindingRegistry().action(for: shiftN)?.id == "newIncognitoWindow" && registry.importSnapshot == choices.before.keys,
              "undo removes the Folder claim and restores Incognito on restart")
        print("PASS Synthetic Shift-Command-N conflict, cancellation, personal owner and undo")

        registry.setShortcuts([cmdN], for: "newWindow")
        check(try !plan(#"{"newBlankWindow":[{"key":"n","modifiers":1048576}]}"#).result().conflicts.isEmpty, "protect existing assignment")
        registry.resetOverrides()
        registry.setShortcuts([], for: "piNewNote")
        registry.setShortcuts([altN], for: "piNewNoteSplit")
        check(registry.setNoteKeys(false), "opt out")
        check(registry.action("piNewNote")?.primary == nil && registry.action("piNewNoteSplit")?.primary == altN, "custom shortcut survives opt out")
        check(registry.setNoteKeys(true) && registry.action("piNewNote")?.primary == nil, "explicit removal survives opt in")
        registry.resetOverrides()
        registry.setShortcuts([note], for: "newTab")
        check(registry.action("piNewNote")?.shortcuts == [], "historic shortcut yields")
        registry.resetShortcuts(for: "newTab")
        check(registry.action("piNewNote")?.primary == note, "historic shortcut returns")

        let record = try plan(#"{"format":"pi.shortcuts.v1","shortcuts":{"newWindow":[{"key":"n","modifiers":1703936,"priority":"low"}],"newBlankWindow":[]},"gestures":{"shiftClickModalEntryPointEnabled":false,"disableShiftClickToOpenLinksInModal":true}}"#)
        let approved = record.result()
        check(approved.count == 3 && approved.conflicts.isEmpty, "selected gesture and keys")
        let change = PiShortcutChange(before: record.before, after: approved.state)
        try change.commit(registry: registry, gestures: settingsSnapshot, write: write)
        check(registry.action("newWindow")?.primary == altN, "remap")
        check(registry.priority(of: "newWindow") == .preferWebsites, "website priority")
        check(!settings.peekOnShiftClick, "false gesture")
        check(registry.action(for: mainKey("n", .command)) == nil, "old key gone")
        check(registry.action(for: mainKey("n", [.command,.option,.shift]))?.id == "newWindow", "real key event")
        check(altN.match(.init(characters: "т", keyCode: 45, modifiers: altN.modifiers), typable: { _ in false }) != nil, "non-Latin fallback")
        let fresh = KeyBindingRegistry()
        check(fresh.action("newBlankWindow")?.shortcuts == [] && fresh.action("newWindow")?.primary == altN, "restart persists clear and replacement")
        fresh.setShortcuts([Shortcut("r", [.control, .option])], for: "newFolder")
        let last = try PiShortcutChange.last()
        let current = PiShortcutState(keys: fresh.importSnapshot, gestures: settingsSnapshot())
        let restored = try last.inverse(current: current, defaults: fresh.importDefaults)
        try PiShortcutChange(before: current, after: restored).commit(registry: fresh, undo: true, gestures: settingsSnapshot, write: write)
        check(fresh.action("newWindow")?.primary == cmdN && settings.peekOnShiftClick, "undo restores prior choice")
        check(fresh.isOverridden("newFolder") && !fresh.isOverridden("newBlankWindow"), "undo preserves unrelated edits")
        check(!FileManager.default.fileExists(atPath: PiShortcutChange.journal.path), "journal removed on undo")
        rejects("stale preview") { try change.commit(registry: fresh, gestures: settingsSnapshot, write: write) }
        fresh.setShortcuts([Shortcut("b", .command)], for: "newWindow")
        rejects("later edits block undo") {
            _ = try last.inverse(current: .init(keys: fresh.importSnapshot, gestures: settingsSnapshot()), defaults: fresh.importDefaults)
        }
        fresh.resetOverrides()
        rejects("write failure rolls keys back") {
            try change.commit(registry: fresh, gestures: settingsSnapshot) { $0 == record.before.gestures }
        }
        check(fresh.action("newWindow")?.primary == cmdN, "rolled back failed gesture save")
        try reviewedUndoChecks(registry: fresh)
        try Data(#"{"newWindow":[{"key":"n","modifiers":1048576,"future":1}]}"#.utf8).write(to: data)
        let newer = KeyBindingRegistry()
        check(!newer.replaceImportedShortcuts(.init(), expecting: newer.importSnapshot), "unknown destination fields protected")
        let prefs = try plan(#"{"format":"pi.shortcuts.v1","gestures":{"globalLittleBrowserHotkeyEnabled":false,"instantLinksEnabled":true,"modalEnabled":true}}"#)
        check(prefs.available.count == 2, "external service preferences ignored")
        check(GlobalShortcut.registrable([altN], enabled: false) == nil, "global shortcut stays off")
        var peekSettings = AppSettings()
        PiShortcutState.setGestures(["shiftClickModalEntryPointEnabled":false], on: &peekSettings)
        check(!PeekTrigger.opens("https://a.example", from: "https://b.example", shiftClick: true, newTab: false,
                                 fromPinned: true, settings: peekSettings), "explicit false suppresses Shift-click Peek")
        check(KeyBindingRegistry().action("networkPanel")?.primary == Shortcut("n", [.command, .option, .shift]), "Pi Network Panel shortcut")
        gestureChecks()
        classicChecks(registry: fresh)
        print("Pi shortcut migration \(count) checks passed")
    }

    @MainActor static func reviewedUndoChecks(registry: KeyBindingRegistry) throws {
        let a = Shortcut("a", [.control, .option])
        let b = Shortcut("b", [.control, .option])
        let c = Shortcut("c", [.control, .option])
        let d = Shortcut("d", [.control, .option])
        let overrides = KeyBindingOverrides(shortcuts: ["newWindow": [a], "newFolder": [b], "newBlankWindow": [c]])
        let old = PiShortcutState(keys: overrides, gestures: ["modalEnabled": true])
        var swapped = old
        swapped.keys.shortcuts = ["newWindow": [b], "newFolder": [c], "newBlankWindow": [a]]
        swapped.gestures["modalEnabled"] = false
        let cycle = PiShortcutChange(before: old, after: swapped)
        let clear = try cycle.reviewUndo(current: swapped, defaults: [])
        check(clear.inverse.after == old && clear.restoring.count == 4 && clear.keeping.isEmpty, "whole swap restores together")
        var edited = swapped
        edited.keys.shortcuts["newWindow"] = [b, d]
        let partial = try cycle.reviewUndo(current: edited, defaults: [])
        check(partial.keeping == ["newWindow", "newFolder", "newBlankWindow"] &&
              partial.restoring == ["modalEnabled"], "new claim protects a chain of displaced keys")
        check(partial.inverse.after.keys == edited.keys, "keep all affected owners")
        edited.keys.shortcuts["newWindow"] = [d]
        let independent = try cycle.reviewUndo(current: edited, defaults: [])
        check(independent.keeping == ["newWindow"] && independent.restoring.count == 3,
              "unchanged imports can be restored independently")
        var used = swapped
        used.keys.shortcuts["later"] = [a]
        let later = try cycle.reviewUndo(current: used, defaults: [])
        check(later.keeping.count == 3, "new outside owner is not displaced")
        let done = try cycle.reviewUndo(current: old, defaults: [])
        check(done.restoring.isEmpty && done.keeping.isEmpty, "interrupted undo retries are idempotent")

        var gestures = ["modalEnabled": true]
        let start = PiShortcutState(keys: registry.importSnapshot, gestures: gestures)
        var end = start
        end.keys.shortcuts["newWindow"] = [a]
        end.keys.shortcuts["newFolder"] = [b]
        end.gestures["modalEnabled"] = false
        let change = PiShortcutChange(before: start, after: end)
        let read = { gestures }
        let write: ([String: Bool]) -> Bool = { gestures = $0; return true }
        try change.commit(registry: registry, gestures: read, write: write)
        registry.setShortcuts([d], for: "newWindow")
        let current = PiShortcutState(keys: registry.importSnapshot, gestures: gestures)
        let review = try PiShortcutChange.last().reviewUndo(current: current, defaults: registry.importDefaults)
        check(review.keeping == ["newWindow"] && review.restoring == ["newFolder", "modalEnabled"],
              "review partitions personal edits and imported fields")
        gestures["modalEnabled"] = true
        rejects("reject a stale undo preview") { try review.apply(registry: registry, gestures: read, write: write) }
        gestures["modalEnabled"] = false
        try JSONEncoder().encode(cycle).write(to: PiShortcutChange.journal, options: .atomic)
        rejects("do not consume another transaction") { try review.apply(registry: registry, gestures: read, write: write) }
        try JSONEncoder().encode(change).write(to: PiShortcutChange.journal, options: .atomic)
        rejects("failed write rolls back a partial undo") {
            try review.apply(registry: registry, gestures: read, write: { $0 == gestures })
        }
        let pending = try PiShortcutChange.last()
        check(registry.importSnapshot == current.keys && pending == change, "failure preserves retry data")
        try review.apply(registry: registry, gestures: read, write: write)
        let reopened = KeyBindingRegistry()
        check(reopened.action("newWindow")?.primary == d && !reopened.isOverridden("newFolder") &&
              gestures == start.gestures, "partial undo preserves a later edit on restart")
        check(!FileManager.default.fileExists(atPath: PiShortcutChange.journal.path), "partial undo consumes its journal")
        registry.resetOverrides()
    }

    @MainActor static func arcVersionOneChecks(registry: KeyBindingRegistry) throws -> PiShortcutState {
        // A static sample from Arc 1.177.0 MainMenu.nib, with the original AppKit
        // key equivalents and modifier masks. Runtime menu visibility is separate.
        let menuSample: [(String, String, UInt)] = [
            ("peekEmail", "E", 1048576),
            ("previousTab", "\u{f702}", 1310720),
            ("nextTab", "\u{f703}", 1310720),
            ("zoomOut", "-", 1179648),
            ("exit", "\u{1b}", 0),
            ("addSplitView", "=", 393216),
            ("capturePage", "2", 1179648),
            ("clearToday", "K", 1048576),
            ("closeSplitPane", "-", 393216),
            ("closeTab", "w", 1048576),
            ("closeWindow", "W", 1048576),
            ("copyURL", "C", 1048576),
            ("copyURLMarkdown", "C", 1572864),
            ("copyURLQuote", "C", 1310720),
            ("devTools", "\u{f70f}", 0),
            ("devTools", "i", 1572864),
            ("editURL", "l", 1048576),
            ("find", "f", 1048576),
            ("findNext", "g", 1048576),
            ("findPrevious", "G", 1048576),
            ("goBack", "[", 1048576),
            ("goBack", "\u{f702}", 1048576),
            ("goForward", "\u{f703}", 1048576),
            ("goForward", "]", 1048576),
            ("hardReload", "R", 1048576),
            ("inspectElement", "c", 1572864),
            ("joinNextMeeting", "j", 1310720),
            ("jsConsole", "j", 1572864),
            ("jumpToSelection", "j", 1048576),
            ("newBlankWindow", "n", 1310720),
            ("newChatGPTMessage", "g", 1572864),
            ("newEasel", "E", 262144),
            ("newIncognitoWindow", "N", 1048576),
            ("newLittleWindow", "n", 1572864),
            ("newTab", "t", 1048576),
            ("newWindow", "n", 1048576),
            ("nextSpace", "\u{f703}", 1572864),
            ("nextTab", "\u{f701}", 1572864),
            ("openLibrary", "L", 1048576),
            ("piNewNote", "N", 262144),
            ("piNewNoteSplit", "n", 786432),
            ("pinTab", "d", 1048576),
            ("previousSpace", "\u{f702}", 1572864),
            ("previousTab", "\u{f700}", 1572864),
            ("print", "p", 1048576),
            ("promoteLittleWindow", "o", 1048576),
            ("recentTab", "\u{9}", 262144),
            ("recentTabBackward", "\u{19}", 393216),
            ("reload", "r", 1048576),
            ("reopenClosedTab", "T", 1048576),
            ("resetZoom", "0", 1048576),
            ("revealTab", " ", 262144),
            ("savePageAs", "S", 1048576),
            ("settings", ",", 1048576),
            ("stop", ".", 1048576),
            ("toggleDeveloperMode", "d", 262144),
            ("toggleSidebar", "s", 1048576),
            ("toggleToolbar", "D", 1048576),
            ("viewArchive", "y", 1048576),
            ("viewDownloads", "J", 1048576),
            ("viewSource", "u", 1572864),
            ("zoomIn", "+", 1048576),
            ("zoomIn", "=", 1048576),
            ("zoomOut", "-", 1048576),
        ]
        for (id, equivalent, flags) in menuSample {
            check(registry.action(id)?.shortcuts.contains {
                $0.matchesMenuEquivalent(equivalent, modifiers: flags)
            } == true, "Arc menu sample " + id + " " + equivalent)
        }

        // A current Arc file had no overrides. One historical file contained the conflict
        // shape below. Its actions, labels, trigger phrases and keys are replaced with fixtures.
        // Valid remaps and unset records are still synthesized cases.
        let empty = try PiShortcutFile(data: Data(#"{"version":1,"userOverrides":[]}"#.utf8))
        check(empty.arcVersionOne && empty.entries.isEmpty, "empty userOverrides inherits every default")
        for bad in [#"{"version":true,"userOverrides":[]}"#, #"{"version":2,"userOverrides":[]}"#,
                    #"{"version":1,"userOverrides":{}}"#, #"{"version":1,"userOverrides":[],"extra":1}"#] {
            rejects("version and shape are strict") { _ = try PiShortcutFile(data: Data(bad.utf8)) }
        }

        func arc(_ rows: [String]) throws -> PiShortcutPlan {
            let json = #"{"version":1,"userOverrides":[\#(rows.joined(separator: ","))]}"#
            let file = try PiShortcutFile(data: Data(json.utf8))
            var model = PiShortcutPlan(file: file, registry: registry,
                                       gestures: PiShortcutState.gestureValues(AppSettings()))
            check(model.selected.isEmpty && model.result().count == 0, "Arc review has no automatic selection")
            model.selected = model.available
            return model
        }
        let conflict = #"""
        {"action":{"identifier":"newWindow","name":"Window"},
         "priority":"low","source":"userDefined",
         "default":{"priority":"overrideWebView","typeTravelTriggers":["window","open","new"],
                    "shortcut":{"keyEquivalent":"n","deviceIndependentModifierFlags":1048576}},
         "state":{"conflict":{"conflictingActions":[{"identifier":"newTab","name":"Tab"}],
                              "shortcut":{"deviceIndependentModifierFlags":1048576,"keyEquivalent":"t"}}}}
        """#
        let archived = try arc([conflict])
        check(archived.available.isEmpty && archived.result().count == 0, "a stored conflict must never replace a personal binding")
        check(archived.entries.count == 1, "preserve a conflict for manual review")
        guard case let .unavailable(reason) = archived.entries[0].choice else { fatalError("missing manual review") }
        check(reason.contains("Conflicting in Arc"), "show an actionable source conflict")
        print("PASS Arc v1 historical conflict shape • previewed, no automatic changes")

        let remap = #"""
        {"action":{"identifier":"newWindow","name":"New Window"},
         "default":{"shortcut":{"keyEquivalent":"n","deviceIndependentModifierFlags":1048576},"priority":"overrideWebView","typeTravelTriggers":["window"]},
         "source":"userDefined","priority":"promptAfterConsumedByWebView",
         "state":{"valid":{"_0":{"keyEquivalent":"N","deviceIndependentModifierFlags":1703936}}}}
        """#
        let clear = #"{"action":{"identifier":"newBlankWindow"},"source":"userDefined","priority":"low","state":{"unset":{}}}"#
        let preview = try arc([remap, clear])
        let result = preview.result()
        check(result.count == 2 && result.conflicts.isEmpty, "two personal Arc assignments")
        check(result.state.keys.shortcuts["newWindow"] == [Shortcut("n", [.command, .option, .shift])], "valid user binding wins over default")
        check(result.state.keys.priorities["newWindow"] == .useBoth, "double press priority retained")
        check(result.state.keys.shortcuts["newBlankWindow"] == [], "explicit Arc unset only")
        // A stored conflict is advisory. Even a stale selection must not
        // change the active registry. A later resolved export can be applied.
        var forced = archived
        forced.selected = [archived.entries[0].id]
        check(!forced.result().conflicts.isEmpty && forced.result().state == forced.before,
              "forcing a source conflict into the selection is inert")
        let withConflict = try arc([conflict, remap, clear])
        check(withConflict.available == [1, 2] && withConflict.result().state == result.state,
              "the unresolved source row cannot displace a selected resolution")
        let unknown = try arc([
            remap.replacingOccurrences(of: "userDefined", with: "default"),
            remap.replacingOccurrences(of: "1703936", with: "2147483648"),
            remap.replacingOccurrences(of: "_0", with: "_1"),
            remap.replacingOccurrences(of: "promptAfterConsumedByWebView", with: "unknown"),
            remap.replacingOccurrences(of: "newWindow", with: "extensionWithoutTarget"),
            clear.replacingOccurrences(of: "unset", with: "conflict"),
            clear.replacingOccurrences(of: "unset", with: "removed"),
            clear.replacingOccurrences(of: "{}", with: "null"),
            clear.replacingOccurrences(of: "{}", with: #"{"future":true}"#),
            clear.replacingOccurrences(of: "newBlankWindow", with: "pinWithoutTarget")
        ])
        check(unknown.entries.count == 10 && unknown.available.isEmpty, "conflicts, unmapped, malformed and unconfirmed removals remain unresolved")
        check(unknown.result().count == 0 && registry.importSnapshot.shortcuts.isEmpty, "review never mutates the registry")
        let duplicate = try arc([remap, remap])
        check(!duplicate.result().conflicts.isEmpty, "repeated assignment requires a choice")

        var requested = Set<String>()
        let injected: [String: Any] = ["modalEnabled": false, "shiftClickModalEntryPointEnabled": true,
                                      "disableShiftClickToOpenLinksInModal": true,
                                      "globalLittleBrowserHotkeyEnabled": 1,
                                      "optionCommandClickLittleArcEntryPointEnabled": false]
        let payload = try PiShortcutFile.arcGestures { name in requested.insert(name); return injected[name] }
        check(requested == Set(PiShortcutFile.gestures.keys).union(["disableShiftClickToOpenLinksInModal"]), "only known gesture keys queried")
        let gestures = try PiShortcutFile(data: payload)
        check(gestures.entries.count == 5, "invalid and inverse values are visible")
        let incoming = gestures.entries.compactMap { row -> String? in
            if case .gesture(let on) = row.choice { return row.target + " " + String(on) }
            return nil
        }
        check(Set(incoming) == ["modalEnabled false", "shiftClickModalEntryPointEnabled true",
                                "optionCommandClickLittleArcEntryPointEnabled false"], "explicit booleans only")
        rejects("absent preferences keep Pi unchanged") { _ = try PiShortcutFile.arcGestures { _ in nil } }
        let inverse = try PiShortcutFile(data: PiShortcutFile.arcGestures { $0 == "disableShiftClickToOpenLinksInModal" ? true : nil })
        check(inverse.entries.count == 1, "inverse-only gesture is visible")
        let inversePlan = PiShortcutPlan(file: inverse, registry: registry, gestures: PiShortcutState.gestureValues(AppSettings()))
        check(inversePlan.available.isEmpty, "inverse-only gesture needs manual review")

        let find = registry.action("findNext")!
        var group = registry.action("newGroupWithTab")!
        group.shortcuts = find.shortcuts
        let pair = PiClassicControls.conflicts([find, group])
        check(pair.conflict(of: find.id, shortcuts: find.shortcuts) == nil, "contextual Find and Group share keys")
        let pin = KeyAction(id: PinnedTabShortcut.actionID(for: UUID()), name: "Synthetic pin", section: .none, shortcuts: find.shortcuts)
        let triple = PiClassicControls.conflicts([find, group, pin])
        check(triple.conflict(of: pin.id, shortcuts: pin.shortcuts) != nil, "pin conflicts are visible")
        check(triple.conflict(of: find.id, shortcuts: find.shortcuts) != nil, "third assignment removes contextual exemption")
        for (alias, target) in PiShortcutFile.aliases {
            guard let action = registry.action(target) else { check(false, "unknown alias target " + target); continue }
            check(PiClassicControls.matches(alias, action: action), "find by Arc action " + alias)
        }
        return result.state
    }

    @MainActor static func classicChecks(registry: KeyBindingRegistry) {
        let suite = NSHomeDirectory() + "/pi.tests.controls." + UUID().uuidString
        let isolated = UserDefaults(suiteName: suite)!
        defer { isolated.removePersistentDomain(forName: suite) }
        let controls = PiClassicControls(defaults: isolated)
        let a = UUID(), b = UUID(), c = UUID()
        check(!controls.recent && !controls.edgeSplit, "classic controls are opt-in")
        check(controls.previous([a], current: b, inFocusedSpace: true) == nil, "no indicator when disabled")
        controls.recent = true
        check(controls.previous([a], current: b, inFocusedSpace: true) == a, "first switch remembers the previous tab")
        let previous = controls.previous([b, a], current: c, inFocusedSpace: true)
        check(previous == b && controls.mark(a, previous: previous) == .off, "second switch marks only the immediately previous tab")
        check(controls.previous([a], current: a, inFocusedSpace: true) == nil, "current tab is never its own predecessor")
        check(controls.previous([a], current: b, inFocusedSpace: false) == nil, "hidden Spaces have no marker")
        check(controls.previous([a], current: nil, inFocusedSpace: true) == nil, "empty window has no marker")
        let ring = PiClassicIconRing()
        ring.display(.regular, dark: false, bounds: CGRect(x: 10, y: 10, width: 16, height: 16))
        check(ring.frame == CGRect(x: 7, y: 7, width: 22, height: 22), "regular icon highlight surrounds its favicon")
        let regularWidth = ring.borderWidth
        ring.display(.strong, dark: true, bounds: CGRect(x: 20, y: 20, width: 24, height: 24))
        check(ring.borderWidth > regularWidth && ring.frame.width == 30, "high contrast favorite mark")
        let box = PiClassicSplitButton.placement(in: CGRect(x: 0, y: 0, width: 744, height: 554))
        check(box.midY == 277 && box.maxX == 741, "split button follows the right edge")
        controls.edgeSplit = true
        let relaunched = PiClassicControls(defaults: isolated)
        check(relaunched.edgeSplit && relaunched.recent, "saved controls restored independently")
        var opened = 0
        var room = true
        _ = NSApplication.shared
        let button = PiClassicSplitButton(controls: controls, allowed: { room }, open: { opened += 1 })
        button.place(in: box, fullscreen: false)
        check(!button.isHidden, "New Split visible when available")
        button.performClick(nil)
        check(opened == 1, "New Split invokes one split action")
        room = false
        button.performClick(nil)
        check(opened == 1, "full split limit rechecked on click")
        button.place(in: box, fullscreen: true)
        check(button.isHidden, "hide in content fullscreen")
        for (alias, id) in [("new split", "addSplitView"), ("last visited", "recentTab"),
                            ("little arc", "newLittleWindow"), ("archive tab", "closeTab"),
                            ("new window menu", "piNewWindowChooser"), ("command n", "newWindow")] {
            check(PiClassicControls.matches(alias, action: registry.action(id)!), "search \(alias)")
        }
    }

    static func gestureChecks() {
        var opened = 0
        let optionCommand: NSEvent.ModifierFlags = [.command, .option]
        for surface in ["Today", "Pin", "Favorite"] {
            check(PiSidebarClick.consume(modifiers: optionCommand, clickCount: 1) { opened += 1 }, "\(surface) opens")
            check(PiSidebarClick.consume(modifiers: optionCommand, clickCount: 2) { opened += 1 }, "\(surface) ignores double click")
        }
        for modifiers: NSEvent.ModifierFlags in [[], .command, .option, [.command, .option, .shift], [.command, .option, .control]] {
            check(!PiSidebarClick.consume(modifiers: modifiers, clickCount: 1) { opened += 1 }, "other modifiers fall through")
        }
        check(opened == 3, "one open per gesture")
        check(PiSidebarClick.destination(for: "https://a.example", incognito: false) == .littleWindow, "ordinary target")
        check(PiSidebarClick.destination(for: "https://a.example", incognito: true) == .privatePeek, "off-the-record target")
        for url in ["about:blank", "", "chrome://settings", "file:///tmp", "custom:test"] {
            check(PiSidebarClick.destination(for: url, incognito: true) == .unavailable, "unsupported private destination")
        }
        check(SidebarRowPress.tabClick(command: true, shift: false, option: false, clickCount: 1, isOpen: false, canSplit: true) == .pick(range: false), "⌘ picks")
        check(SidebarRowPress.tabClick(command: false, shift: false, option: true, clickCount: 1, isOpen: false, canSplit: true) == .openInSplit, "⌥ splits")
        check(FavoriteClick.action(clickCount: 1, navigatedAway: false, modifiers: NSEvent.ModifierFlags.command.rawValue) == .separateFromFavorite, "⌘ Favorite")
        var axis = ScrollGestureAxis()
        check(axis.route(phase: .began, momentum: .none, dx: 21, dy: 1) == .up, "horizontal swipe hands off")
        check(axis.route(phase: .changed, momentum: .none, dx: 1, dy: 24) == .up, "gesture axis stays locked")
        check(axis.route(phase: .began, momentum: .none, dx: 0, dy: 4) == .own, "vertical swipe scrolls tabs")
        check(WheelSpaceSwitch.sidebarLines(precise: false, phased: false, scrollingDX: 0, scrollingDY: 2, lineDX: 0, shift: true, swipeOff: false) == 2, "shift wheel pages")
        check(WheelSpaceSwitch.sidebarLines(precise: false, phased: false, scrollingDX: 2, scrollingDY: 0, lineDX: 2, shift: false, swipeOff: true) == nil, "wheel respects disabled swipes")
        for button in [3, 4] {
            let offset = button == 3 ? -1 : 1
            check(MouseButtonSpaceSwitch.offset(buttonNumber: button) == offset, "back and forward")
            check(MouseButtonSpaceSwitch.action(offset: offset, pointerOverSidebar: true, editingText: false, isRepeat: false) == .switchSpace(offset), "sidebar navigation")
            check(MouseButtonSpaceSwitch.action(offset: offset, pointerOverSidebar: false, editingText: false, isRepeat: false) == .history(offset), "page history")
        }
        var swipe = PeekSwipe()
        swipe.begin()
        check(swipe.move(dx: 30, dy: 0, inverted: true, at: 0), "Peek claims a horizontal drag")
        check(swipe.end(at: 0.2) == .settle, "short drag settles")
        swipe.begin()
        _ = swipe.move(dx: 180, dy: 0, inverted: true, at: 0)
        check(swipe.end(at: 0.2, cancelled: true) == .settle, "cancelled drag settles")
        swipe.begin()
        _ = swipe.move(dx: 180, dy: 0, inverted: true, at: 0)
        check(swipe.end(at: 0.2) == .close, "sustained drag closes")
        swipe.begin()
        _ = swipe.move(dx: 180, dy: 0, inverted: true, at: 0)
        _ = swipe.move(dx: -50, dy: 0, inverted: true, at: 0.04)
        check(swipe.end(at: 0.05) == .settle, "reversing cancels dismissal")
        check(SidebarWidth.clamped(1) == 164 && SidebarWidth.clamped(600) == 500 && SidebarResize.snapWidth == 228, "width and reset")
        check(SidebarWidth.edge(281.6, swiping: false) == 282 && SidebarWidth.edge(281.6, swiping: true) == 281.6, "resting edge")
        check(SidebarHoverTiming.control == 0.15 && SidebarHoverTiming.tabRowButton == 0.1, "control fades")
        check(SidebarButtonPress.duration == 0.15, "button response")
    }
}
