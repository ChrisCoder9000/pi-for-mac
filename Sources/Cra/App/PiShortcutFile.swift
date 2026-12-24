import AppKit

/// The import preview understands Pi's own keybindings.json and explicitly named Arc fields.
/// Unsupported shapes stay visible. A missing command and an explicit Pi [] remain distinct.
struct PiShortcutFile {
    enum Choice: Equatable {
        case keys([KeyChord], ShortcutPriority?)
        case gesture(Bool)
        case unavailable(String)
    }

    struct Entry: Identifiable {
        let id: Int
        let source: String
        let target: String
        let choice: Choice
    }

    struct Problem: LocalizedError {
        var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    static let gestures = [
        "modalEnabled": "Peek on links from pinned tabs",
        "shiftClickModalEntryPointEnabled": "Shift-click to Peek",
        "optionCommandClickLittleArcEntryPointEnabled": "⌥⌘-click for a Little Window",
        "globalLittleBrowserHotkeyEnabled": "Little Window shortcut in other apps"
    ]
    static let aliases = [
        "viewHistory": HistoryPage.action, "viewArchive": "showArchive", "newNote": "piNewNote",
        "showLittleArc": "newLittleWindow", "archiveTab": "closeTab", "addressBar": "editURL",
        "focusNextSpace": "nextSpace", "focusPreviousSpace": "previousSpace", "viewPreferences": "settings",
        "viewLibrary": "openLibrary", "reloadPage": "reload", "forceReloadPage": "hardReload",
        "stopLoading": "stop", "copyCurrentURL": "copyURL", "developerTools": "devTools",
        "inspectElements": "inspectElement", "printPage": "print", "renameCurrentTab": "renameTab",
        "duplicateCurrentTab": "duplicateTab", "removeSplitView": "closeSplitPane",
        "newNoteInSplitView": "piNewNoteSplit", "clearUnpinnedTabs": "clearToday",
        "copyCurrentURLMarkdown": "copyURLMarkdown", "copyCurrentURLAsMarkdown": "copyURLMarkdown",
        "copyCurrentURLAsQuote": "copyURLQuote"
    ]
    static let sample = Data(#"""
    {
      "format": "pi.shortcuts.v1",
      "shortcuts": {
        "newWindow": [{"key":"n","modifiers":1703936,"priority":"overrideWebView"}],
        "newBlankWindow": [],
        "newLittleWindow": [{"key":"n","modifiers":1572864}],
        "unrecognizedCommand": [{"key":"x","modifiers":1048576}]
      },
      "gestures": {"shiftClickModalEntryPointEnabled": false}
    }
    """#.utf8)

    let entries: [Entry]
    let arcVersionOne: Bool
    /// Only a Pi backup can refer to an existing Pi pin by its stable ID.
    let supportsPinIDs: Bool

    /// Called only from the user's Arc gesture preview. Limit reads to these specific preferences.
    /// No default domain, login state or browsing file is enumerated.
    static func arcGestures(read: (String) -> Any? = {
        CFPreferencesCopyAppValue($0 as CFString, "company.thebrowser.Browser" as CFString)
    }) throws -> Data {
        var values: [String: Any] = [:]
        for name in Array(gestures.keys) + ["disableShiftClickToOpenLinksInModal"] {
            guard let stored = read(name) else { continue }
            if let value = stored as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() {
                values[name] = value
            } else {
                values[name] = NSNull()
            }
        }
        guard !values.isEmpty else { throw Problem("Arc has no saved link gesture choices. Pi is unchanged.") }
        return try JSONSerialization.data(withJSONObject: ["format": "pi.shortcuts.v1", "gestures": values],
                                          options: .sortedKeys)
    }
    private static let maxBytes = 2_000_000

    static func read(_ url: URL) throws -> Data {
        guard url.isFileURL, let size = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]).fileSize,
              size <= maxBytes, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Problem("Choose a local JSON file up to 2 MB.")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: maxBytes + 1) ?? Data()
    }

    init(data: Data, isPiBackup: Bool = false) throws {
        guard data.count <= Self.maxBytes, let root = try? JSONSerialization.jsonObject(with: data) else {
            throw Problem("Choose a valid shortcut JSON file up to 2 MB.")
        }
        var rows: [Entry] = []
        var versionOne = false
        var localPinIDs = false
        func add(_ name: String, _ choice: Choice, arc: Bool = false) {
            rows.append(Entry(id: rows.count, source: name, target: arc ? Self.aliases[name] ?? name : name, choice: choice))
        }
        func gestures(_ object: [String: Any]) {
            for name in object.keys.sorted() {
                if Self.gestures[name] != nil, let n = object[name] as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() {
                    add(name, .gesture(n.boolValue))
                } else {
                    add(name, .unavailable(name == "disableShiftClickToOpenLinksInModal"
                        ? "Older inverse setting requires manual review." : "Unsupported link preference."))
                }
            }
        }
        func readMap(_ object: [String: Any], pi: Bool) {
            for name in object.keys.sorted() {
                guard let list = object[name] as? [[String: Any]] else {
                    add(name, .unavailable("Expected a list of shortcuts.")); continue
                }
                if list.isEmpty && !pi {
                    add(name, .unavailable("Empty Arc record. Confirm removal manually in Settings.")); continue
                }
                let arc = list.first?["keyEquivalent"] != nil
                add(name, Self.chords(list, arc: arc, priority: nil), arc: arc)
            }
        }
        func readArc(_ array: [Any]) {
            for (i, value) in array.enumerated() {
                guard let row = value as? [String: Any], let action = row["action"] as? [String: Any],
                      let name = action["identifier"] as? String, !name.isEmpty else {
                    add("Record \(i + 1)", .unavailable("Missing Arc action identifier.")); continue
                }
                let allowed: Set<String> = ["action", "binding", "bindings", "priority", "typeTravelTriggers"]
                guard Set(row.keys).isSubset(of: allowed), Set(action.keys).isSubset(of: ["identifier", "name"]),
                      (row["binding"] == nil) != (row["bindings"] == nil) else {
                    add(name, .unavailable("Unrecognized Arc record.")); continue
                }
                let list = (row["binding"] as? [String: Any]).map { [$0] } ?? row["bindings"] as? [[String: Any]]
                guard let list, !list.isEmpty else {
                    add(name, .unavailable("No recognized key. Use Clear in Settings if intended.")); continue
                }
                add(name, Self.chords(list, arc: true, priority: row["priority"]), arc: true)
            }
        }
        // Arc 1.177 stores an array of KeyBinding records, with a synthesized Swift
        // enum for state. Never substitute the command's default shortcut for the
        // selected one. Only the explicit empty unset payload can remove a shortcut.
        func readStored(_ array: [Any]) {
            for (index, item) in array.enumerated() {
                guard let row = item as? [String: Any], let action = row["action"] as? [String: Any],
                      let name = action["identifier"] as? String, !name.isEmpty else {
                    add("Record \(index + 1)", .unavailable("Missing Arc action identifier.")); continue
                }
                func reject(_ reason: String) { add(name, .unavailable(reason), arc: true) }
                guard Set(row.keys).isSubset(of: ["action", "default", "state", "source", "priority"]),
                      Set(action.keys).isSubset(of: ["identifier", "name"]),
                      action["name"] == nil || action["name"] is String,
                      let state = row["state"] as? [String: Any], state.count == 1 else {
                    reject("Unrecognized Arc binding state."); continue
                }
                guard row["source"] as? String == "userDefined" else {
                    reject("No explicit personal assignment. Keep Pi’s current setting."); continue
                }
                if let original = row["default"] {
                    guard let info = original as? [String: Any],
                          Set(info.keys).isSubset(of: ["shortcut", "priority", "typeTravelTriggers"]) else {
                        reject("Unrecognized Arc default attributes."); continue
                    }
                }
                guard let raw = row["priority"] as? String, ShortcutPriority(rawValue: raw) != nil else {
                    reject("Unknown website priority."); continue
                }
                if let payload = state["valid"] as? [String: Any], payload.count == 1,
                   let chord = payload["_0"] as? [String: Any] {
                    add(name, Self.chords([chord], arc: true, priority: raw), arc: true)
                } else if let payload = state["unset"] as? [String: Any], payload.isEmpty {
                    add(name, .keys([], nil), arc: true)
                } else {
                    reject(state["conflict"] != nil ? "Conflicting in Arc. Reassign manually in Settings."
                        : "Unrecognized Arc shortcut or removal marker.")
                }
            }
        }
        if let object = root as? [String: Any] {
            if object["userOverrides"] != nil || object["version"] != nil {
                guard Set(object.keys) == ["version", "userOverrides"],
                      let version = object["version"] as? NSNumber, CFGetTypeID(version) != CFBooleanGetTypeID(),
                      version.stringValue == "1", let records = object["userOverrides"] as? [Any] else {
                    throw Problem("Unsupported Arc shortcut file version or structure. No changes were made.")
                }
                versionOne = true
                readStored(records)
            } else if let format = object["format"] {
                guard format as? String == "pi.shortcuts.v1", Set(object.keys).isSubset(of: ["format", "shortcuts", "gestures"]),
                      object["shortcuts"] == nil || object["shortcuts"] is [String: Any],
                      object["gestures"] == nil || object["gestures"] is [String: Any] else {
                    throw Problem("Unrecognized shortcut export. No changes were made.")
                }
                localPinIDs = true
                if let keys = object["shortcuts"] as? [String: Any] { readMap(keys, pi: true) }
                if let prefs = object["gestures"] as? [String: Any] { gestures(prefs) }
            } else if object.count == 1, let rows = (object["keyBindings"] ?? object["bindings"]) as? [Any] {
                readArc(rows)
            } else if object.keys.contains(where: { Self.gestures[$0] != nil }) {
                gestures(object)
            } else {
                localPinIDs = isPiBackup
                readMap(object, pi: isPiBackup)
            }
        } else if let rows = root as? [Any] {
            readArc(rows)
        } else { throw Problem("No recognizable shortcut records were found.") }

        guard !rows.isEmpty || versionOne, rows.count <= 2000 else { throw Problem("Choose a file containing 1–2,000 shortcut records.") }
        entries = rows
        arcVersionOne = versionOne
        supportsPinIDs = localPinIDs
    }

    private static func chords(_ list: [[String: Any]], arc: Bool, priority: Any?) -> Choice {
        let key = arc ? "keyEquivalent" : "key"
        let flags = arc ? "deviceIndependentModifierFlags" : "modifiers"
        let allowed: Set<String> = [key, flags, "priority"]
        let mask: NSEvent.ModifierFlags = [.shift, .control, .option, .command]
        var keys: [KeyChord] = []
        var preference: ShortcutPriority?
        guard list.count <= 32 else { return .unavailable("Too many keys for one action.") }
        for item in list {
            guard Set(item.keys).isSubset(of: allowed), let raw = item[key] as? String, raw.unicodeScalars.count == 1,
                  let number = item[flags] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let mods = UInt(number.stringValue), mods & ~mask.rawValue == 0 else {
                return .unavailable("Unknown key, modifier or field.")
            }
            let press = KeyChord.Press(characters: raw, keyCode: .max, modifiers: mods)
            guard KeyChord.isRecordable(key: press.key, modifiers: mods),
                  press.key.unicodeScalars.count == 1, let scalar = press.key.unicodeScalars.first,
                  !CharacterSet.controlCharacters.contains(scalar) ||
                    [KeyChord.tab, KeyChord.escape, KeyChord.delete, "\r"].contains(press.key) else {
                return .unavailable("This shortcut cannot be recorded safely.")
            }
            if let stored = item["priority"] ?? priority {
                guard let text = stored as? String, let p = ShortcutPriority(rawValue: text),
                      priority == nil || priority as? String == text, preference == nil || preference == p else {
                    return .unavailable("Unknown or conflicting website priority.")
                }
                preference = p
            }
            let chord = KeyChord(key: press.key, modifiers: mods)
            if !keys.contains(chord) { keys.append(chord) }
        }
        return .keys(keys, preference)
    }
}
