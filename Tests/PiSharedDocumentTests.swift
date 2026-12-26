import Foundation
import ImageIO
import UniformTypeIdentifiers
import CraCore

@MainActor private final class MockHost: PiSharingTransport {
    var records: [UUID: PiShareRevision] = [:]
    var grants: [String: PiShareRole] = ["A": .owner, "B": .editor, "C": .viewer]
    var sources: [UUID: String] = [:]
    var writes = 0
    var offline = false
    var race = false
    func fetch(_ id: UUID, address: PiShareAddress) async throws -> PiRemoteCopy {
        guard !offline else { throw PiShareIssue.offline }
        guard let role = grants[address.account], let row = records[id] else { throw PiShareIssue.denied }
        return PiRemoteCopy(revision: row, role: role, members: grants.keys.sorted(), author: sources[id] ?? "Unknown")
    }
    func save(_ id: UUID, address: PiShareAddress, expected: UUID?, revision: PiShareRevision) async throws {
        guard !offline else { throw PiShareIssue.offline }
        guard grants[address.account]?.writes == true else { throw PiShareIssue.denied }
        guard !race && records[id]?.id == expected else { throw PiShareIssue.changed }
        writes += 1
        records[id] = revision
        sources[id] = address.account == "A" ? "Owner" : "Editor"
    }
}

@main @MainActor private enum PiSharedDocumentTests {
    static var count = 0
    static func check(_ ok: Bool, _ why: String) {
        precondition(ok, why)
        count += 1
    }
    static func checkPictureSnapshots() throws {
        func image(_ width: Int, _ height: Int) -> Data {
            let buffer = NSMutableData()
            let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(red: 0.2, green: 0.4, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let dest = CGImageDestinationCreateWithData(buffer, UTType.png.identifier as CFString, 1, nil)!
            let tags = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: "private metadata"]]
            CGImageDestinationAddImage(dest, context.makeImage()!, tags as CFDictionary)
            precondition(CGImageDestinationFinalize(dest))
            return buffer as Data
        }
        let first = image(1000, 500), second = image(34, 41)
        let photos = ["hidden name.png": first, "other.png": second]
        let note = PiShareContent.note("Review", "π ![Green](./hidden%20name.png) ![Hidden alt](other.png) ![Again](<hidden name.png>)")
        let frame = Easel.Rect(x: 0, y: 0, width: 100, height: 50)
        let capture = Easel.Capture(url: "https://example.invalid/path?secret=private", title: "Green", image: "hidden name.png", live: true)
        let board = Easel(title: "Review", items: [
            .init(kind: .text("π", size: 12), frame: frame),
            .init(kind: .capture(capture), frame: frame),
            .init(kind: .image(file: "other.png"), frame: frame)
        ])
        var bad = note
        bad.pictures = photos
        check((try? PiShareBook(bad)) == nil, "note images cannot enter local shared history or a private upload")
        check((try? note.snapshotDraft(notePictures: ["../invalid.png": first])) == nil, "invalid note attachment name rejected")
        check((try? note.snapshotDraft(notePictures: ["bad.png": Data([0, 1, 2])])) == nil, "damaged note attachment rejected")
        check(first.range(of: Data("private metadata".utf8)) != nil, "fixture contains image metadata")
        for var source in [note, .init(title: board.title, easel: board, pictures: photos)] {
            let draft = try source.snapshotDraft(notePictures: source.easel == nil ? photos : [:])
            check(draft.pictures.count == 2 && draft.pictures.first?.alt == "Green", "stable picture order with source alt text")
            check(!draft.excerpt.text.contains("hidden") && !draft.excerpt.text.contains("other.png") &&
                  !draft.excerpt.text.contains("Hidden alt"), "local references and unselected descriptions stay out of public text")
            check(try PiSnapshot.read(draft.excerpt.link()) == draft.excerpt, "compatible text-only link")
            var selected = draft.pictures[0]
            check(selected.width == 420 && selected.height == 210, "bounded aspect-preserving render")
            check(selected.png.range(of: Data("private metadata".utf8)) == nil, "PNG metadata removed")
            check(try PiDocumentArchive.Board.image(selected.png).suffix == "png", "saved image decodes")
            selected.alt = "alt \"<a>\" & π"
            let edited = PiSnapshot(kind: source.kind, title: "Reviewed title", text: "Reviewed <script>π</script>")
            let html = try edited.file(pictures: [selected])
            source.title = "Original changed"
            source.pictures.removeAll()
            let output = String(decoding: html, as: UTF8.self)
            check(output.contains("π · \(source.kind) snapshot") && output.contains("Reviewed title") &&
                  output.contains("Reviewed &lt;script&gt;π&lt;/script&gt;"), "immutable saved snapshot")
            check(output.contains(#"alt="alt &quot;&lt;a&gt;&quot; &amp; π""#) && output.contains(selected.png.base64EncodedString()),
                  "reviewed alt and PNG survive")
            check(output.components(separatedBy: "<img ").count == 2 && !output.contains(draft.pictures[1].png.base64EncodedString()),
                  "exactly one picture included")
            check(!output.contains("example.invalid") && !output.contains("hidden") && !output.contains("<script>"), "no live embed or source identity")
            selected.alt = "file:///Users/private"
            check((try? edited.file(pictures: [selected])) == nil, "embedded local URL blocked in alt")
            let unsafe = PiSnapshot(kind: source.kind, title: "Test", text: String(repeating: "π", count: 4200) + " file:///tmp/a")
            check((try? unsafe.file(pictures: [])) == nil, "unsafe oversized file blocked")
        }
    }

    static func main() async throws {
        let marker = "A page with π\n<img src=\"https://example.invalid/anything\">\n💬"
        for kind in ["Note", "Easel"] {
            let item = PiSnapshot(kind: kind, title: "An excerpt", text: marker)
            let link = try item.link()
            check(link.hasPrefix(PiSnapshot.prefix) && link.count <= 8192, "bounded HTTPS viewer")
            check(!link.contains("?") && !link.contains("example.invalid"), "fragment only")
            check(try PiSnapshot.read(link) == item, "Unicode round trip as inert text")
            check(!item.hasSensitiveText, "no warning on ordinary text")
            check((try? PiSnapshot.read(link.replacingOccurrences(of: "chrisss.me", with: "example.com"))) == nil, "wrong origin")
            check((try? PiSnapshot.read(link + "&")) == nil, "wrong alphabet")
            if let path = ProcessInfo.processInfo.environment["PI_SNAPSHOT_SAMPLE"] {
                try link.write(toFile: path + "-" + kind, atomically: true, encoding: .utf8)
            }
        }
        check(PiSnapshot(kind: "Note", title: "Hello", text: "https://example.org/?private=1").hasSensitiveText, "review query")
        for value in ["file:///Users/example/note", "a /Users/user/private", "/Volumes/Backup",
                      "https://name:secret@example.com", "https://name%40example.com", "http://localhost:3000",
                      "http://192.168.0.5", "javascript:void()", "http://[::1]/"] {
            check((try? PiSnapshot(kind: "Note", title: "Hi", text: value).link()) == nil, "reject \(value)")
        }
        for title in ["", "  ", "one\ntwo", "file:///tmp/title", String(repeating: "π", count: 513)] {
            check((try? PiSnapshot(kind: "Note", title: title, text: "").link()) == nil, "reject unsafe title")
        }
        check((try? PiSnapshot(kind: "Space", title: "Title", text: "Hello").link()) == nil, "unknown kind")
        do {
            _ = try PiSnapshot(kind: "Note", title: "Title", text: String(repeating: "π", count: 3100)).link()
            fatalError("accepted oversize link")
        } catch PiSnapshot.Issue.large { check(true, "offer file fallback") }
        let hidden = Data(#"{"kind":"Note","title":"A","text":"X","secret":"Y"}"#.utf8)
        check((try? PiSnapshot.read(PiSnapshot.prefix + hidden.base64EncodedString().replacingOccurrences(of: "=", with: ""))) == nil, "no hidden properties")
        let home = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try checkPictureSnapshots()
        let library = PiShareLibrary(folder: home.appendingPathComponent("Shared"))
        let second = PiShareLibrary(folder: home.appendingPathComponent("Second"))
        let host = MockHost()
        let mine = PiShareAddress(owner: "A", account: "A", participant: false)
        let peer = PiShareAddress(owner: "A", account: "B", participant: true)
        let guest = PiShareAddress(owner: "A", account: "C", participant: true)
        let content = PiShareContent.note("A <test>", "first\nsecond")
        var owner = try PiShareBook(content)
        owner.address = mine
        try owner.queue()
        try library.save(owner)
        check(try second.list().isEmpty, "no cross-profile list")
        host.offline = true
        do { _ = try await owner.exchange(host, send: true); fatalError("offline send succeeded") }
        catch PiShareIssue.offline {}
        owner = try library.list()[0]
        check(owner.pending == owner.head && host.writes == 0, "queue survives restart offline")
        do { try owner.record(.note("Oops", "stale")); fatalError("queued content replaced") }
        catch PiShareIssue.busy {}
        host.offline = false
        _ = try await owner.exchange(host, send: true)
        check(host.writes == 1 && owner.pending == nil && owner.remote == owner.head, "one upload consumes queue")
        _ = try await owner.exchange(host, send: true)
        check(host.writes == 1 && host.records.count == 1, "no duplicate send")
        let bytes = String(decoding: try JSONEncoder().encode(host.records[owner.id]!), as: UTF8.self)
        check(!bytes.contains("profile") && !bytes.contains("history") && !bytes.contains("account") && !bytes.contains("pending"), "one revision only")
        let readOnly = try await host.fetch(owner.id, address: guest)
        var viewer = try PiShareBook(id: owner.id, address: guest, copy: readOnly)
        check(viewer.role == .viewer && !viewer.canEdit, "read-only viewer")
        do { try viewer.record(content); fatalError("viewer edit") } catch PiShareIssue.denied {}
        do { try viewer.queue(); fatalError("viewer send") } catch PiShareIssue.denied {}
        let joined = try await host.fetch(owner.id, address: peer)
        var editor = try PiShareBook(id: owner.id, address: peer, copy: joined)
        try owner.record(content.editing(title: content.title, body: "changed first\nsecond"))
        try owner.queue()
        _ = try await owner.exchange(host, send: true)
        try editor.record(content.editing(title: content.title, body: "first\nchanged second"))
        try editor.queue()
        let participants = try await editor.exchange(host, send: true)
        check(participants == ["A", "B", "C"], "participant list from this document")
        check(editor.current.content.body == "changed first\nchanged second", "independent paragraph edits merged")
        check(editor.pending == nil && host.writes == 2 && editor.head != editor.remote, "merged revision needs new review")
        try editor.queue()
        host.race = true
        do { _ = try await editor.exchange(host, send: true); fatalError("concurrent change ignored") } catch PiShareIssue.changed {}
        check(host.writes == 2 && editor.pending == editor.head, "stale server tag cannot write")
        host.race = false
        _ = try await editor.exchange(host, send: true)
        _ = try await owner.exchange(host, send: false)
        check(owner.authors[owner.head] == "Editor", "editor attribution comes from transport")
        check(owner.head == editor.head, "explicit refresh receives updated shared version")
        let originalSnapshot = try viewer.current.content.html()
        _ = try await viewer.exchange(host, send: false)
        check(viewer.head == owner.head && !viewer.canEdit, "the viewer follows changes without gaining edit access")
        check(try viewer.current.content.html() != originalSnapshot, "a prior immutable snapshot stays independent")
        host.grants.removeValue(forKey: "C")
        let lastViewerCopy = viewer.head
        do { _ = try await viewer.exchange(host, send: false); fatalError("revoked viewer retained access") }
        catch PiShareIssue.denied {}
        check(viewer.role == .revoked && viewer.head == lastViewerCopy, "revocation stops refresh but cannot recall a local snapshot")
        let base = owner.current.content
        try owner.record(base.editing(title: "Mine", body: base.body))
        try editor.record(base.editing(title: "Theirs", body: base.body))
        try owner.queue()
        try editor.queue()
        _ = try await owner.exchange(host, send: true)
        _ = try await editor.exchange(host, send: true)
        check(editor.conflict == owner.head && editor.current.content.title == "Theirs", "same field conflict keeps both revisions")
        check(editor.history.contains { $0.content.title == "Mine" } && editor.pending == nil, "no unapproved overwrite")
        try editor.resolve(useRemote: false)
        check(editor.current.parent == owner.head && editor.current.content.title == "Theirs", "choice creates a revision")
        try editor.queue()
        let writes = host.writes
        host.grants.removeValue(forKey: "B")
        do { _ = try await editor.exchange(host, send: true); fatalError("revoked editor sent content") }
        catch PiShareIssue.denied {}
        check(editor.pending == nil && editor.role == .revoked && host.writes == writes, "revocation blocks retry")
        check(editor.current.content.title == "Theirs", "private unsent version survives")
        try library.save(editor)
        check(try library.list().first?.role == .revoked, "revocation survives relaunch")
        let note = PiShareContent.note("Before", "alpha\nbravo\ncharlie")
        let inserted = try note.editing(title: note.title, body: "alpha\nnew\nbravo\ncharlie")
        let edited = try note.editing(title: note.title, body: "alpha\nBRAVO\ncharlie")
        let deleted = try note.editing(title: note.title, body: "alpha\ncharlie")
        check(inserted.lines?[2].id == note.lines?[1].id, "middle insert preserves trailing IDs")
        let first = PiShareContent.merge(base: note, local: inserted, remote: edited)
        check(first?.body == "alpha\nnew\nBRAVO\ncharlie", "parallel insert and edit")
        check(first == PiShareContent.merge(base: note, local: edited, remote: inserted), "merge is symmetric")
        let upper = try note.editing(title: note.title, body: "ALPHA\nbravo\ncharlie")
        check(PiShareContent.merge(base: note, local: deleted, remote: upper)?.body == "ALPHA\ncharlie", "parallel delete and edit")
        check(PiShareContent.merge(base: note, local: deleted, remote: edited) == nil, "editing a deleted paragraph needs review")
        let rival = try note.editing(title: note.title, body: "alpha\nother\nbravo\ncharlie")
        check(PiShareContent.merge(base: note, local: rival, remote: inserted) == nil, "same gap insertion conflict")
        var deviceA = try PiShareBook(note)
        deviceA.address = mine
        try deviceA.queue()
        _ = try await deviceA.exchange(host, send: true)
        host.grants["B"] = .editor
        var deviceB = try PiShareBook(id: deviceA.id, address: peer, copy: try await host.fetch(deviceA.id, address: peer))
        check(deviceB.authors[deviceB.head] == "Owner", "new participant sees revision author")
        try deviceB.record(edited)
        try deviceA.record(note.editing(title: note.title, body: "alpha\nmine\ncharlie"))
        try deviceA.queue()
        _ = try await deviceA.exchange(host, send: true)
        try deviceB.queue()
        _ = try await deviceB.exchange(host, send: true)
        try second.save(deviceB)
        var replay = try second.list()[0]
        check(replay.conflict == deviceA.head && replay.head == deviceB.head, "paragraph conflict survives restart")
        check(replay.current.content.body == edited.body && replay.history.contains { $0.content.body == deviceA.current.content.body }, "recover both paragraph versions")
        try replay.resolve(useRemote: false)
        check(replay.current.parent == deviceA.head && replay.current.content == edited, "resolution preserves remote as parent")
        host.records.removeValue(forKey: deviceA.id)
        let currentID = owner.head
        try owner.record(owner.history[0].content, label: "Restored")
        check(owner.current.parent == currentID && owner.head != owner.history[0].id, "restore is a new revision")
        let html = String(decoding: try PiShareContent.note("x", "<script>bad()</script>").html(), as: UTF8.self)
        check(!html.contains("<script>") && html.contains("default-src 'none'") && html.contains("&lt;script&gt;"), "snapshot escapes text and blocks remote embeds")
        let frame = Easel.Rect(x: 0, y: 1, width: 120, height: 90)
        let board = Easel(title: "Plan", items: [.init(kind: .text("base", size: 12), frame: frame), .init(kind: .rectangle, frame: frame)])
        let source = PiShareContent(title: board.title, easel: board)
        var left = source, right = source
        left.easel?.items[0].kind = .text("new", size: 12)
        right.easel?.items[1].frame.x = 40
        let merged = PiShareContent.merge(base: source, local: left, remote: right)
        check(merged?.easel?.items[0] == left.easel?.items[0] && merged?.easel?.items[1] == right.easel?.items[1], "two independent card edits survive")
        right.easel?.items[0].kind = .text("conflict", size: 12)
        check(PiShareContent.merge(base: source, local: left, remote: right) == nil, "one conflicting card needs human review")
        var smuggled = source
        smuggled.pictures["unused.png"] = Data("sensitive".utf8)
        do { try smuggled.validate(); fatalError("unused pictures allowed") } catch PiShareIssue.invalid {}
        check(try library.list().count == 1, "one document on disk")
        try library.remove(editor.id)
        check(try library.list().isEmpty, "local removal only")
        check(host.records.count == 1, "removing local copy leaves remote untouched")
        print("PASS — \(count) Pi shared-document checks, isolated store and in-memory host")
    }
}
