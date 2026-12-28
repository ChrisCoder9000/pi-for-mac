import Foundation
import CryptoKit
import Observation

/// An outbound, versioned folder feed. It never writes to the bidirectional Pi
/// folder. Each approval gets a new identity and never prunes a prior snapshot.
struct PiSyncScope: Codable, Equatable {
    var id = UUID()
    var deviceID: String
    var alias: String
    var destination: URL?
    var spaces: Set<UUID>
    var sidebar = true
    var today = false
    var archive = false
    var appearance = false
    var shortcuts = false
    var notes = false
    var easels = false
    var boosts = false
    // A selected Space may change profiles later. Never infer permission
    // for the new profile's shared Favorites or Notes from that move.
    var profileBindings: [String:String]? = nil

    var categories: [String] {
        [(sidebar,"Sidebar"), (today,"Today"), (archive,"Archive"), (appearance,"Appearance"),
         (shortcuts,"Shortcuts"), (notes,"Notes"), (easels,"Easels"), (boosts,"Visual Boosts")]
            .compactMap { $0.0 ? $0.1 : nil }
    }
    var valid: Bool {
        !deviceID.isEmpty && destination?.isFileURL == true && !categories.isEmpty &&
        (!spaces.isEmpty || !(sidebar || today || archive || appearance || notes)) &&
        !alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        alias.count <= 48 && alias.rangeOfCharacter(from: .controlCharacters) == nil
    }
}

struct PiScopePayload {
    struct Manifest: Codable {
        let version: Int
        let scopeID: UUID
        let alias: String
        let categories: [String]
        let spaces: [UUID]
        let profiles: [String:String]
        let sidebarItems: [UUID]
        let counts: [String:Int]
        let hashes: [String:String]
    }
    struct Closed: Codable {
        let id: UUID
        let spaceID: UUID
        let title: String
        let url: String
        let date: Date
        let reason: String
    }
    struct Input {
        let scope: PiSyncScope
        let document: SidebarDocument
        let archive: [ArchivedItem]
        let keys: KeyBindingOverrides
        let boards: [Easel]
        let boosts: [Boost]
        let origin: URL
        let boardFolder: URL
    }

    var files: [String:Data] = [:]
    var counts: [String:Int] = [:]
    var fingerprint = ""
    var records: Int { counts.values.reduce(0,+) }

    /// Build this representation only when the user requests a single archive.
    /// Automatic folder copies never gain an extra format or original image data.
    private static func bookmarks(_ spaces: PiSpaceFile) -> Data {
        func escaped(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        }
        var lines = ["<!DOCTYPE NETSCAPE-Bookmark-file-1>", "<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">",
                     "<TITLE>Pi Bookmarks</TITLE>", "<H1>Pi Bookmarks</H1>", "<DL><p>"]
        func group(_ title: String, _ nodes: [PiSpaceFile.Node]) {
            guard !nodes.isEmpty else { return }
            lines.append("<DT><H3>\(escaped(title))</H3>\n<DL><p>")
            for node in nodes {
                if let url = node.link {
                    guard PiSpaceFile.web(url) else { continue }
                    let name = node.title ?? node.page
                    lines.append("<DT><A HREF=\"\(escaped(url))\">\(escaped(name.isEmpty ? url : name))</A>")
                } else {
                    group(node.title ?? "Folder", node.children)
                }
            }
            lines.append("</DL><p>")
        }
        for entry in spaces.entries {
            lines.append("<DT><H3>\(escaped(entry.title))</H3>\n<DL><p>")
            group("Favorites", entry.favorites)
            group("Pinned", entry.pinned)
            group("Today", entry.today)
            lines.append("</DL><p>")
        }
        lines.append("</DL><p>")
        return Data(lines.joined(separator: "\n").utf8)
    }

    static func make(_ input: Input, offline: Bool = false) throws -> Self {
        var omitted = [String]()
        let scope = input.scope
        var doc = input.document
        doc.spaces.removeAll { !scope.spaces.contains($0.id) }
        doc.spaceOrder.removeAll { !scope.spaces.contains($0) }
        let spaceData = scope.sidebar || scope.today || scope.archive || scope.appearance || scope.notes
        if !spaceData { doc.spaces.removeAll(); doc.spaceOrder.removeAll() }
        let bindings = Dictionary(doc.spaces.map { ($0.id.uuidString, $0.profileID?.uuidString ?? "Default") },
                                  uniquingKeysWith: { first,_ in first })
        if let approved = scope.profileBindings {
            guard bindings.allSatisfy({ approved[$0.key] == $0.value }) else { throw CocoaError(.fileReadNoPermission) }
        }
        let profiles = Set(doc.spaces.map(\.profileID))
        var sentIDs: [UUID] = []
        var result = Self()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if scope.sidebar || scope.today || scope.appearance {
            var empty = Set<UUID>()
            for i in doc.spaces.indices {
                let s = doc.spaces[i]
                if !scope.sidebar { empty.formUnion([s.favoritesContainerID, s.pinnedContainerID]) }
                if !scope.today { empty.insert(s.todayContainerID) }
                if !scope.appearance {
                    doc.spaces[i].theme = .firstSpace
                    doc.spaces[i].emoji = ""
                    doc.spaces[i].symbol = nil
                }
            }
            for i in doc.items.indices where empty.contains(doc.items[i].id) { doc.items[i].children = [] }
            if !doc.spaces.isEmpty {
                // Keep published tab and folder identities independent of
                // titles and addresses. Never list unselected subtrees.
                let byID = Dictionary(doc.items.map { ($0.id,$0) }, uniquingKeysWith: { first,_ in first })
                var seen = Set<UUID>()
                func visit(_ parent: UUID, today: Bool, level: Int = 0) {
                    guard level < 32 else { return }
                    for id in byID[parent]?.children ?? [] {
                        guard let item = byID[id], seen.insert(id).inserted else { continue }
                        if let tab = item.tab {
                            let address = today || tab.savedURL.isEmpty ? tab.url : tab.savedURL
                            if PiSpaceFile.web(address) { sentIDs.append(id) }
                        } else if item.isFolder || item.isSplit {
                            sentIDs.append(id)
                            visit(id, today: today, level: level+1)
                        }
                    }
                }
                for space in doc.spaces {
                    visit(space.favoritesContainerID, today: false)
                    visit(space.pinnedContainerID, today: false)
                    visit(space.todayContainerID, today: true)
                }
                let portable = PiSpaceFile(doc)
                let plan = try portable.plan()
                result.files["Spaces.json"] = try encoder.encode(portable)
                result.counts["Spaces"] = plan.spaces.count
                result.counts["Web pages"] = plan.tabCount
                result.counts["Folders"] = plan.folderCount
                if offline {
                    if scope.sidebar || scope.today { result.files["Bookmarks.html"] = bookmarks(portable) }
                    omitted.append("Sidebar items excluded as unsupported or unavailable: " + String(portable.omitted))
                }
            }
        }
        if scope.archive {
            let entries = input.archive.compactMap { row -> Closed? in
                guard let id = row.sourceSpaceID, scope.spaces.contains(id), doc.spaceOrder.contains(id),
                      let url = row.item.tab?.url, PiSpaceFile.web(url) else { return nil }
                return Closed(id: row.id, spaceID: id, title: row.item.displayTitle, url: url,
                              date: row.archivedAt, reason: String(describing: row.reason))
            }
            result.files["Archive.json"] = try encoder.encode(entries)
            result.counts["Archive entries"] = entries.count
            if offline {
                let requested = input.archive.filter { row in row.sourceSpaceID.map(scope.spaces.contains) ?? false }
                omitted.append("Unsupported archive entries in selected Spaces: " + String(requested.count - entries.count))
            }
        }
        if scope.shortcuts {
            result.files["Shortcuts.json"] = try encoder.encode(input.keys)
            result.counts["Shortcut overrides"] = input.keys.shortcuts.count
        }
        if scope.notes {
            var n = 0
            for profile in profiles {
                let store = PiNoteStore(root: input.origin, profile: profile)
                let label = profile?.uuidString ?? "Default"
                guard FileManager.default.fileExists(atPath: store.folder.path) else { continue }
                // Do not call index() here. It can repair permissions or create
                // a folder during a read-only preview.
                for directory in [store.folder.deletingLastPathComponent(), store.folder] {
                    let info = try directory.resourceValues(forKeys: [.isDirectoryKey,.isSymbolicLinkKey])
                    guard info.isDirectory == true, info.isSymbolicLink != true else { throw CocoaError(.fileReadNoPermission) }
                }
                let names = try FileManager.default.contentsOfDirectory(atPath: store.folder.path)
                var notes = [PiNote]()
                for name in names.sorted() where name.hasSuffix(".json") {
                    guard let id = UUID(uuidString: String(name.dropLast(5))), name == id.uuidString + ".json" else { continue }
                    let data = try PiDocumentArchive.bytes(store.folder.appendingPathComponent(name))
                    let note = try JSONDecoder().decode(PiNote.self, from: data)
                    guard note.id == id else { throw CocoaError(.fileReadCorruptFile) }
                    // Preserve the last complete snapshot until this edit has
                    // every local image required to restore the document.
                    try PiDocumentArchive.validateNote(note)
                    if offline {
                        let prefix = "Markdown/" + label + "/" + id.uuidString + "/"
                        result.files[prefix + "Note.md"] = note.markdown
                        for (name, data) in note.pictures ?? [:] {
                            guard PiNote.imageName(name), name.utf8.count <= 190 else { throw CocoaError(.fileWriteInvalidFileName) }
                            result.files[prefix + name] = data
                        }
                    }
                    notes.append(note)
                }
                if !notes.isEmpty {
                    result.files["Notes-" + label + ".json"] = try PiDocumentArchive(notes: notes).encoded()
                    n += notes.count
                }
            }
            result.counts["Notes"] = n
        }
        if scope.easels {
            for item in input.boards {
                var board = try PiDocumentArchive.Board.read(item, folder: input.boardFolder)
                _ = try board.prepared()
                if !offline { board.pictures = try board.pictures.mapValues { try PiSyncPicture.bytes($0) } }
                for i in board.easel.items.indices {
                    if case .capture(var capture) = board.easel.items[i].kind {
                        capture.live = false
                        board.easel.items[i].kind = .capture(capture)
                    }
                }
                result.files["Easel-" + item.id.uuidString + ".json"] = try PiDocumentArchive(easels: [board]).encoded()
            }
            result.counts["Easels"] = input.boards.count
        }
        if scope.boosts {
            let safe = try input.boosts.map { item -> Boost in
                var clean = try PiDocumentArchive.disabledAppearance(item)
                clean.id = item.id
                return clean
            }
            result.files["Visual Boosts.json"] = try PiDocumentArchive(boosts: safe).encoded()
            result.counts["Visual Boosts"] = safe.count
        }
        if offline {
            if scope.easels { omitted.append("Live Easel captures are frozen. The editable archives retain the original picture bytes.") }
            if scope.boosts { omitted.append("Boost code, activation and Zap rules are excluded.") }
            omitted.append("Passwords, cookies and service grants are excluded. Selected web addresses and document text may contain private details.")
            let sections = ["Pi offline archive · version 1", "Included categories", scope.categories.joined(separator: ", "),
                            "Omissions and changes"] + omitted
            result.files["Read Me.txt"] = Data(sections.joined(separator: "\n").utf8)
        }
        let manifest = Manifest(version: 1, scopeID: scope.id, alias: scope.alias,
                                categories: scope.categories, spaces: doc.spaceOrder, profiles: bindings, sidebarItems: sentIDs, counts: result.counts,
                                hashes: result.files.mapValues(SettingsSyncService.hash))
        let encoded = try encoder.encode(manifest)
        result.files["Selected Manifest.json"] = encoded
        result.fingerprint = SettingsSyncService.hash(encoded)
        return result
    }

    /// Build in a hidden sibling and publish once, after all checksums are known.
    /// No pre-existing path can be replaced, even if a provider created it.
    func publish(_ scope: PiSyncScope) throws -> URL {
        let fm = FileManager.default
        guard scope.valid, let folder = scope.destination,
              try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true,
              folder.resolvingSymlinksInPath().standardizedFileURL.path == folder.standardizedFileURL.path
        else { throw CocoaError(.fileWriteNoPermission) }
        let root = folder.appendingPathComponent("Pi Selected " + scope.id.uuidString, isDirectory: true)
        if !fm.fileExists(atPath: root.path) {
            try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        let attrs = try root.resourceValues(forKeys: [.isDirectoryKey,.isSymbolicLinkKey])
        guard attrs.isDirectory == true, attrs.isSymbolicLink != true else { throw CocoaError(.fileWriteNoPermission) }
        let temp = root.appendingPathComponent("." + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: temp) }
        for (name,data) in files where name != "Selected Manifest.json" {
            try Task.checkCancellation()
            try BundleDirectory.write(data, to: name, in: temp)
        }
        guard let manifest = files["Selected Manifest.json"] else { throw CocoaError(.fileWriteUnknown) }
        try BundleDirectory.write(manifest, to: "Selected Manifest.json", in: temp)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let final = root.appendingPathComponent(stamp + " " + UUID().uuidString.prefix(8))
        try Task.checkCancellation()
        try fm.moveItem(at: temp, to: final)
        return final
    }
}

@MainActor @Observable final class PiSelectiveSync {
    static let shared = PiSelectiveSync()
    struct State: Codable {
        var deviceID: String
        var alias: String
        var active: PiSyncScope?
        var digest: String?
    }
    private(set) var job: PiSyncScope?
    private(set) var busy = false
    private(set) var message: String?
    @ObservationIgnored private weak var sync: SettingsSyncService?
    @ObservationIgnored private var timer: Task<Void,Never>?
    private var state: State?
    private var file: URL { AppPaths.file("pi-selected-sync-local.json") }

    func start(_ service: SettingsSyncService) {
        guard sync !== service else { return }
        sync = service
        job = nil
        state = nil
        timer?.cancel()
        guard !service.deviceID.isEmpty,
              let bytes = try? PiDocumentArchive.bytes(file),
              let saved = try? JSONDecoder().decode(State.self, from: bytes),
              saved.deviceID == service.deviceID else { return }
        service.useReviewedAlias(saved.alias)
        state = saved
        if let scope = saved.active, scope.valid, scope.deviceID == service.deviceID {
            job = scope
            schedule()
        }
    }

    private func schedule() {
        timer?.cancel()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 300_000_000_000) } catch { return }
                await self?.refresh()
            }
        }
    }
    private func persist(_ next: State) throws {
        try BundleDirectory.write(JSONEncoder().encode(next), to: file.lastPathComponent, in: AppPaths.supportDir)
        state = next
        job = next.active
        sync?.useReviewedAlias(next.alias)
    }
    func saveAlias(_ input: String) throws {
        guard let sync, !busy, !sync.deviceID.isEmpty else { throw CocoaError(.fileWriteNoPermission) }
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 48, name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        var active = job
        active?.alias = name
        try persist(State(deviceID: sync.deviceID, alias: name, active: active))
        message = "Alias saved for future writes."
    }
    func stop() throws {
        guard !busy, var saved = state else { return }
        saved.active = nil
        saved.digest = nil
        try persist(saved)
        timer?.cancel()
        message = "Stopped. Copies already saved in the folder remain there."
    }

    func payload(_ scope: PiSyncScope, offline: Bool = false) async throws -> PiScopePayload {
        guard let sync, scope.deviceID == sync.deviceID, scope.valid, sync.canSyncRecovery() else { throw CocoaError(.fileReadNoPermission) }
        if scope.archive { sync.scopeStore.waitForSecondaryLoad() }
        let doc = sync.scopeSidebar
        let archive = scope.archive ? sync.scopeArchive : []
        let origin = AppPaths.supportDir
        let keyIDs = scope.shortcuts ? Set(KeyBindingRegistry.defaults.map(\.id)) : []
        let payload = try await Task.detached(priority: .utility) {
            let fm = FileManager.default
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let boardsURL = origin.appendingPathComponent(SettingsSync.easelsName)
            var boards: [Easel] = []
            if scope.easels, fm.fileExists(atPath: boardsURL.path) {
                guard try boardsURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw CocoaError(.fileReadNoPermission) }
                for name in try fm.contentsOfDirectory(atPath: boardsURL.path).sorted() where name.hasSuffix(".json") {
                    guard let id = UUID(uuidString: String(name.dropLast(5))), name == id.uuidString + ".json" else { continue }
                    let data = try PiDocumentArchive.bytes(boardsURL.appendingPathComponent(name))
                    let item = try decoder.decode(Easel.self, from: data)
                    guard item.id == id else { throw CocoaError(.fileReadCorruptFile) }
                    boards.append(item)
                }
            }
            var boosts: [Boost] = []
            let boostFile = origin.appendingPathComponent("boosts.json")
            if scope.boosts, fm.fileExists(atPath: boostFile.path) {
                boosts = try decoder.decode([Boost].self, from: PiDocumentArchive.bytes(boostFile))
            }
            var keys = KeyBindingOverrides()
            let keyFile = origin.appendingPathComponent(SettingsSync.keybindingsName)
            if scope.shortcuts, fm.fileExists(atPath: keyFile.path) {
                keys = try decoder.decode(KeyBindingOverrides.self, from: PiDocumentArchive.bytes(keyFile))
                keys.shortcuts = keys.shortcuts.filter { keyIDs.contains($0.key) }
                keys.priorities = keys.priorities.filter { keyIDs.contains($0.key) }
            }
            return try PiScopePayload.make(.init(scope: scope, document: doc, archive: archive,
                                                  keys: keys, boards: boards, boosts: boosts,
                                                  origin: origin, boardFolder: boardsURL), offline: offline)
        }.value
        // A recovery may have started during the off-main reads.
        guard sync.canSyncRecovery() else { throw CocoaError(.fileReadNoPermission) }
        return payload
    }

    func exportOnce(_ scope: PiSyncScope, reviewed: String) async throws -> URL {
        guard !busy, job == nil else { throw CocoaError(.fileWriteNoPermission) }
        busy = true
        defer { busy = false }
        let value = try await payload(scope, offline: true)
        guard value.fingerprint == reviewed else { throw CocoaError(.fileReadUnknown) }
        try Task.checkCancellation()
        let writer = Task.detached(priority: .userInitiated) { try value.publish(scope) }
        return try await withTaskCancellationHandler(operation: { try await writer.value }, onCancel: { writer.cancel() })
    }

    func begin(_ scope: PiSyncScope, reviewed: String) async throws {
        guard !busy, job == nil else { throw CocoaError(.fileWriteNoPermission) }
        busy = true
        defer { busy = false }
        var scope = scope
        guard let sync else { throw CocoaError(.fileReadNoPermission) }
        scope.profileBindings = Dictionary(sync.scopeSidebar.spaces.filter { scope.spaces.contains($0.id) }.map {
            ($0.id.uuidString, $0.profileID?.uuidString ?? "Default")
        }, uniquingKeysWith: { first,_ in first })
        let value = try await payload(scope)
        guard value.fingerprint == reviewed else { throw CocoaError(.fileReadUnknown) }
        try Task.checkCancellation()
        // Save consent only after a deliberate confirmation of the reviewed data.
        try persist(State(deviceID: scope.deviceID, alias: scope.alias, active: scope))
        schedule()
        await send(value, scope: scope)
    }
    func refresh() async {
        guard let scope = job, !busy else { return }
        guard sync?.canSyncRecovery() == true else {
            message = sync?.error ?? "Copies paused until recovery finishes."
            return
        }
        busy = true
        defer { busy = false }
        do {
            let value = try await payload(scope)
            guard job == scope else { return }
            if value.fingerprint == state?.digest { message = "No changes in the selected data."; return }
            await send(value, scope: scope)
        } catch PiDocumentArchive.Failure.missing {
            message = "Copies paused. A document needs a missing picture. The last complete copy is still available."
        } catch PiDocumentArchive.Failure.image {
            message = "Copies paused. A document contains an unreadable or oversized picture. The last complete copy is still available."
        } catch { message = "Copies paused. Check folder access or a Space that changed profile. Stop and review to choose a new scope." }
    }
    private func send(_ value: PiScopePayload, scope: PiSyncScope) async {
        do {
            _ = try await Task.detached(priority: .utility) { try value.publish(scope) }.value
            guard var next = state, next.active == scope else { return }
            next.digest = value.fingerprint
            try persist(next)
            message = "Last saved " + Date().formatted(date: .abbreviated, time: .shortened)
        } catch { message = "Could not finish saving. Check folder access and free space. Pi will retry in five minutes." }
    }
}
