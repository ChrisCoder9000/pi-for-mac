import Foundation
import CraCore
@main @MainActor enum Check {
    static func main() async throws {
        let home = CKContainer.home
        func require(_ yes: Bool) { precondition(yes) }
        do { _ = try await PiSharedCloud.connect(); fatalError("unsigned") } catch PiShareIssue.unavailable {}
        require(CKContainer.constructed == 0)
        CloudKitSyncTransport.isEnabled = true
        do { _ = try await PiSharedCloud.connect(); fatalError("account") } catch PiShareIssue.unavailable {}
        CKContainer.signedIn = true
        let owner = try await PiSharedCloud.connect()
        let frame = Easel.Rect(x:0,y:0,width:512,height:512)
        let board = Easel(title:"Reviewed drawing",items:[.init(kind:.image(file:"private-filename.png"),frame:frame)])
        let file = home.appendingPathComponent("image.png")
        let img = try Data(contentsOf:file)
        let source = PiDocumentArchive.Board(easel:board,pictures:["private-filename.png":img, "extra.png":Data("reject-private".utf8)])
        let safe = try source.prepared()
        let content = PiShareContent(title:safe.easel.title,easel:safe.easel,pictures:safe.pictures)
        let library = PiShareLibrary(folder: home.appendingPathComponent("profile-marker"))
        let note = try PiShareBook(.note("Secret note","Do not include this"))
        try library.save(note)
        var book = try PiShareBook(content)
        try book.record(try content.editing(title:"Reviewed drawing", body:""))
        book.address = owner.myAddress
        try book.queue()
        try library.save(book)
        _ = try await book.exchange(owner,send:true)
        require(CKDatabase.zones.count == 1 && CKDatabase.zones.first?.zoneName == "PiDocument_"+book.id.uuidString)
        require(CKDatabase.records.count == 2 && CKDatabase.share?.publicPermission == CKShare.Permission.none)
        let data = try Data(contentsOf:home.appendingPathComponent("remote-asset"))
        let text = String(decoding:data,as:UTF8.self)
        let r = try JSONDecoder().decode(PiShareRevision.self,from:data)
        require(r == book.current && r.content.pictures.count == 1 && r.content.pictures.values.first == img)
        for marker in ["Secret note","Do not include this","profile-marker","private-filename","extra.png","reject-private",board.id.uuidString,note.id.uuidString,"owner@invalid.test","history","Desktop"] { require(!text.contains(marker)) }
        print("PASS S17 Mock unsigned or missing account rejected. Exactly one isolated PiDocument zone, private share and reviewed revision. One approved PNG and no unrelated Note, extra picture, original filename, account, profile or history.")
        let viewerEmail = "viewer@invalid.test", editorEmail = "editor@invalid.test"
        let url = try await owner.invite(viewerEmail,role:.viewer,book:book)
        _ = try await owner.invite(editorEmail,role:.editor,book:book)
        CKContainer.user = viewerEmail
        let viewer = try await PiSharedCloud.connect()
        let panel = Panel()
        panel.link = url.absoluteString
        let reads = CKDatabase.reads
        panel.accept()
        try await panel.callback!(viewer)
        require(panel.reviewed.contains("Reviewed drawing") && panel.reviewed.contains("Viewer") && panel.reviewed.contains(CKCurrentUserDefaultName) && panel.reviewed.contains("identity"))
        require(panel.books.isEmpty && CKContainer.accepted == 0 && CKDatabase.reads == reads && panel.message == "Invitation not accepted.")
        panel.go = true
        panel.accept()
        try await panel.callback!(viewer)
        var guest = panel.books.first!
        require(guest.role == .viewer && !guest.canEdit)
        do { try guest.record(content); fatalError("viewer edit") } catch PiShareIssue.denied {}
        do { try await viewer.save(guest.id,address:guest.address!,expected:guest.head,revision:guest.current); fatalError("viewer upload") } catch PiShareIssue.denied {}
        CKContainer.user = editorEmail
        let editor = try await PiSharedCloud.connect()
        let invite = try await editor.inspect(url)
        var draft = try await editor.accept(invite)
        require(draft.role == .editor && draft.canEdit)
        // Exercise the real transport against simulated CloudKit records.
        // Reading a private share does not implicitly opt in.
        require(CKDatabase.pulses == 0)
        let instant = CKDatabase.now
        let first = try await editor.activity(draft.id, address: draft.address!, announce: true)
        require(first.document == draft.id && first.members.count == 3 && first.signals.isEmpty)
        let marker = CKDatabase.records.values.first { $0.recordType == "PiPresence" }!
        require(marker.parent?.recordID == CKDatabase.share?.rootID && marker.recordID.zoneID == CKDatabase.share?.rootID.zoneID)
        require(marker.values.count == 1 && UUID(uuidString: marker["pulse"] as! String) != nil)
        require(!marker.recordID.recordName.contains(editorEmail))
        let pulse = marker["pulse"] as! String
        _ = try await editor.activity(draft.id, address: draft.address!, announce: true)
        require(CKDatabase.pulses == 2 && CKDatabase.records.count == 3)
        require(CKDatabase.records[marker.recordID]!["pulse"] as! String != pulse)
        CKContainer.user = viewerEmail
        let seen = try await viewer.activity(guest.id, address: guest.address!, announce: false)
        require(seen.recent(at: instant).map(\.name) == [editorEmail])
        require(seen.recent(at: instant.addingTimeInterval(-1)).isEmpty)
        require(seen.recent(at: instant.addingTimeInterval(59)).count == 1)
        require(seen.recent(at: instant.addingTimeInterval(60)).isEmpty)
        do { _ = try await viewer.activity(guest.id,address:guest.address!,announce:true); fatalError("viewer heartbeat") } catch PiShareIssue.denied {}
        do { _ = try await editor.activity(draft.id,address:draft.address!,announce:true); fatalError("cross-account heartbeat") } catch PiShareIssue.denied {}
        let stored = CKDatabase.records[marker.recordID]!
        stored.lastModifiedUserRecordID = CKUserIdentity(viewerEmail).userRecordID
        require(try await viewer.activity(guest.id, address: guest.address!, announce: false).signals.isEmpty)
        stored.lastModifiedUserRecordID = CKUserIdentity(editorEmail).userRecordID
        stored.creatorUserRecordID = CKUserIdentity(viewerEmail).userRecordID
        require(try await viewer.activity(guest.id, address: guest.address!, announce: false).signals.isEmpty)
        stored.creatorUserRecordID = CKUserIdentity(editorEmail).userRecordID
        let parent = stored.parent
        stored.parent = nil
        do { _ = try await viewer.activity(guest.id,address:guest.address!,announce:false); fatalError("detached marker") } catch PiShareIssue.invalid {}
        stored.parent = parent
        require(CKDatabase.pulses == 2 && CKDatabase.revisions == 1 && CKDatabase.requests == 1)
        require(try Data(contentsOf:home.appendingPathComponent("remote-asset")) == data)
        CKContainer.user = editorEmail
        print("PASS S21 Mock CloudKit checks document hierarchy, participant authorship, timestamp, expiry, viewer restrictions, account switch and unchanged revision bytes.")
        try draft.record(try content.editing(title:"Unsent",body:""))
        try draft.queue()
        let work = PiShareLibrary(folder:home.appendingPathComponent("editor-private"))
        CKDatabase.interrupted = true
        do { _ = try await draft.exchange(editor,send:true); fatalError("interruption") } catch PiShareIssue.offline {}
        require(CKDatabase.half > 500000 && draft.pending == draft.head && CKDatabase.revisions == 1)
        try work.save(draft)
        draft = try work.list()[0]
        draft.pending = nil
        try draft.record(try content.editing(title:"Final offline version",body:""))
        try draft.queue()
        try work.save(draft)
        panel.export(draft.current.content,html:true)
        let snapshot = try Data(contentsOf:home.appendingPathComponent("Pi Easel.html"))
        let html = String(decoding:snapshot,as:UTF8.self)
        require(html.contains("Final offline version") && html.contains(img.base64EncodedString()))
        CKDatabase.interrupted = false
        CKContainer.user = CKCurrentUserDefaultName
        try await owner.revoke(editorEmail,book:book)
        require(try await owner.activity(book.id, address: owner.myAddress, announce: false).signals.isEmpty)
        let count = CKDatabase.requests
        CKContainer.user = editorEmail
        var retry = try work.list()[0]
        do { _ = try await retry.exchange(editor,send:true); fatalError("revoked replay") } catch PiShareIssue.denied {}
        require(retry.pending == nil && retry.role == .revoked && retry.head == draft.head && CKDatabase.requests == count)
        try work.save(retry)
        let isolated = try work.list()[0]
        let independent = try PiShareBook(isolated.current.content)
        require(independent.canEdit && independent.address == nil && independent.current.content.title == "Final offline version")
        panel.export(isolated.current.content,html:false)
        let json = try Data(contentsOf:home.appendingPathComponent("Pi Easel.json"))
        let archive = try JSONDecoder().decode(PiDocumentArchive.self,from:json)
        let checkBoard = try archive.easels.first!.prepared()
        require(checkBoard.easel.title == "Final offline version" && checkBoard.pictures.values.first == img)
        require(CKDatabase.revisions == 1); require(try Data(contentsOf:home.appendingPathComponent("remote-asset")) == data)
        print("PASS S20 Simulated interruption after over 500,000 bytes. Cancelled pending send, revised offline, exported HTML, reopened a queued private revision after revocation and retried. Zero additional asset requests. Editable export retained the full image and latest title.")
        CKContainer.user = CKCurrentUserDefaultName
        try await owner.stop(book)
        CKContainer.user = viewerEmail
        do { _ = try await guest.exchange(viewer,send:false); fatalError("old viewer access") } catch PiShareIssue.denied {}
        require(guest.role == .revoked && CKDatabase.share == nil)
        require(try Data(contentsOf:home.appendingPathComponent("Pi Easel.html")) == snapshot)
        print("PASS S18 Actual invitation handler reviewed owner, identity warning, title and role. Declining did not accept or read the document. Viewer edits and uploads failed. Revoked editor lost write access. Owner stopped sharing and old export remained identical.")
    }
}
