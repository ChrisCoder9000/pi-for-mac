import AppKit

struct PiShortcutState: Codable, Equatable {
    var keys: KeyBindingOverrides
    var gestures: [String: Bool]

    static func gestureValues(_ settings: AppSettings) -> [String: Bool] {
        ["modalEnabled": settings.peekLinksToOtherSites,
         "shiftClickModalEntryPointEnabled": settings.peekOnShiftClick,
         "globalLittleBrowserHotkeyEnabled": settings.littleWindowShortcutEverywhere,
         "optionCommandClickLittleArcEntryPointEnabled": settings.littleWindowOnOptionCommandClick]
    }

    static func setGestures(_ values: [String: Bool], on settings: inout AppSettings) {
        let changes = ArcHabitsImport.all.compactMap { habit -> ArcHabitsImport.Value? in
            guard let first = habit.arcKeys.first, PiShortcutFile.gestures[first.name] != nil,
                  let value = values[first.name] else { return nil }
            return .init(name: habit.name, isOn: value)
        }
        ArcHabitsImport.applyLocal(changes, to: &settings)
    }
}

/// A preview contains only local state and inert key records. Rebuild whenever the selection changes.
@MainActor
struct PiShortcutPlan {
    let before: PiShortcutState
    let entries: [PiShortcutFile.Entry]
    let actions: [KeyAction]
    private let defaults: [String: [KeyChord]]
    private let names: [String: String]
    private let reserved: [KeyChord: String]
    private let pins: [String: String]
    var selected: Set<Int> = []

    init(file: PiShortcutFile, registry: KeyBindingRegistry, gestures: [String: Bool], menu: NSMenu? = nil,
         pinTitle: (UUID) -> String? = { _ in nil }) {
        before = PiShortcutState(keys: registry.importSnapshot, gestures: gestures)
        entries = file.entries
        actions = registry.actions + registry.tabActions
        defaults = Dictionary(uniqueKeysWithValues: registry.importDefaults.map { ($0.id, $0.shortcuts) })
        names = Dictionary(uniqueKeysWithValues: actions.map { ($0.id, L10n.lookup($0.name)) })
        // Pi's own export carries the precise tab UUID. Never resolve a
        // missing tab by its old title, position, address or a partial ID.
        var resolved: [String: String] = [:]
        if file.supportsPinIDs {
            for entry in entries {
                guard let tab = PinnedTabShortcut.tabID(for: entry.target), let name = pinTitle(tab) else { continue }
                resolved[entry.target] = "Pinned tab · " + String(name.prefix(72)) + " · " + String(tab.uuidString.prefix(8))
            }
        }
        pins = resolved
        let shortcuts = Set(entries.flatMap { entry -> [KeyChord] in
            if case .keys(let keys, _) = entry.choice { return keys }
            return []
        })
        var taken: [KeyChord: String] = [:]
        let known = Set(names.keys)
        func scan(_ menu: NSMenu?) {
            for item in menu?.items ?? [] {
                if let child = item.submenu { scan(child) }
                guard item.identifier?.rawValue != "PiClassicEditing", !item.keyEquivalent.isEmpty, !known.contains(item.representedObject as? String ?? "") else { continue }
                for chord in shortcuts where chord.matchesMenuEquivalent(item.keyEquivalent, modifiers: item.keyEquivalentModifierMask.rawValue) {
                    taken[chord] = item.title
                }
            }
        }
        scan(menu)
        reserved = taken
    }

    func title(_ id: String) -> String {
        PiShortcutFile.gestures[id] ?? pins[id] ?? names[id] ?? String(id.prefix(90))
    }

    func reason(_ entry: PiShortcutFile.Entry) -> String? {
        switch entry.choice {
        case .unavailable(let message): return message
        case .gesture: return before.gestures[entry.target] == nil ? "This preference is unavailable." : nil
        case .keys(let keys, _):
            if PinnedTabShortcut.tabID(for: entry.target) != nil {
                guard pins[entry.target] != nil else { return "The original Pi pin is unavailable. Restore the pin first." }
                guard keys.allSatisfy(PinnedTabShortcut.accepts) else { return "Tab shortcuts require Command or Control." }
            } else if defaults[entry.target] == nil {
                return "Unknown command or unmapped target."
            }
            for chord in keys {
                if let name = reserved[chord] { return "\(chord.display) is reserved for \(name)." }
            }
            return nil
        }
    }

    var available: Set<Int> { Set(entries.filter { reason($0) == nil }.map(\.id)) }

    struct Result {
        var state: PiShortcutState
        var conflicts: [String] = []
        var displaced: [String] = []
        var count = 0
    }

    func result() -> Result {
        var result = Result(state: before)
        var picked = Set<String>()
        var claims: [KeyChord: Set<String>] = [:]
        for entry in entries where selected.contains(entry.id) {
            guard reason(entry) == nil else { result.conflicts.append("Remove unsupported entries."); continue }
            let id = entry.target
            guard picked.insert(id).inserted else {
                result.conflicts.append("Choose one entry for \(title(id)).")
                continue
            }
            switch entry.choice {
            case .keys(let keys, let priority):
                result.state.keys.shortcuts[id] = pins[id] != nil && keys.isEmpty ? nil : keys
                result.state.keys.priorities[id] = keys.isEmpty ? nil : priority ?? before.keys.priorities[id]
                for key in keys { claims[key, default: []].insert(id) }
            case .gesture(let on): result.state.gestures[id] = on
            case .unavailable: break
            }
        }
        // Calculate conflicts only after all assignments are known, so a true swap works in either order.
        for key in claims.keys.sorted(by: { $0.display < $1.display }) {
            guard let claim = claims[key] else { continue }
            let claimed = claim.sorted().map(title).joined(separator: ", ")
            let contextKeys = SharedShortcut.findStepActions.union(["newGroupWithTab"])
            if claim.count > 1 && !(claim.count == 2 && claim.contains("newGroupWithTab") && claim.isSubset(of: contextKeys)) {
                result.conflicts.append("\(key.display) has multiple assignments. Choose one of \(claimed).")
            }
            for action in actions where !picked.contains(action.id) && action.shortcuts.contains(key) {
                let id = action.id
                if claim.count == 1, claim.union([id]).isSubset(of: contextKeys),
                   claim.contains("newGroupWithTab") || id == "newGroupWithTab" { continue }
                // Match the native recorder. A pin cannot silently take over
                // a built-in shortcut, even one whose command is temporarily off.
                if claim.contains(where: { pins[$0] != nil }) || before.keys.shortcuts[id] != nil || PinnedTabShortcut.tabID(for: id) != nil {
                    result.conflicts.append("\(key.display) is assigned to \(title(id)). Reassign it first or deselect \(claimed).")
                    continue
                }
                let remaining = (result.state.keys.shortcuts[id] ?? action.shortcuts).filter { $0 != key }
                // Historical shortcuts yield dynamically in the registry.
                if !KeyBindingRegistry.historical.contains(id) {
                    result.state.keys.shortcuts[id] = remaining
                    if remaining.isEmpty { result.state.keys.priorities[id] = nil }
                }
                result.displaced.append("\(key.display) moves from \(title(id)) to \(claimed).")
            }
        }
        result.count = picked.filter { id in
            before.keys.shortcuts[id] != result.state.keys.shortcuts[id] ||
            before.keys.priorities[id] != result.state.keys.priorities[id] ||
            before.gestures[id] != result.state.gestures[id]
        }.count
        return result
    }
}

/// Keep the last import on disk across restarts. Apply the inverse only to the fields that
/// changed in that import. A later edit to an affected field is never overwritten.
struct PiShortcutChange: Codable, Equatable {
    let before: PiShortcutState
    let after: PiShortcutState

    struct UndoReview: Equatable {
        let imported: PiShortcutChange
        let inverse: PiShortcutChange
        let restoring: Set<String>
        let keeping: Set<String>

        @MainActor
        func apply(registry: KeyBindingRegistry, gestures: () -> [String: Bool],
                   write: ([String: Bool]) -> Bool) throws {
            let current = PiShortcutState(keys: registry.importSnapshot, gestures: gestures())
            let latest = try PiShortcutChange.last()
            guard try latest.reviewUndo(current: current, defaults: registry.importDefaults) == self else {
                throw PiShortcutFile.Problem("Shortcuts or the undo record changed. Review the import again.")
            }
            try inverse.commit(registry: registry, undo: true, gestures: gestures, write: write)
        }
    }

    /// Keep a shortcut and its priority together. A retained assignment can block
    /// another restoration, including a chain of swaps or a newly exposed default.
    @MainActor
    func reviewUndo(current: PiShortcutState, defaults: [KeyAction]) throws -> UndoReview {
        func matches(_ lhs: PiShortcutState, _ rhs: PiShortcutState, _ id: String) -> Bool {
            lhs.keys.shortcuts[id] == rhs.keys.shortcuts[id] &&
            lhs.keys.priorities[id] == rhs.keys.priorities[id]
        }
        let affected = Set(before.keys.shortcuts.keys).union(after.keys.shortcuts.keys)
            .union(before.keys.priorities.keys).union(after.keys.priorities.keys)
            .filter { !matches(before, after, $0) && !matches(current, before, $0) }
        var restoring = affected.filter { matches(current, after, $0) }
        let builtin = Dictionary(uniqueKeysWithValues: defaults.map { ($0.id, $0.shortcuts) })
        func keys(_ state: PiShortcutState, _ id: String) -> [KeyChord] {
            state.keys.shortcuts[id] ?? builtin[id] ?? []
        }

        // A pre-existing shared chord is valid. Only new claims can displace an old owner.
        var owners: [KeyChord: Set<String>] = [:]
        for id in restoring {
            for chord in keys(before, id) { owners[chord, default: []].insert(id) }
        }
        var retained = Array(Set(current.keys.shortcuts.keys).union(builtin.keys).subtracting(restoring))
        while let id = retained.popLast() {
            let original = Set(keys(before, id))
            for chord in keys(current, id) where !original.contains(chord) {
                for other in owners[chord] ?? [] where restoring.remove(other) != nil {
                    retained.append(other)
                }
            }
        }
        let keeping = affected.subtracting(restoring)
        var target = current
        for id in restoring {
            target.keys.shortcuts[id] = before.keys.shortcuts[id]
            target.keys.priorities[id] = before.keys.priorities[id]
        }
        for (key, value) in before.gestures where after.gestures[key] != value {
            guard let active = current.gestures[key] else {
                throw PiShortcutFile.Problem("Reopen Pi to undo these gestures.")
            }
            if active != value {
                target.gestures[key] = value
                restoring.insert(key)
            }
        }
        return UndoReview(imported: self, inverse: Self(before: current, after: target),
                          restoring: restoring, keeping: keeping)
    }

    /// Callers without a confirmation step still require an all-or-nothing undo.
    @MainActor
    func inverse(current: PiShortcutState, defaults: [KeyAction]) throws -> PiShortcutState {
        let review = try reviewUndo(current: current, defaults: defaults)
        guard review.keeping.isEmpty else {
            throw PiShortcutFile.Problem("A later assignment prevents a full undo. Review the changes in Import Shortcuts.")
        }
        return review.inverse.after
    }

    @MainActor static var journal: URL { AppPaths.file("pi-shortcut-undo.json") }

    @MainActor static func last() throws -> PiShortcutChange {
        try JSONDecoder().decode(Self.self, from: Data(contentsOf: journal))
    }

    @MainActor
    func commit(registry: KeyBindingRegistry, undo: Bool = false,
                gestures: () -> [String: Bool], write: ([String: Bool]) -> Bool) throws {
        guard before == PiShortcutState(keys: registry.importSnapshot, gestures: gestures()) else {
            throw PiShortcutFile.Problem("Settings changed since the preview. Reopen the file to review them.")
        }
        let previous = try? Data(contentsOf: Self.journal)
        if !undo { try JSONEncoder().encode(self).write(to: Self.journal, options: .atomic) }
        func restoreJournal() {
            if undo { return }
            if let previous { try? previous.write(to: Self.journal, options: .atomic) }
            else { try? FileManager.default.removeItem(at: Self.journal) }
        }
        let keysChanged = before.keys != after.keys
        if keysChanged && !registry.replaceImportedShortcuts(after.keys, expecting: before.keys) {
            restoreJournal()
            throw PiShortcutFile.Problem("Pi could not safely update shortcuts. Review the current file and try again.")
        }
        if before.gestures != after.gestures && !write(after.gestures) {
            let restoredKeys = !keysChanged || registry.replaceImportedShortcuts(before.keys, expecting: after.keys)
            let restoredPrefs = write(before.gestures)
            if restoredKeys && restoredPrefs { restoreJournal() }
            throw PiShortcutFile.Problem(restoredKeys && restoredPrefs
                ? "The preferences could not be saved. Prior settings were restored."
                : "Some settings could not be restored. Keep the undo record and retry after checking disk access.")
        }
        if undo { try FileManager.default.removeItem(at: Self.journal) }
    }
}
