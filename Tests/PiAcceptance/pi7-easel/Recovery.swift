import Foundation
import CraCore

@main @MainActor
enum CheckRecovery {
    static func main() throws {
        let root = AppPaths.supportDir
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let fs = FileManager.default
        let profile = UUID()
        let store = PiNoteStore(root: root, profile: profile)
        let raw = root.appendingPathComponent("records.json")
        let img = root.appendingPathComponent("map π.png")
        let fake = root.appendingPathComponent("fake.png")
        try png.write(to: img)
        try Data("bad".utf8).write(to: fake)
        let link = "[文](https://local.invalid/notes?q=1#heading)"
        let body = "\(link)\n\n![π](map%20%CF%80.png)\n\n🌍\n"
        let title = "Research 🧪"
        let rows: [[String:Any]] = [
            ["title":title,"markdown":body,"folderID":"work","attachments":[["name":"map π.png"],["file":"missing.png"]]],
            ["title":title,"body":"שלום\n![x](../map.png)","folderPath":["Personal","Δ"],"richText":true,"attachments":["fake.png"]],
            ["title":"ref","serviceID":"remote-only"],
            ["title":"rich","html":"<p>Text</p>"],
            ["title":"unknown","futureVersion":2]
        ]
        let id = UUID()
        func object(_ type: String, _ detail: [String:Any]) -> [String:Any] {
            var obj = detail
            obj["type"] = type
            return ["x":4,"y":38,"width":260,"height":120,"content":obj]
        }
        let url = "https://local.invalid/post"
        let objects = [object("text",["text":"🌍"]),object("link",["url":url]),
                       object("webCard", ["file":"map π.png","url":url]),
                       object("webCard", ["file":"map π.png"])]
        let easels: [[String:Any]] = [
            ["easelID":id.uuidString,"title":"Restored","objects":objects],
            ["easelID":UUID().uuidString,"title":"Empty reference"],
            ["title":"Missing","objects":[object("image",["file":"lost.png"])]]
        ]
        let payload: [String:Any] = ["folders":[["id":"work","name":"Travel"]],"notes":rows,"easels":easels]
        try JSONSerialization.data(withJSONObject:payload).write(to:raw)
        // Unselected sibling files never become attachments.
        let first = PiDocumentReader.read([raw])
        precondition(first.documents.easels.isEmpty && first.documents.notes.count == 2 &&
                     first.documents.notes.allSatisfy { $0.pictures == nil })
        let source = try Data(contentsOf: raw)
        let batch = PiDocumentReader.read([raw, img, fake])
        let warning = batch.issues.joined(separator:"\n")
        for marker in ["missing.png","Service reference only","Unsupported formatting","Rich formatting",
                       "fake.png","../map.png","Sidebar Easel reference only","lost.png","Live source missing","Live source kept as a link"] {
            precondition(warning.contains(marker), marker + "\n" + warning)
        }
        let notes = batch.documents.notes
        precondition(notes.count == 2 && notes.allSatisfy { $0.title == title })
        precondition(notes[0].originFolder == "Travel" && notes[1].originFolder == "Personal › Δ")
        precondition(notes[0].pictures == ["map π.png":png] && notes[1].pictures == nil)
        precondition(!fs.fileExists(atPath: store.folder.path))
        let copy = try notes.map { try store.create(title:$0.title, body:$0.body, originFolder:$0.originFolder, pictures:$0.pictures) }
        let reopened = PiNoteStore(root:root, profile:profile)
        let index = try reopened.index()
        precondition(index.entries.count == 2 && copy[0].id != copy[1].id)
        for n in copy {
            let item = try reopened.load(n.id).note
            precondition(n == item)
        }
        print("PASS M29 • Duplicate Unicode titles, Markdown links, folder ID and path restored. Missing, invalid and unselected pictures, unsafe paths, rich-only records and service pointers reported separately.")
        for group in [[copy[0]], copy] {
            let url = try store.exportAll(group, into:root)
            let paths = fs.enumerator(at:url,includingPropertiesForKeys:nil)!.allObjects.compactMap { $0 as? URL }
            let links = paths.filter { $0.pathExtension == "md" }
            let pictures = paths.filter { $0.pathExtension == "png" }
            precondition(links.count == group.count && pictures.count == 1)
            let roundTrip = PiDocumentReader.read(links + pictures)
            let originals = try links.map { try Data(contentsOf:$0) }
            precondition(group.allSatisfy { originals.contains($0.markdown) })
            let same = roundTrip.documents.notes.first { $0.body == body }
            precondition(same?.pictures == ["map π.png":png] && same?.title == title)
        }
        let backup = root.appendingPathComponent("backup.json")
        try PiDocumentArchive(notes:copy).encoded().write(to:backup)
        precondition(PiDocumentReader.read([backup]).documents.notes == copy)
        let edited = try reopened.save(copy[0], title:"Edited",body:"edited")
        try Data("broken".utf8).write(to:store.folder.appendingPathComponent(edited.id.uuidString + ".json"))
        let rescued = try reopened.load(edited.id)
        let other = try reopened.load(copy[1].id)
        precondition(rescued.recovered && rescued.note == copy[0] && other.note == copy[1])
        print("PASS C04 • Single and batch Markdown plus original image bytes, portable JSON, exact folder labels and prior-revision recovery alongside a same-title Note.")
        precondition(batch.documents.easels.count == 1, warning)
        let original = batch.documents.easels[0]
        precondition(original.easel.id == id && original.easel.items.count == 4 && original.pictures.count == 1)
        precondition(original.recoverySummary.contains("1 without live geometry"))
        try fs.createDirectory(at:EaselFiles.folder, withIntermediateDirectories:true)
        try PiDocumentRecovery.saveBoard(original, keepingIdentity:true)
        let dest = EaselFiles.store(id).url
        let saved = try Data(contentsOf:dest)
        let savedBoard = try JSONDecoder().decode(Easel.self,from:saved)
        precondition(savedBoard.id == id && savedBoard.items.map(\.frame) == original.easel.items.map(\.frame))
        guard case .link(let link) = savedBoard.items[1].kind,
              case .capture(let capture) = savedBoard.items[2].kind,
              case .image = savedBoard.items[3].kind else { fatalError("Card order") }
        precondition(capture.live == false && capture.url == url && link.url == url)
        let actual = try PiDocumentArchive.Board.read(savedBoard,folder:EaselFiles.folder)
        precondition(actual.pictures.values.first == png)
        do { try PiDocumentRecovery.saveBoard(original, keepingIdentity:true); fatalError("Replaced board") }
        catch PiDocumentArchive.Failure.save {}
        let after = try Data(contentsOf:dest)
        let unchanged = try Data(contentsOf:raw)
        precondition(after == saved && source == unchanged)
        print("PASS M30 • Sidebar reference and missing asset excluded. Original ID reconnected once. Second restore refused. Layout, links, flattened cards, immutable source and image bytes reopened offline.")
    }
}
