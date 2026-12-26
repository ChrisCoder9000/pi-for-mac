import Foundation
import CraCore

@main
enum PiDocumentRecoveryTests {
    enum Failure: Error { case expectedFailure }
    static func reject<T>(_ operation: () throws -> T) throws {
        do { _ = try operation() } catch { return }
        throw Failure.expectedFailure
    }

    @MainActor static func main() throws {
        let root = AppPaths.supportDir
        let fs = FileManager.default
        let store = PiNoteStore(root: root, profile: UUID())
        let note = try store.create(title: "Private π", body: "## Text\n\n漢字 🧭")
        let img = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let frame = Easel.Rect(x: 12, y: 25, width: 145, height: 97)
        var live = Easel.Capture(url: "https://example.invalid", title: "Test", image: "image.png", captured: Date())
        live.live = true
        var easel = Easel(title: "Fixture", items: [
            .init(kind: .image(file: "image.png"), frame: frame),
            .init(kind: .text("Fixture", size: 20), frame: frame),
            .init(kind: .capture(live), frame: frame),
            .init(kind: .link(.init(url: "https://example.invalid", image: "image.png", icon: "image.png")), frame: frame)
        ])
        easel.thumbnail = easel.items[0].id
        let folder = EaselFiles.folder.appendingPathComponent(easel.id.uuidString, isDirectory: true)
        try fs.createDirectory(at: folder, withIntermediateDirectories: true)
        let picture = folder.appendingPathComponent("image.png")
        try img.write(to: picture)
        let board = try PiDocumentArchive.Board.read(easel, folder: EaselFiles.folder)
        let prepared = try board.prepared()
        precondition(board.pictures.count == 1 && prepared.pictures.count == 1 && prepared.pictures.values.first == img)
        precondition(prepared.easel.id != easel.id && prepared.easel.thumbnail == easel.thumbnail)
        precondition(prepared.easel.items.map(\.id) == easel.items.map(\.id))
        precondition(Set(prepared.easel.items.flatMap(Easel.files)) == Set(prepared.pictures.keys))
        guard case .capture(let capture) = prepared.easel.items[2].kind else { fatalError() }
        precondition(capture.live == false)
        print("PASS  Original images, deduplication, capture state, ordering, thumbnails and fresh file names")

        var boost = Boost(host: "www.example.invalid", name: "Synthetic")
        boost.css = "body {color: green}"
        boost.js = "throw Error('Never run')"
        boost.zapped = [".fixture"]
        boost.brightness = 75
        let archive = PiDocumentArchive(notes: [note], easels: [board], boosts: [boost])
        let source = root.appendingPathComponent("backup.json")
        let data = try archive.encoded()
        try data.write(to: source)
        let previous = try fs.contentsOfDirectory(atPath: root.path).sorted()
        let batch = PiDocumentReader.read([source])
        let after = try fs.contentsOfDirectory(atPath: root.path).sorted()
        precondition(after == previous && batch.issues.isEmpty)
        precondition(PiDocumentReader.unchanged(batch.revisions))
        try Data("changed".utf8).write(to: source)
        precondition(!PiDocumentReader.unchanged(batch.revisions))
        try data.write(to: source)
        precondition(PiDocumentReader.unchanged(batch.revisions))
        print("PASS modified source refused before restore, matching preview accepted")
        let result = batch.documents
        precondition(result.notes == [note] && result.boosts == [boost])
        precondition(result.easels[0].easel == board.easel && result.easels[0].pictures == board.pictures)
        try PiDocumentRecovery.saveBoard(result.easels[0])
        let files = try fs.contentsOfDirectory(at: EaselFiles.folder, includingPropertiesForKeys: nil)
        let json = files.filter { $0.pathExtension == "json" }
        precondition(json.count == 1)
        let recovered = try JSONDecoder().decode(Easel.self, from: Data(contentsOf: json[0]))
        let reloaded = try PiDocumentArchive.Board.read(recovered, folder: EaselFiles.folder)
        precondition(recovered.id != easel.id && reloaded.pictures.values.first == img)
        let original = try Data(contentsOf: picture)
        precondition(original == img)
        var notifications = 0
        BoostStore.changed = { _, _ in notifications += 1 }
        try BoostStore.shared.recoverAppearance(result.boosts[0])
        let saved = BuiltInBoosts.saved(BoostStore.shared.boosts)
        precondition(saved.count == 1 && !saved[0].enabled && saved[0].id != boost.id)
        precondition(saved[0].brightness == 75 && saved[0].css.isEmpty && saved[0].js.isEmpty && saved[0].zapped.isEmpty)
        precondition(notifications == 0)
        precondition(saved[0].pendingSource?.css == boost.css && saved[0].pendingSource?.js == boost.js && saved[0].pendingSource?.zapped == boost.zapped)
        print("PASS  Read-only preview, exact archived documents, saved board and disabled Boost with locked source and no notifications")

        var bad = board
        bad.pictures = [:]
        try reject { try bad.prepared() }
        bad.pictures = ["image.png":Data("not an image".utf8)]
        try reject { try bad.prepared() }
        bad = board
        bad.easel.items[0].kind = .image(file: "../image.png")
        try reject { try bad.prepared() }
        bad.easel.items[0].kind = .link(.init(url: "javascript:alert(1)"))
        try reject { try bad.prepared() }
        bad.easel.items[0].kind = .link(.init(url: "https://owner:secret@example.invalid"))
        try reject { try bad.prepared() }
        bad.easel.items[0].frame.width = 1e20
        try reject { try bad.prepared() }
        var invalid = boost
        invalid.host = "a.invalid/redirect"
        try reject { try BoostStore.shared.recoverAppearance(invalid) }
        invalid = boost
        invalid.font = -1
        try reject { try BoostStore.shared.recoverAppearance(invalid) }
        let link = root.appendingPathComponent("ref.json")
        try fs.createSymbolicLink(at: link, withDestinationURL: source)
        precondition(!PiDocumentReader.read([link]).issues.isEmpty)
        print("PASS  Missing and invalid images, path traversal, unsafe links, oversized geometry, invalid Boosts and symlinks")

        let loose = root.appendingPathComponent("loose.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(easel).write(to: loose)
        precondition(PiDocumentReader.read([loose]).documents.easels.isEmpty)
        let looseBatch = PiDocumentReader.read([loose, picture])
        precondition(looseBatch.documents.easels.first?.easel.items.count == 4 && looseBatch.issues.isEmpty)
        let legacy = root.appendingPathComponent("exports.json")
        let examples = """
        {"notes":[{"title":"Flat","markdown":"Hello"}],"boosts":[{"domain":"example.invalid","customCSS":"p {color: blue}"}],
        "easels":[{"title":"Recovered","objects":[{"frame":{"x":2,"y":3,"width":46,"height":14},"content":{"type":"image","file":"image.png"}}]}]}
        """
        try Data(examples.utf8).write(to: legacy)
        let md = root.appendingPathComponent("test.md")
        try note.markdown.write(to: md)
        let converted = PiDocumentReader.read([legacy,picture,md]).documents
        precondition(converted.notes.map(\.body) == ["Hello",note.body])
        precondition(converted.boosts.first?.css == "p {color: blue}" && converted.easels.first?.pictures["image.png"] == img)
        let malformed = root.appendingPathComponent("unsupported.json")
        var extra = board
        extra.pictures["unused.png"] = img
        try PiDocumentArchive(easels: [extra]).encoded().write(to: malformed)
        let filtered = PiDocumentReader.read([malformed])
        precondition(filtered.documents.easels.first?.pictures == board.pictures && filtered.issues.count == 1)
        try PiDocumentArchive(piDocumentFormat: 2, notes: [note]).encoded().write(to: malformed)
        let unknown = PiDocumentReader.read([malformed])
        precondition(unknown.documents.notes.isEmpty && !unknown.issues.isEmpty)
        print("PASS  Loose board with explicit sidecars, ISO timestamps, Markdown, plain JSON, attachment filtering and unknown versions")

        try media(root)
    }

    @MainActor static func media(_ root: URL) throws {
        let fs = FileManager.default
        let folder = root.appendingPathComponent("Local", isDirectory: true)
        try fs.createDirectory(at: folder, withIntermediateDirectories: false)
        let existing = folder.appendingPathComponent("existing.txt")
        let renamed = folder.appendingPathComponent("new-name.png")
        try Data("Do not change".utf8).write(to: existing)
        try Data("A second fixture".utf8).write(to: renamed)
        func snapshot() throws -> [String:Data] {
            var result: [String:Data] = [:]
            for file in try fs.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                result[file.lastPathComponent] = try Data(contentsOf: file)
            }
            return result
        }
        let original = try snapshot()
        let history = DownloadHistory.shared
        let records = """
        {"downloads":[{"path":"existing.txt"},{"path":"existing.txt"},{"path":"private","incognito":true}],
        "captures":["original.png"],"media":[{"url":"https://example.invalid/never-fetch"}],"screenshots":["absent.png"]}
        """
        var plan = PiMediaPlan()
        try plan.addRecords(Data(records.utf8))
        precondition(plan.rows.count == 5 && plan.skipped == 1)
        try plan.match(in: folder)
        let known = plan.rows.first { $0.name == "existing.txt" }!.id
        let missing = plan.rows.first { $0.name == "absent.png" }!.id
        let originalIndex = plan.rows.firstIndex { $0.name == "original.png" }!
        plan.rows[originalIndex].chosen = renamed
        let replacement = plan.rows[originalIndex].id
        let states = plan.states(history: [])
        precondition(states[known] == .moved && states[missing] == .missing && states[replacement] == .renamed)
        precondition(states.values.contains(.duplicate) && states.values.contains(.remote))
        let cancelled = try snapshot()
        precondition(cancelled == original && history.entries.isEmpty)
        precondition(plan.changes([missing], history: [], profile: "Test") == nil)
        let change = plan.changes([known,replacement], history: [], profile: "Test")!
        precondition(history.reconnect(change.after, replacing: change.before))
        precondition(history.entries.count == 2 && history.entries.map(\.path).contains(renamed.path))
        precondition(!history.reconnect(change.after, replacing: change.before))
        precondition(history.reconnect(change.before, replacing: change.after))
        let restored = try snapshot()
        precondition(history.entries.isEmpty && restored == original)
        let stale = DownloadList.Entry(id: UUID(), path: folder.appendingPathComponent("old-name.png").path, date: Date(), profile: "Test")
        let privateRow = DownloadList.Entry(id: UUID(), path: "private", date: Date(), incognito: true)
        history.entries = [stale, privateRow]
        var repair = PiMediaPlan()
        repair.rows.append(.init(kind: .download, original: stale.path, historyID: stale.id, chosen: renamed))
        let edit = repair.changes([repair.rows[0].id], history: history.entries, profile: "Test")!
        precondition(history.reconnect(edit.after, replacing: edit.before))
        precondition(history.entries[0].id == stale.id && history.entries[0].path == renamed.path)
        let saved = try JSONDecoder().decode([DownloadList.Entry].self, from: Data(contentsOf: history.file.url))
        precondition(saved.count == 1 && saved[0].id == stale.id)
        precondition(history.reconnect(edit.before, replacing: edit.after))
        let final = try snapshot()
        precondition(history.entries == [stale, privateRow] && final == original)
        print("PASS  Media folder match, renamed, missing, remote, duplicate, skipped private rows, cancel, guarded undo and unchanged files")
    }
}
