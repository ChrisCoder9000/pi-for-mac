import Foundation
import CryptoKit

/// A note is a UTF-8 Markdown document. Both its identity and its file name
/// are independent of its title. The profile folder is never taken from a URL.
struct PiNote: Codable, Equatable {
    let id: UUID
    var title: String
    var body: String
    var changed: Date
    var revision: Int
    /// The original folder is display metadata. It never becomes a local path.
    var originFolder: String? = nil
    var pictures: [String: Data]? = nil

    static func imageName(_ name: String) -> Bool {
        guard !name.isEmpty, !name.hasPrefix("."), name.utf8.count <= 200,
              name.rangeOfCharacter(from: .controlCharacters) == nil,
              !name.contains("/"), !name.contains("\\"), !name.contains(":") else { return false }
        return ["png","jpg","jpeg","heic","webp","gif","tiff","tif"].contains((name as NSString).pathExtension.lowercased())
    }
    static let libraryURL = "pinote:///library"
    var url: String { "pinote:///" + id.uuidString.lowercased() }
    var displayTitle: String {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Untitled Note" : cleaned
    }

    static func id(at url: String) -> UUID? {
        // Keeping IDs in the path gives a note no hostname for favicon or DNS lookups.
        guard url.lowercased().hasPrefix("pinote:///") else { return nil }
        return UUID(uuidString: String(url.dropFirst("pinote:///".count)))
    }

    /// The one heading added on export is stripped on reimport. Body bytes,
    /// including any other Markdown headings and trailing newlines, survive.
    var markdown: Data { Data(("# " + displayTitle + "\n\n" + body).utf8) }
    var suggestedName: String {
        let safe = displayTitle.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
            .joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return String((safe.isEmpty ? "Note" : safe).prefix(40)) + ".md"
    }
}

struct PiNoteStore {
    enum Failure: LocalizedError {
        case unreadable, invalidText, unsupported, conflict, tooLarge, badLocation
        var errorDescription: String? {
            switch self {
            case .unreadable: return "This note is missing or damaged in the current profile."
            case .invalidText: return "The selected file contains invalid UTF-8 text."
            case .unsupported: return "Choose a plain text or Markdown file."
            case .conflict: return "Another editor saved a change. Save these edits as a separate copy."
            case .tooLarge: return "Import a text file smaller than 8 MB."
            case .badLocation: return "The Notes location must be a local folder."
            }
        }
    }

    struct Load {
        let note: PiNote
        let recovered: Bool
    }

    struct Index {
        var entries: [PiNote] = []
        var damaged = 0
        var recovered = 0
    }

    let folder: URL
    private let files = FileManager.default

    init(root: URL, profile: UUID?) {
        folder = root.appendingPathComponent("Notes", isDirectory: true)
            .appendingPathComponent(profile?.uuidString ?? "Default", isDirectory: true)
    }

    private func prepare() throws {
        for location in [folder.deletingLastPathComponent(), folder] {
            guard location.isFileURL, (try? files.destinationOfSymbolicLink(atPath: location.path)) == nil
            else { throw Failure.badLocation }
            var isDirectory: ObjCBool = false
            if files.fileExists(atPath: location.path, isDirectory: &isDirectory) {
                guard isDirectory.boolValue else { throw Failure.badLocation }
            } else {
                try files.createDirectory(at: location, withIntermediateDirectories: false,
                                          attributes: [.posixPermissions: 0o700])
            }
        }
    }

    private func url(_ id: UUID, backup: Bool = false) -> URL {
        folder.appendingPathComponent(id.uuidString + (backup ? ".json.bak" : ".json"))
    }

    private func decode(_ file: URL, id: UUID) throws -> PiNote {
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Failure.unreadable }
        let note = try JSONDecoder().decode(PiNote.self, from: Data(contentsOf: file))
        guard note.id == id else { throw Failure.unreadable }
        return note
    }

    func load(_ id: UUID) throws -> Load {
        try prepare()
        if let n = try? decode(url(id), id: id) { return Load(note: n, recovered: false) }
        if let n = try? decode(url(id, backup: true), id: id) { return Load(note: n, recovered: true) }
        throw Failure.unreadable
    }

    func index() throws -> Index {
        try prepare()
        let names = try files.contentsOfDirectory(atPath: folder.path)
        let ids = Set(names.compactMap { name -> UUID? in
            guard name.hasSuffix(".json") || name.hasSuffix(".json.bak") else { return nil }
            return UUID(uuidString: String(name.prefix(36)))
        })
        var index = Index()
        for id in ids {
            if let result = try? load(id) {
                index.entries.append(result.note)
                if result.recovered { index.recovered += 1 }
            } else {
                index.damaged += 1
            }
        }
        index.entries.sort {
            $0.changed == $1.changed ? $0.id.uuidString < $1.id.uuidString : $0.changed > $1.changed
        }
        return index
    }

    private func write(_ data: Data, to file: URL) throws {
        try data.write(to: file, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Writes occur on one actor in the app. A stale second view may never
    /// overwrite a more recent edit, even when both tabs are closing together.
    func create(title: String = "", body: String = "", originFolder: String? = nil,
                pictures: [String:Data]? = nil) throws -> PiNote {
        try prepare()
        guard pictures?.keys.allSatisfy(PiNote.imageName) != false else { throw Failure.badLocation }
        let note = PiNote(id: UUID(), title: title, body: body, changed: Date(), revision: 1,
                          originFolder: originFolder, pictures: pictures)
        let data = try JSONEncoder().encode(note)
        try write(data, to: url(note.id))
        return note
    }

    /// The archive record, including its original ID and images, names one local
    /// copy per destination. A retry resolves to that copy even after local edits.
    /// No source-controlled path or extra receipt is needed.
    func reviewedCopyID(_ source: PiNote) throws -> UUID? {
        // A counts-only review must not create even an empty Notes folder.
        for location in [folder.deletingLastPathComponent(), folder] {
            guard location.isFileURL, (try? files.destinationOfSymbolicLink(atPath: location.path)) == nil
            else { throw Failure.badLocation }
        }
        guard source.pictures?.keys.allSatisfy(PiNote.imageName) != false else { throw Failure.badLocation }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var b = Array(SHA256.hash(data: try encoder.encode(source)).prefix(16))
        b[6] = (b[6] & 0x0F) | 0x80
        b[8] = (b[8] & 0x3F) | 0x80
        let id = UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                            b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
        if files.fileExists(atPath: url(id).path) || files.fileExists(atPath: url(id, backup: true).path) {
            if (try? decode(url(id), id: id)) == nil { _ = try decode(url(id, backup: true), id: id) }
            return nil
        }
        return id
    }

    func prepareCopy(_ source: PiNote) throws -> PiNote? {
        try prepare()
        guard let id = try reviewedCopyID(source) else { return nil }
        return PiNote(id: id, title: source.title, body: source.body, changed: Date(), revision: 1,
                          originFolder: source.originFolder, pictures: source.pictures)
    }

    /// The prepared identity and timestamp survive a crash. Never own a Note
    /// that was already on disk when the user confirmed the restore.
    func recoveryFile(_ id: UUID) throws -> URL {
        try prepare()
        return url(id)
    }

    func recoverCopy(_ source: PiNote) throws -> Bool {
        guard let note = try prepareCopy(source) else { return false }
        try write(try JSONEncoder().encode(note), to: url(note.id))
        return true
    }

    func save(_ original: PiNote, title: String, body: String) throws -> PiNote {
        let onDisk = try load(original.id)
        guard onDisk.note == original else { throw Failure.conflict }
        if !onDisk.recovered && original.title == title && original.body == body { return original }
        var edited = original
        edited.title = title
        edited.body = body
        edited.revision += 1
        edited.changed = Date()
        let data = try JSONEncoder().encode(edited)
        if !onDisk.recovered {
            try write(try JSONEncoder().encode(original), to: url(original.id, backup: true))
        }
        try write(data, to: url(original.id))
        return edited
    }

    struct Draft {
        let title: String
        let body: String
    }

    /// Reading the import preview has no side effects on the Notes folder.
    func previewImport(from file: URL) throws -> Draft {
        let ext = file.pathExtension.lowercased()
        guard file.isFileURL, ["markdown", "md", "txt"].contains(ext) else { throw Failure.unsupported }
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Failure.unsupported }
        guard let size = info.fileSize, size < 8 * 1024 * 1024 else { throw Failure.tooLarge }
        let bytes = try Data(contentsOf: file)
        guard var text = String(data: bytes, encoding: .utf8), !text.contains("\0") else { throw Failure.invalidText }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var title = file.deletingPathExtension().lastPathComponent
        if ext != "txt", text.hasPrefix("# "), let end = text.firstIndex(where: { $0.isNewline }) {
            title = String(text[..<end].dropFirst(2))
            text = String(text[end...].dropFirst())
            if text.first?.isNewline == true { text.removeFirst() }
        }
        return Draft(title: title, body: text)
    }

    func importText(from file: URL) throws -> PiNote {
        let draft = try previewImport(from: file)
        return try create(title: draft.title, body: draft.body)
    }

    /// Each export goes to a new folder. Stable IDs disambiguate equal titles.
    func exportAll(_ entries: [PiNote], into destination: URL) throws -> URL {
        guard destination.isFileURL else { throw Failure.badLocation }
        let target = destination.appendingPathComponent("Pi Notes " + UUID().uuidString.prefix(8), isDirectory: true)
        try files.createDirectory(at: target, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            for item in entries {
                let stem = String(item.suggestedName.dropLast(3).unicodeScalars.prefix(32))
                let name = stem + " • " + item.id.uuidString
                var directory = target
                if let pictures = item.pictures, !pictures.isEmpty {
                    directory = target.appendingPathComponent(name, isDirectory: true)
                    try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                    for (file, data) in pictures {
                        guard PiNote.imageName(file) else { throw Failure.badLocation }
                        try data.write(to: directory.appendingPathComponent(file), options: .withoutOverwriting)
                    }
                }
                try item.markdown.write(to: directory.appendingPathComponent(name + ".md"), options: .withoutOverwriting)
            }
        } catch {
            try? files.removeItem(at: target)
            throw error
        }
        return target
    }
}
