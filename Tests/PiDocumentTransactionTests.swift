import Foundation
import CraCore

@MainActor enum EaselFiles {
    static var folder: URL {
        let path = AppPaths.file("Easels")
        try! FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        return path
    }
    static func store(_ id: UUID) -> JSONStore<Easel> { JSONStore("Easels/" + id.uuidString + ".json") }
    static func listChanged() {}
}
@MainActor enum PiDocumentRecovery {
    static func canResumeReconnect(_ id: UUID) -> Bool { false }
    static func canReconnect(_ id: UUID) -> Bool { false }
    static func didReconnect(_ id: UUID) { preconditionFailure() }
    static func boardIsOpen(_ id: UUID) -> Bool { false }
    static func noteIsOpen(_ id: UUID) -> Bool { false }
}

@main @MainActor enum RecoveryTest {
    static let home = AppPaths.supportDir
    static let profile = UUID(uuidString: "60000000-0000-0000-0000-000000000221")!
    static let app = AppComposition(clock: ManualScheduler())
    static let store = app.store
    static let transaction = PiDocumentTransaction(owner: nil, sidebar: store)
    static let notes = PiNoteStore(root: home, profile: nil)
    static let fm = FileManager.default
    static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    static let journal = AppPaths.file("Pi Recovery Default/pending.restore")
    static func copies(_ id: UUID?) -> [Boost] { BuiltInBoosts.saved(BoostStore.profile(id).boosts) }
    static func boards() throws -> [URL] {
        try fm.contentsOfDirectory(at: EaselFiles.folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
    }
    static func reject<T>(_ operation: () throws -> T) {
        do { _ = try operation(); fatalError("Operation succeeded unexpectedly") } catch {}
    }
    static func prepare() throws {
        let old = try notes.create(title: "unrelated", body: "before")
        let first = PiNote(id: UUID(), title: "map", body: "![map](photo.png)", changed: Date(), revision: 1, pictures: ["photo.png":png])
        var second = first
        second.title = "second"
        let frame = Easel.Rect(x: 0, y: 1, width: 10, height: 25)
        let easel = Easel(title: "picture", items: [.init(kind: .image(file: "x.png"), frame: frame)])
        let board = PiDocumentArchive.Board(easel: easel, pictures: ["x.png":png])
        var boost = Boost(host: "example.invalid", name: "appearance")
        boost.css = ".local { opacity: .8 }"
        let boosts = [nil, profile].map { PiDocumentTransaction.Appearance(profile: $0, boost: boost) }
        var invalid = board
        invalid.pictures.removeAll()
        reject { try transaction.stage(notes: [first], boards: [invalid], boosts: boosts, reconnect: []) }
        reject { try transaction.stage(notes: [first], boards: [board], boosts: boosts, reconnect: [], freeBytes: 128) }
        precondition(transaction.phase == nil)
        store.flushSaves()
        var portable = PiSpaceFile(store.document)
        let n = PiSpaceFile.Node(title: "Favorite", page: "Page", link: "https://example.invalid/page")
        portable.entries = [.init(title: "Restored", emoji: "", symbol: nil, profile: "Other",
                                  theme: .firstSpace, favorites: [], pinned: [n,n], today: [])]
        let url = AppPaths.file("Spaces.json")
        try JSONEncoder().encode(portable).write(to: url)
        let batch = PiDocumentReader.read([url])
        precondition(batch.issues.isEmpty && batch.portableSpaces.count == 1)
        let selection = try store.piPreviewRecoverySpaces(batch.portableSpaces[0])
        precondition(selection.count == 1 && selection[0].links.count == 2)
        var renamed = store.orderedSpaces.first!
        let original = renamed
        renamed.title = "An unrelated rename"
        store.updateSpace(renamed)
        reject { try transaction.stage(notes: [first], boards: [], boosts: [], reconnect: [], spaces: selection) }
        store.updateSpace(original)
        store.flushSaves()
        let count = try transaction.stage(notes: [first, second, first], boards: [board], boosts: boosts, reconnect: [], spaces: selection)
        precondition(count == 6 && transaction.phase == .pending)
        let attrs = try fm.attributesOfItem(atPath: journal.path)
        precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        reject { try transaction.stage(notes: [first], boards: [], boosts: [], reconnect: []) }
        reject { try transaction.resume(profileExists: { _ in false }) }
        let entries = try notes.index().entries
        let json = try boards()
        precondition(entries == [old] && json.isEmpty && copies(nil).isEmpty && copies(profile).isEmpty)
        precondition(PiDocumentTransaction(owner: profile).phase == nil)
    }
    static func verifySyncHold(expected: Bool) throws {
        let destination = AppPaths.file("test-sync")
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let sync = app.sync
        sync.runPictures = { work, done in done(work.run()) }
        _ = sync.enable(folder: destination)
        sync.poll()
        let manifest = destination.appendingPathComponent(SettingsSync.folderName).appendingPathComponent(SettingsSync.manifestName)
        precondition(fm.fileExists(atPath: manifest.path) != expected)
        if expected { precondition(sync.error?.contains("Document Recovery") == true) }
    }
    static func main() throws {
        let step = CommandLine.arguments.dropFirst(2).first.flatMap(Int.init)
        var calls = 0
        func tick() { calls += 1; if step == calls { _exit(91) } }
        let available: (UUID) -> Bool = { $0 == profile }
        switch CommandLine.arguments[1] {
        case "prepare": try prepare()
        case "resume": try transaction.resume(profileExists: available, afterWrite: tick)
        case "verify":
            let entries = try notes.index().entries, json = try boards()
            precondition(transaction.phase == .complete && entries.count == 3 && json.count == 1)
            precondition(store.orderedSpaces.count == 2 && store.orderedSpaces.last?.title == "Restored")
            precondition(store.orderedSpaces.last?.profileID == nil && store.profiles.isEmpty)
            precondition(store.tabs(under: store.orderedSpaces.last!.pinnedContainerID).count == 2)
            precondition(!PiSidebarHistory.available && store.integrityProblems().isEmpty)
            precondition(entries.filter { $0.pictures?["photo.png"] == png }.count == 2)
            let id = UUID(uuidString: json[0].deletingPathExtension().lastPathComponent)!
            let board = try PiDocumentArchive.Board.read(EaselFiles.store(id).load { fatalError() }, folder: EaselFiles.folder)
            precondition(board.pictures.count == 1 && board.pictures.values.first == png)
            for profile in [nil, profile] {
                let found = copies(profile)
                precondition(found.count == 1 && !found[0].enabled && found[0].css.isEmpty && found[0].pendingSource?.css != nil)
            }
            reject { try transaction.resume(profileExists: available) }
        case "undo":
            let kept = try transaction.undo(profileExists: available, afterWrite: tick)
            precondition(kept == 0)
        case "clean":
            let entries = try notes.index().entries
            let files = try fm.contentsOfDirectory(atPath: EaselFiles.folder.path)
            precondition(store.orderedSpaces.count == 1 && store.integrityProblems().isEmpty)
            precondition(transaction.phase == nil && entries.map(\.title) == ["unrelated"] && files.isEmpty)
            precondition(copies(nil).isEmpty && copies(profile).isEmpty)
        case "sidebar":
            var edited = store.orderedSpaces.last!
            edited.title = "After import"
            store.updateSpace(edited)
            let kept = try transaction.undo(profileExists: available)
            let entries = try notes.index().entries
            precondition(kept == 1 && store.orderedSpaces.last?.title == edited.title && entries.count == 1)
            print("PASS edited sidebar preserved during document undo")
        case "edits":
            for item in try notes.index().entries where item.title != "second" {
                _ = try notes.save(item, title: item.title, body: "new draft")
            }
            let json = try boards()[0]
            let extra = json.deletingPathExtension().appendingPathComponent("extra.txt")
            try Data("private".utf8).write(to: extra)
            BoostStore.shared.setEnabled(copies(nil)[0].id, true)
            let kept = try transaction.undo(profileExists: available)
            let entries = try notes.index().entries
            precondition(kept == 3 && entries.count == 2 && entries.allSatisfy { $0.body == "new draft" })
            precondition(fm.fileExists(atPath: json.path) && fm.fileExists(atPath: extra.path))
            precondition(copies(nil).first?.enabled == true && copies(profile).isEmpty)
            print("PASS edited and unrelated Notes, extra picture and changed Boost survive selective rollback")
        case "discard":
            try transaction.discard()
            reject { try transaction.undo(profileExists: available) }
            let entries = try notes.index().entries
            precondition(entries.count == 3 && transaction.phase == nil)
            print("PASS explicit keep clears recovery data without changing originals or copies")
        case "redirected":
            let folder = try boards()[0].deletingPathExtension()
            let other = AppPaths.file("other")
            try fm.moveItem(at: folder, to: other)
            try fm.createSymbolicLink(at: folder, withDestinationURL: other)
            let kept = try transaction.undo(profileExists: available)
            let files = try fm.contentsOfDirectory(atPath: other.path)
            precondition(kept == 1 && files.count == 1)
            print("PASS redirected attachments untouched")
        case "orphan":
            let kept = try transaction.undo(profileExists: { _ in false })
            precondition(kept == 1 && copies(profile).count == 1 && copies(nil).isEmpty)
            print("PASS deleted profile kept isolated")
        case "hold":
            try verifySyncHold(expected: true)
            print("PASS pending restore paused sync on restart")
        case "release":
            try verifySyncHold(expected: false)
            print("PASS completed restore allows folder sync")
        case "disk":
            let sidebar = AppPaths.file("sidebar.json")
            // Fail the next disk write after the in-memory graph has changed.
            // Retrying in the same process must still re-save and verify it.
            func denyWrite() throws {
                try fm.removeItem(at: sidebar)
                try fm.createDirectory(at: sidebar, withIntermediateDirectories: false)
            }
            _ = store.orderedSpaces
            try denyWrite()
            reject { try transaction.resume(profileExists: available) }
            precondition(transaction.phase == .pending && store.orderedSpaces.count == 2)
            try fm.removeItem(at: sidebar)
            try transaction.resume(profileExists: available)
            let saved = JSONStore<SidebarDocument>("sidebar.json").load { fatalError() }
            precondition(saved.spaces.count == 2 && transaction.phase == .complete)
            try denyWrite()
            reject { try transaction.undo(profileExists: available) }
            precondition(transaction.phase == .undoing && store.orderedSpaces.count == 1)
            try fm.removeItem(at: sidebar)
            _ = try transaction.undo(profileExists: available)
            let restored = JSONStore<SidebarDocument>("sidebar.json").load { fatalError() }
            precondition(restored.spaces.count == 1 && transaction.phase == nil)
            print("PASS failed sidebar write and undo retained the checkpoint until the on-disk graph matched")
        case "stale":
            let previous = try transaction.checkpoint()!
            try transaction.discard(matching: previous)
            let note = PiNote(id: UUID(), title: "other", body: "other batch", changed: Date(), revision: 1)
            _ = try transaction.stage(notes: [note], boards: [], boosts: [], reconnect: [])
            try transaction.resume(profileExists: available)
            reject { try transaction.undo(matching: previous, profileExists: available) }
            reject { try transaction.discard(matching: previous) }
            precondition(transaction.phase == .complete)
            print("PASS stale confirmations cannot undo or discard a newer restore")
        case "finish":
            try transaction.discard { _exit(91) }
        case "finished":
            precondition(transaction.phase == .keeping)
            reject { try transaction.undo(profileExists: available) }
            try transaction.discard()
            let entries = try notes.index().entries
            precondition(transaction.phase == nil && entries.count == 3 && store.orderedSpaces.count == 2)
            print("PASS interrupted Keep is resumable and prevents undo")
        case "profile":
            let owner = store.createProfile(name: "Recover here")
            let other = store.createProfile(name: "Other")
            let owned = PiDocumentTransaction(owner: owner.id, sidebar: store)
            let note = PiNote(id: UUID(), title: "Test", body: "Test", changed: Date(), revision: 1)
            _ = try owned.stage(notes: [note], boards: [], boosts: [], reconnect: [])
            store.deleteProfile(owner.id)
            store.deleteProfile(other.id)
            precondition(store.profile(owner.id) != nil && store.profile(other.id) == nil)
            try owned.resume(profileExists: { $0 == owner.id })
            store.deleteProfile(owner.id)
            precondition(store.profile(owner.id) != nil)
            try owned.discard()
            store.deleteProfile(owner.id)
            precondition(store.profile(owner.id) == nil)
            print("PASS pending and complete recovery protect only their owner until resolved")
        case "break-receipt", "remove-receipt":
            let dir = journal.deletingLastPathComponent()
            let name = try fm.contentsOfDirectory(atPath: dir.path).first { $0.hasPrefix("Spaces-") }!
            let receipt = dir.appendingPathComponent(name)
            if CommandLine.arguments[1] == "remove-receipt" {
                try fm.removeItem(at: receipt)
            } else {
                var bytes = try Data(contentsOf: receipt)
                bytes[0] ^= 1
                try bytes.write(to: receipt)
            }
        case "damaged-spaces":
            let original = transaction.phase!
            let entries = try notes.index().entries
            let count = store.orderedSpaces.count
            reject { try transaction.checkpoint() }
            reject { try transaction.resume(profileExists: available) }
            reject { try transaction.undo(profileExists: available) }
            reject { try transaction.discard() }
            precondition(transaction.phase == original)
            try transaction.quarantineDamagedPlan()
            let after = try notes.index().entries
            precondition(transaction.phase == nil && entries.count == after.count && store.orderedSpaces.count == count)
            try verifySyncHold(expected: false)
            print("PASS detected damaged Spaces receipt on restart, safely set aside \(original) plan and released sync")
        case "corrupt":
            var modified = try Data(contentsOf: journal)
            modified[0] ^= 1
            try modified.write(to: journal)
            reject { try transaction.resume(profileExists: available) }
            reject { try transaction.undo(profileExists: available) }
            let entries = try notes.index().entries
            precondition(entries.count == 1 && transaction.phase == .pending)
            try transaction.quarantineDamagedPlan()
            precondition(transaction.phase == nil)
            print("PASS checksum mismatch blocks mutation and allows setting aside the damaged copy")
        default: fatalError()
        }
    }
}
