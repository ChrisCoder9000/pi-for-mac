import Foundation
import CryptoKit
import CraCore

/// Only explicitly selected regular files are read. In particular a document
/// cannot direct the importer to a sibling file, a web address or an app profile.
enum PiDocumentReader {
    typealias Archive = PiDocumentArchive
    typealias Failure = Archive.Failure

    struct Batch {
        var documents = Archive()
        var portableSpaces = [Data]()
        // Source paths live only in the open review. A resumed transaction
        // does not need access to the original files.
        var revisions = [URL: Data]()
        var issues = [String]()
        // Structured outcomes stay separate from local, potentially sensitive warnings.
        var omissions = PiImportCounts(.documents)
        // Keep unavailable text visible in the preview. Index by row because two
        // conflicting snapshots can share an ID and differ in completeness.
        var notesAwaitingPictures = IndexSet()
        var missingLinks = [Int: Set<String>]()

        mutating func add(_ archive: Archive) throws {
            guard archive.piDocumentFormat == 1 else {
                omissions.record(.source, .unsupported)
                issues.append("Unsupported Pi document version.")
                return
            }
            documents.notes += archive.notes
            for board in archive.easels {
                do {
                    _ = try board.prepared()
                    let referenced = Set(board.easel.items.flatMap(Easel.files))
                    let images = board.pictures.filter { referenced.contains($0.key) }
                    omissions.record(.pictures, .exclude, board.pictures.count - images.count)
                    if images.count < board.pictures.count { issues.append(board.easel.title + " — Unreferenced attachments omitted.") }
                    documents.easels.append(Archive.Board(easel: board.easel, pictures: images))
                } catch {
                    let absent = Set(board.easel.items.flatMap(Easel.files)).subtracting(board.pictures.keys)
                    omissions.record(.easels, absent.isEmpty ? .unsupported : .unresolved)
                    omissions.record(.pictures, .unresolved, absent.count)
                    omissions.record(.pictures, .exclude, board.pictures.count)
                    let missing = absent.isEmpty ? "" : " " + absent.sorted().prefix(12).joined(separator: ", ")
                    issues.append(board.easel.title + " — " + error.localizedDescription + missing)
                }
            }
            for boost in archive.boosts {
                do { _ = try Archive.disabledAppearance(boost); documents.boosts.append(boost) }
                catch { omissions.record(.boosts, .unsupported); issues.append(boost.name + " — " + error.localizedDescription) }
            }
        }
    }

    static func unchanged(_ revisions: [URL: Data]) -> Bool {
        var remaining = Archive.maxBytes
        for (file, hash) in revisions {
            guard let data = try? Archive.bytes(file, limit: remaining),
                  Data(SHA256.hash(data: data)) == hash else { return false }
            remaining -= data.count
        }
        return true
    }

    static func read(_ files: [URL]) -> Batch {
        var batch = Batch(), remaining = Archive.maxBytes
        var pictures = [String: Data](), documents = [(URL, Data)]()
        var ambiguous = Set<String>()
        let images = ["png","jpeg","jpg","heic","webp","gif","tiff","tif"]
        guard files.count <= 2000 else { batch.omissions.record(.source, .overflow, files.count); batch.issues.append("Choose at most 2,000 files."); return batch }
        for file in files {
            do {
                let data = try Archive.bytes(file, limit: remaining)
                remaining -= data.count
                batch.revisions[file] = Data(SHA256.hash(data: data))
                if images.contains(file.pathExtension.lowercased()) {
                    let name = file.lastPathComponent
                    guard !ambiguous.contains(name) else { batch.omissions.record(.source, .unresolved); continue }
                    if let first = pictures[name], first != data {
                        pictures.removeValue(forKey: name)
                        ambiguous.insert(name)
                        batch.omissions.record(.source, .unresolved, 2)
                        batch.issues.append(name + " — Different pictures have the same name. Choose one and preview again.")
                    } else {
                        if pictures[name] != nil { batch.omissions.record(.source, .shared) }
                        pictures[name] = data
                    }
                } else { documents.append((file, data)) }
            } catch { batch.omissions.record(.source, .failed); batch.issues.append(file.lastPathComponent + " — " + error.localizedDescription) }
        }
        for (file, data) in documents {
            do {
                if ["md","markdown","txt"].contains(file.pathExtension.lowercased()) {
                    guard var text = String(data: data, encoding: .utf8), !text.contains("\0") else { throw Failure.unreadable }
                    var title = file.deletingPathExtension().lastPathComponent
                    if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
                    if file.pathExtension.lowercased() != "txt", text.hasPrefix("# "),
                       let end = text.firstIndex(where: { $0.isNewline }) {
                        title = String(text[..<end].dropFirst(2))
                        text = String(text[end...].dropFirst())
                        if text.first?.isNewline == true { text.removeFirst() }
                    }
                    batch.documents.notes.append(note(title, text))
                } else {
                    try parse(data, pictures: pictures, into: &batch)
                }
            } catch { batch.omissions.record(.source, .failed); batch.issues.append(file.lastPathComponent + " — " + error.localizedDescription) }
        }
        collectNotePictures(in: &batch, selected: pictures)
        var used = Set(batch.documents.easels.flatMap { $0.pictures.keys })
        for item in batch.documents.notes {
            if let assets = item.pictures { used.formUnion(assets.keys) }
        }
        let unused = Set(pictures.keys).subtracting(used).count
        batch.omissions.record(.source, .exclude, unused)
        if unused > 0 { batch.issues.append("\(unused) unreferenced pictures skipped.") }
        return batch
    }

    /// Match local leaf names only. A link never grants permission to read an
    /// adjacent file. The picker supplies the bytes for every available image.
    private static func collectNotePictures(in batch: inout Batch, selected: [String:Data]) {
        var budget = Archive.maxBytes
        var decoded = Set<String>()
        for index in batch.documents.notes.indices {
            var n = batch.documents.notes[index]
            let images = Archive.NotePictures(n)
            var missing = images.unsupported
            var remaining = budget
            var restored = [String:Data]()
            for name in images.required.sorted() {
                let embedded = n.pictures?[name]
                guard PiNote.imageName(name), let bytes = embedded ?? selected[name], bytes.count <= remaining else {
                    missing.insert(String(name.prefix(180)))
                    continue
                }
                if embedded != nil || !decoded.contains(name) {
                    guard (try? Archive.Board.image(bytes)) != nil else { missing.insert(name); continue }
                    if embedded == nil { decoded.insert(name) }
                }
                restored[name] = bytes
                remaining -= bytes.count
            }
            if images.invalidImage || restored.count != images.required.count {
                batch.notesAwaitingPictures.insert(index)
            }
            budget = remaining
            n.pictures = restored.isEmpty ? nil : restored
            batch.documents.notes[index] = n
            batch.omissions.record(.pictures, .unresolved, missing.union(batch.missingLinks[index] ?? []).count)
            if !missing.isEmpty {
                batch.issues.append(n.displayTitle + " — Missing or unsupported attachments (" + String(missing.count) + "): " + missing.sorted().prefix(12).joined(separator: ", "))
            }
        }
    }

    private static func note(_ title: String, _ body: String) -> PiNote {
        PiNote(id: UUID(), title: title, body: body, changed: Date(), revision: 1)
    }

    typealias Object = [String: Any]
    private static func parse(_ data: Data, pictures: [String: Data], into batch: inout Batch) throws {
        let root = try JSONSerialization.jsonObject(with: data)
        let object = root as? Object ?? [:]
        let decoder = JSONDecoder()
        if object["piSpaceFormat"] != nil {
            batch.portableSpaces.append(data)
            return
        }
        if object["piDocumentFormat"] != nil {
            let archive = try decoder.decode(Archive.self, from: data)
            try batch.add(archive)
            return
        }
        if let n = try? decoder.decode(PiNote.self, from: data) {
            batch.documents.notes.append(n)
            return
        }
        if let boosts = try? decoder.decode([Boost].self, from: data) {
            try batch.add(Archive(boosts: boosts))
            return
        }
        if let boost = try? decoder.decode(Boost.self, from: data) {
            try batch.add(Archive(boosts: [boost]))
            return
        }
        if object["items"] != nil || object["cards"] != nil {
            // JSONStore writes ISO dates, portable Swift JSON can use numbers.
            let iso = JSONDecoder()
            iso.dateDecodingStrategy = .iso8601
            let expected = ["items", "cards"].reduce(0) { $0 + ((object[$1] as? [Any])?.count ?? 0) }
            let candidates = [iso, decoder].compactMap { try? $0.decode(Easel.self, from: data) }
            guard let easel = candidates.first(where: { $0.items.count == expected }) else { throw Failure.unreadable }
            let files = Set(easel.items.flatMap(Easel.files))
            let board = Archive.Board(easel: easel, pictures: pictures.filter { files.contains($0.key) })
            try batch.add(Archive(easels: [board]))
            return
        }
        // Plain exports only. Arc's model has several representations. A
        // sidebar pointer, database or object without content is not a document.
        var records = root as? [Object] ?? []
        for field in ["notes", "easels", "boosts"] { records += object[field] as? [Object] ?? [] }
        if records.isEmpty { records = [object] }
        var folders = [String:String]()
        for folder in object["folders"] as? [Object] ?? [] {
            if let id = folder["id"] as? String, let label = folder["title"] as? String ?? folder["name"] as? String {
                folders[id] = label
            }
        }
        for var record in records {
            if record["folder"] == nil, let id = record["folderID"] as? String ?? record["folderId"] as? String {
                record["folder"] = folders[id] ?? id
            }
            do { try readRecord(record, pictures: pictures, into: &batch) }
            catch { batch.omissions.record(.documents, .unsupported); batch.issues.append((record["title"] as? String ?? "Record") + " — " + error.localizedDescription) }
        }
    }

    private static func readRecord(_ row: Object, pictures: [String: Data], into batch: inout Batch) throws {
        let title = row["title"] as? String ?? row["name"] as? String ?? ""
        if let objects = row["objects"] as? [Object] {
            var easel = Easel(title: title.isEmpty ? "Recovered Easel" : title)
            if let raw = row["easelID"] as? String ?? row["id"] as? String, let key = UUID(uuidString: raw) { easel.id = key }
            for object in objects {
                let info = object["content"] as? Object ?? object
                if (info["type"] as? String ?? info["kind"] as? String) == "webCard" {
                    let source = info["url"] as? String
                    let state = source.map(Archive.web) == true ? "Live source kept as a link." : "Live source missing."
                    batch.issues.append(easel.title + " — Flattened web capture. " + state)
                }
                if let item = legacyItem(object) { easel.items.append(item) }
                else { batch.omissions.record(.objects, .unsupported); batch.issues.append(easel.title + " — Unsupported Easel object skipped.") }
            }
            guard !easel.items.isEmpty else { throw Failure.unreadable }
            let used = Set(easel.items.flatMap(Easel.files))
            let board = Archive.Board(easel: easel, pictures: pictures.filter { used.contains($0.key) })
            try batch.add(Archive(easels: [board]))
            batch.issues.append(easel.title + " — Converted a plain Easel export. Review layout and text styling.")
        } else if let host = row["host"] as? String ?? row["domain"] as? String {
            var b = Boost(host: host, name: title.isEmpty ? "Recovered Boost" : title)
            b.enabled = false
            b.css = row["css"] as? String ?? row["customCSS"] as? String ?? ""
            b.js = row["js"] as? String ?? row["javascript"] as? String ?? row["customJS"] as? String ?? ""
            b.zapped = row["zapped"] as? [String] ?? []
            b.hue = row["hue"] as? Double ?? b.hue
            b.strength = row["strength"] as? Double ?? b.strength
            b.darkHue = row["darkHue"] as? Double ?? b.darkHue
            b.textScale = row["textScale"] as? Double ?? b.textScale
            b.textCase = (row["textCase"] as? String).flatMap(Boost.TextCase.init(rawValue:)) ?? .none
            if let font = row["font"] as? String {
                b.font = Boost.fonts.firstIndex(of: font)
                if b.font == nil { batch.issues.append(b.name + " — Unavailable font skipped.") }
            } else { b.font = row["font"] as? Int }
            b.invert = row["invert"] as? Bool ?? b.invert
            b.contrast = row["contrast"] as? Double ?? b.contrast
            b.saturation = row["saturation"] as? Double ?? b.saturation
            b.brightness = row["brightness"] as? Double ?? b.brightness
            try batch.add(Archive(boosts: [b]))
            batch.issues.append(b.name + " — Converted a plain Boost export. Unknown features were skipped.")
        } else if let text = row["markdown"] as? String ?? row["body"] as? String ?? row["text"] as? String {
            var recovered = note(title, text)
            let parts = row["folderPath"] as? [String]
            let path = parts?.joined(separator: " › ") ?? row["folderPath"] as? String
            recovered.originFolder = path ?? row["folder"] as? String ?? (row["folder"] as? Object)?["title"] as? String
            if row["html"] != nil || row["richText"] != nil || row["attributedString"] != nil {
                batch.issues.append(recovered.displayTitle + " — Only the supplied plain text or Markdown is editable. Rich formatting was not imported.")
            }
            let assets = row["attachments"] as? [Any] ?? []
            var available = [String:Data]()
            for asset in assets {
                let detail = asset as? Object
                let name = (asset as? String) ?? detail?["name"] as? String ?? detail?["file"] as? String
                guard let name, let data = pictures[name], PiNote.imageName(name) else {
                    if let name, PiNote.imageName(name) {
                        batch.notesAwaitingPictures.insert(batch.documents.notes.count)
                    }
                    if let name {
                        batch.missingLinks[batch.documents.notes.count, default: []].insert(String(name.prefix(180)))
                    } else { batch.omissions.record(.pictures, .unsupported) }
                    batch.issues.append(recovered.displayTitle + " — Missing attachment: " + (name ?? "unnamed file"))
                    continue
                }
                available[name] = data
            }
            recovered.pictures = available.isEmpty ? nil : available
            batch.documents.notes.append(recovered)
        } else {
            let item = title.isEmpty ? "Untitled" : title
            if row["easelID"] != nil || row["easelId"] != nil || row["type"] as? String == "easel" {
                batch.omissions.record(.easels, .unresolved)
                batch.issues.append(item + " — Sidebar Easel reference only. No editable canvas was supplied.")
            } else if row["noteID"] != nil || row["noteId"] != nil || row["url"] != nil || row["serviceID"] != nil || row["type"] as? String == "note" {
                batch.omissions.record(.notes, .unresolved)
                batch.issues.append(item + " — Service reference only. No readable Note body was supplied.")
            } else if row["html"] != nil || row["richText"] != nil {
                batch.omissions.record(.notes, .unsupported)
                batch.issues.append(item + " — Unsupported formatting. Supply plain text or Markdown to recover a Note.")
            } else { throw Failure.unreadable }
        }
    }

    private static func legacyItem(_ row: Object) -> Easel.Item? {
        let box = row["frame"] as? Object ?? row
        guard let x = box["x"] as? Double, let y = box["y"] as? Double,
              let width = box["width"] as? Double, let height = box["height"] as? Double else { return nil }
        let content = row["content"] as? Object ?? row
        let type = content["type"] as? String ?? content["kind"] as? String ?? ""
        let kind: Easel.Item.Kind
        switch type {
        case "text", "richText":
            guard let text = content["text"] as? String else { return nil }
            kind = .text(text, size: content["size"] as? Double ?? 18)
        case "ellipse": kind = .ellipse
        case "rectangle": kind = .rectangle
        case "image", "webCard":
            guard let name = content["file"] as? String ?? content["image"] as? String else { return nil }
            if type == "webCard", let url = content["url"] as? String, Archive.web(url) {
                let capture = Easel.Capture(url: url, title: content["title"] as? String ?? "", image: name, captured: Date())
                kind = .capture(capture)
            } else { kind = .image(file: name) }
        case "link":
            guard let url = content["url"] as? String else { return nil }
            kind = .link(.init(url: url, title: content["title"] as? String))
        default: return nil
        }
        return Easel.Item(kind: kind, frame: .init(x: x, y: y, width: width, height: height))
    }
}
