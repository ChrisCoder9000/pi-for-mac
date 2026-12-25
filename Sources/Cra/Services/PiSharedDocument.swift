import Foundation
import CraCore

enum PiShareIssue: LocalizedError {
    case unavailable, denied, changed, invalid, busy, duplicate, limit, offline
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Private sharing needs a signed Pi build with CloudKit and an available Apple Account. Local history and export still work."
        case .denied: return "Access ended or the Apple Account changed. Your unsent copy stays on this Mac."
        case .changed: return "The other copy changed. Refresh and review both versions before sending."
        case .invalid: return "This document cannot be used safely. Choose a valid Pi copy."
        case .busy: return "Finish or cancel the pending change before editing."
        case .duplicate: return "This document is already in your library."
        case .limit: return "This copy exceeds the size or history limit. Export the version you want to keep."
        case .offline: return "CloudKit could not complete this action. Nothing will retry automatically."
        }
    }
}

enum PiShareRole: String, Codable {
    case owner = "Owner", viewer = "Viewer", editor = "Editor", revoked = "Access ended"
    var writes: Bool { self == .owner || self == .editor }
}

/// A text excerpt, deliberately separate from the archive and invitation
/// formats. The URL fragment is the entire payload. No server lookup, profile
/// identifiers, authors, file data, active embeds or revision IDs.
struct PiSnapshot: Codable, Equatable {
    static let prefix = "https://pi-browser.chrisss.me/view/#v1="
    static let maxBytes = 8192
    let kind: String
    let title: String
    let text: String

    enum Issue: LocalizedError {
        case invalid, unsafe, large
        var errorDescription: String? {
            switch self {
            case .invalid: return "Check the snapshot link and title. Pi needs a complete, supported text snapshot."
            case .unsafe: return "Remove local addresses, embedded credentials and private file paths from the excerpt."
            case .large: return "This excerpt is too long for a link. Shorten it or save it as an HTML file."
            }
        }
    }

    var hasSensitiveText: Bool {
        (title + "\n" + text).range(of: #"(?i)[?#]|@|\b(token|secret|password|invite|api[_-]?key)\b"#,
                                   options: .regularExpression) != nil
    }

    private func validate() throws {
        guard ["Note", "Easel"].contains(kind), title.utf8.count <= 1024,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !title.contains(where: \.isNewline) else { throw Issue.invalid }
        let string = title + "\n" + text
        let blocked = #"(?i)\b(?:file|data|javascript|blob|smb|ftp):|(?:^|[\s("'<])(?:~/|/(?:Users|Volumes|private|var|etc|tmp)/)|(?://|\\\\)[^\s/?#]*@|\b(?:localhost|127\.\d+\.\d+\.\d+|0\.0\.0\.0|10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|172\.(?:1[6-9]|2\d|3[01])\.\d+\.\d+)\b|\[::1\]"#
        for candidate in [string, string.removingPercentEncoding ?? string] {
            guard candidate.range(of: blocked, options: .regularExpression) == nil else { throw Issue.unsafe }
        }
    }

    func link() throws -> String {
        guard text.utf8.count <= Self.maxBytes else { throw Issue.large }
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let payload = try encoder.encode(self).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let url = Self.prefix + payload
        guard url.utf8.count <= Self.maxBytes else { throw Issue.large }
        return url
    }

    static func read(_ link: String) throws -> Self {
        guard link.utf8.count <= maxBytes, link.hasPrefix(prefix) else { throw Issue.invalid }
        let payload = String(link.dropFirst(prefix.count))
        guard payload.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else { throw Issue.invalid }
        let padded = payload.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            + String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: padded),
              let fields = try? JSONDecoder().decode([String: String].self, from: data), fields.count == 3,
              let value = try? JSONDecoder().decode(Self.self, from: data) else { throw Issue.invalid }
        try value.validate()
        return value
    }
}

/// The only record content eligible for upload. No Space, profile, history,
/// Apple Account information, source file path or other documents.
struct PiShareContent: Codable, Equatable {
    struct Line: Codable, Equatable, Identifiable {
        var id = UUID()
        var text: String
    }
    var title: String
    var lines: [Line]?
    var easel: Easel?
    var pictures: [String: Data] = [:]
    var kind: String { easel == nil ? "Note" : "Easel" }
    var body: String { (lines ?? []).map(\.text).joined(separator: "\n") }
    var summary: String {
        guard let board = easel else { return body }
        return board.items.enumerated().map { n, card in
            let label: String
            switch card.kind {
            case .text(let text, _): label = text
            case .link(let link): label = [link.title, link.url, link.summary].compactMap { $0 }.joined(separator: " · ")
            case .capture(let capture): label = "Capture · " + capture.url
            case .image: label = "Image"
            case .freehand: label = "Drawing"
            case .arrow: label = "Arrow"
            case .ellipse: label = "Ellipse"
            case .rectangle: label = "Rectangle"
            }
            return "\(n + 1). \(label)"
        }.joined(separator: "\n")
    }

    static func note(_ title: String, _ body: String) -> Self {
        Self(title: title, lines: body.components(separatedBy: "\n").map { Line(text: $0) })
    }

    func editing(title: String, body: String) throws -> Self {
        var value = self
        value.title = title
        if let original = lines {
            let text = body.components(separatedBy: "\n")
            // Match unchanged ranges, then reuse IDs for replacements between
            // them. New paragraphs get new IDs, even when inserted in the middle.
            var result = text.map { Line(text: $0) }
            let old = original.map(\.text)
            if old.count == text.count {
                for index in text.indices { result[index].id = original[index].id }
            } else {
                // Keep the diff bounded for large notes.
                guard old.count <= 12000, text.count <= 12000 else { throw PiShareIssue.limit }
                var prefix = 0, suffix = 0
                let overlap = min(text.count, old.count)
                while prefix < overlap && text[prefix] == old[prefix] { prefix += 1 }
                while prefix + suffix < overlap && text[text.count - suffix - 1] == old[old.count - suffix - 1] {
                    suffix += 1
                }
                for index in 0..<prefix { result[index].id = original[index].id }
                for index in 0..<suffix { result[text.count - index - 1].id = original[old.count - index - 1].id }
                let range = prefix..<(old.count - suffix)
                let newRange = prefix..<(text.count - suffix)
                if range.count * newRange.count <= 250_000 {
                    let change = text[newRange].difference(from: old[range])
                    let removed = Set(change.removals.compactMap { if case let .remove(i, _, _) = $0 { return i + prefix }; return nil })
                    let added = Set(change.insertions.compactMap { if case let .insert(i, _, _) = $0 { return i + prefix }; return nil })
                    let oldIDs = range.filter { !removed.contains($0) }
                    let newIDs = newRange.filter { !added.contains($0) }
                    var i = prefix, j = prefix
                    for (left, right) in zip(oldIDs + [range.upperBound], newIDs + [newRange.upperBound]) {
                        for (x, y) in zip(i..<left, j..<right) { result[y].id = original[x].id }
                        if right < newRange.upperBound { result[right].id = original[left].id }
                        i = left + 1
                        j = right + 1
                    }
                }
            }
            value.lines = result
        } else { value.easel?.title = title }
        try value.validate()
        return value
    }

    func validate() throws {
        guard title.utf8.count <= 1024, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (lines == nil) != (easel == nil) else { throw PiShareIssue.invalid }
        if let lines {
            guard pictures.isEmpty, !lines.isEmpty, lines.count <= 12000,
                  Set(lines.map(\.id)).count == lines.count else { throw PiShareIssue.invalid }
        }
        if let board = easel {
            guard title == board.title, board.items.count <= 1200, Set(board.items.map(\.id)).count == board.items.count,
                  pictures.count <= 100, Set(board.items.flatMap(Easel.files)) == Set(pictures.keys) else { throw PiShareIssue.invalid }
            let copy = PiDocumentArchive.Board(easel: board, pictures: pictures)
            _ = try copy.prepared()
        }
        guard try JSONEncoder().encode(self).count <= 4_000_000 else { throw PiShareIssue.limit }
    }

    /// Accept only unambiguous three-way merges. Symmetric Easel merges must
    /// agree, including card order and edits to a single card.
    static func merge(base: Self, local: Self, remote: Self) -> Self? {
        if local == base { return remote }
        if remote == base || local == remote { return local }
        var result = local
        if local.title == base.title { result.title = remote.title }
        else if remote.title != base.title && remote.title != local.title { return nil }
        if let b = base.lines, let l = local.lines, let r = remote.lines {
            if l == b { result.lines = r }
            else if r != b && l != r {
                // Align by identity rather than index. Unrelated insertions,
                // deletions and edits can be replayed independently. Edits to
                // deleted paragraphs and ambiguous ordering require review.
                let ids = Set(b.map(\.id))
                guard ids.count == b.count else { return nil }
                func aligned(_ lines: [Line]) -> ([UUID: Line], [UUID?: [Line]])? {
                    let seen = Set(lines.map(\.id))
                    guard seen.count == lines.count,
                          lines.filter({ ids.contains($0.id) }).map(\.id) == b.filter({ seen.contains($0.id) }).map(\.id)
                    else { return nil }
                    var values = [UUID: Line](), gaps = [UUID?: [Line]]()
                    var anchor: UUID?
                    for line in lines {
                        if ids.contains(line.id) { values[line.id] = line; anchor = line.id }
                        else { gaps[anchor, default: []].append(line) }
                    }
                    return (values, gaps)
                }
                guard let (left, lhs) = aligned(l), let (right, rhs) = aligned(r) else { return nil }
                func additions(_ id: UUID?) -> [Line]? {
                    if let a = lhs[id], let other = rhs[id], a != other { return nil }
                    return lhs[id] ?? rhs[id] ?? []
                }
                guard var merged = additions(nil) else { return nil }
                for line in b {
                    let x = left[line.id], y = right[line.id]
                    if x == line || x == y { if let y { merged.append(y) } }
                    else if y == line { if let x { merged.append(x) } }
                    else { return nil }
                    guard let inserted = additions(line.id) else { return nil }
                    merged.append(contentsOf: inserted)
                }
                result.lines = merged
            }
        } else if let b = base.easel, let l = local.easel, let r = remote.easel {
            guard b.id == l.id, b.id == r.id,
                  let merged = Easel.merge(base: b, local: l, remote: r),
                  merged == Easel.merge(base: b, local: r, remote: l) else { return nil }
            let left = Dictionary(uniqueKeysWithValues: l.items.map { ($0.id, $0) })
            let right = Dictionary(uniqueKeysWithValues: r.items.map { ($0.id, $0) })
            for card in b.items where left[card.id] != card && right[card.id] != card {
                if left[card.id] != right[card.id] { return nil }
            }
            result.easel = merged
            if local.pictures == base.pictures { result.pictures = remote.pictures }
            else if remote.pictures != base.pictures && remote.pictures != local.pictures { return nil }
        } else { return nil }
        guard (try? result.validate()) != nil else { return nil }
        return result
    }
}

struct PiShareRevision: Codable, Identifiable, Equatable {
    let id: UUID
    let parent: UUID?
    let date: Date
    let content: PiShareContent
    init(_ content: PiShareContent, parent: UUID? = nil) {
        id = UUID()
        self.parent = parent
        date = Date()
        self.content = content
    }
}

struct PiShareAddress: Codable, Equatable {
    let owner: String
    let account: String
    let participant: Bool
}

struct PiRemoteCopy {
    var revision: PiShareRevision
    var role: PiShareRole
    var members: [String]
    // Supplied by the transport, never by the sender’s editable document.
    var author: String = "Shared copy"
}

@MainActor protocol PiSharingTransport {
    func fetch(_ id: UUID, address: PiShareAddress) async throws -> PiRemoteCopy
    func save(_ id: UUID, address: PiShareAddress, expected: UUID?, revision: PiShareRevision) async throws
}

struct PiShareBook: Codable, Identifiable {
    let id: UUID
    var history: [PiShareRevision]
    var head: UUID
    var remote: UUID?
    var pending: UUID?
    var conflict: UUID?
    var address: PiShareAddress?
    var role: PiShareRole = .owner
    var authors: [UUID: String] = [:]
    var current: PiShareRevision { history.first { $0.id == head }! }
    var canEdit: Bool { role.writes && pending == nil && conflict == nil }

    init(_ content: PiShareContent) throws {
        try content.validate()
        let revision = PiShareRevision(content)
        id = UUID()
        history = [revision]
        head = revision.id
        authors[head] = "This Mac"
    }

    init(id: UUID, address: PiShareAddress, copy: PiRemoteCopy) throws {
        try copy.revision.content.validate()
        self.id = id
        self.address = address
        history = [copy.revision]
        head = copy.revision.id
        remote = head
        role = copy.role
        authors[head] = copy.author
    }

    mutating func record(_ content: PiShareContent, label: String = "This Mac") throws {
        guard role.writes else { throw PiShareIssue.denied }
        guard canEdit else { throw PiShareIssue.busy }
        try content.validate()
        guard content.kind == current.content.kind else { throw PiShareIssue.invalid }
        let revision = PiShareRevision(content, parent: head)
        history.append(revision)
        head = revision.id
        authors[head] = label
    }

    mutating func queue() throws {
        guard role.writes else { throw PiShareIssue.denied }
        guard canEdit, head != remote else { throw PiShareIssue.busy }
        pending = head
    }

    mutating func resolve(useRemote: Bool) throws {
        guard role.writes, let conflict, conflict == remote else { throw PiShareIssue.denied }
        let local = current.content
        self.conflict = nil
        head = conflict
        if !useRemote { try record(local, label: "Kept local edit") }
    }

    private mutating func observe(_ copy: PiRemoteCopy) throws {
        guard copy.role != .revoked else { throw PiShareIssue.denied }
        let incoming = copy.revision
        try incoming.content.validate()
        guard incoming.content.kind == current.content.kind else { throw PiShareIssue.invalid }
        role = copy.role
        if !role.writes { pending = nil }
        if let known = history.first(where: { $0.id == incoming.id }) {
            guard known == incoming else { throw PiShareIssue.changed }
            if remote == incoming.id { return }
            if head != incoming.id { throw PiShareIssue.changed }
        } else {
            history.append(incoming)
            authors[incoming.id] = copy.author
        }
        let base = history.first { $0.id == remote }
        remote = incoming.id
        pending = nil
        if head == incoming.id || head == base?.id { head = incoming.id; conflict = nil; return }
        guard role.writes, conflict == nil, let base, incoming.parent == base.id,
              let merged = PiShareContent.merge(base: base.content, local: current.content, remote: incoming.content) else {
            conflict = incoming.id
            return
        }
        head = incoming.id
        if merged != incoming.content { try record(merged, label: "Combined edits") }
    }

    /// Called only from explicit Refresh or Send. A queue is data, never a timer.
    /// A freshly merged revision always needs a new review.
    @MainActor mutating func exchange(_ transport: any PiSharingTransport, send: Bool) async throws -> [String] {
        guard let address else { throw PiShareIssue.unavailable }
        do {
            let reviewed = pending
            var members: [String] = []
            if remote != nil || address.participant {
                let latest = try await transport.fetch(id, address: address)
                members = latest.members
                try observe(latest)
            }
            if send, let reviewed, pending == reviewed, head == reviewed {
                guard role.writes else { throw PiShareIssue.denied }
                try await transport.save(id, address: address, expected: remote, revision: current)
                remote = head
                pending = nil
            }
            return members
        } catch PiShareIssue.denied {
            role = .revoked
            pending = nil
            throw PiShareIssue.denied
        }
    }
}

struct PiShareLibrary {
    let folder: URL
    private var fm: FileManager { .default }
    private func prepare() throws {
        guard folder.isFileURL, (try? fm.destinationOfSymbolicLink(atPath: folder.path)) == nil else { throw PiShareIssue.invalid }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    private func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".json") }
    private func check(_ book: PiShareBook) throws {
        let ids = Set(book.history.map(\.id))
        guard ids.count == book.history.count, ids.contains(book.head), Set(book.authors.keys).isSubset(of: ids),
              book.pending == nil || book.pending == book.head,
              book.remote.map(ids.contains) ?? true, book.conflict == nil || book.conflict == book.remote,
              book.history.count <= 256 else { throw PiShareIssue.invalid }
    }
    func save(_ book: PiShareBook) throws {
        try prepare()
        try check(book)
        let data = try JSONEncoder().encode(book)
        guard data.count <= 32_000_000 else { throw PiShareIssue.limit }
        let target = file(book.id)
        try data.write(to: target, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }
    func list() throws -> [PiShareBook] {
        try prepare()
        var books: [PiShareBook] = []
        for url in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where url.pathExtension == "json" {
            let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard info.isSymbolicLink != true, info.isRegularFile == true, (info.fileSize ?? Int.max) <= 32_000_000 else { throw PiShareIssue.invalid }
            let book = try JSONDecoder().decode(PiShareBook.self, from: Data(contentsOf: url))
            guard url.lastPathComponent == file(book.id).lastPathComponent else { throw PiShareIssue.invalid }
            try check(book)
            for version in book.history { try version.content.validate() }
            books.append(book)
        }
        return books.sorted { $0.current.date > $1.current.date }
    }
    func remove(_ id: UUID) throws { try prepare(); try fm.removeItem(at: file(id)) }
}

extension PiShareContent {
    /// A static viewer. No script, remote font, live page, active link, or ID.
    func html() throws -> Data {
        try validate()
        func escape(_ value: String) -> String {
            value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        var result = """
        <!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
        <title>\(escape(title))</title><style>body{font:18px/1.6 system-ui;margin:4em auto;max-width:48rem;padding:0 2em;color:#202239}
        small{color:#565aa4}pre{white-space:pre-wrap;overflow-wrap:anywhere;font:inherit}img{max-width:100%}</style>
        <body><small>π · \(kind) snapshot</small><h1>\(escape(title))</h1><pre>\(escape(summary))</pre>
        """
        for key in pictures.keys.sorted() {
            if let data = pictures[key] {
                let suffix = try PiDocumentArchive.Board.image(data).suffix
                let mime = suffix == "jpg" ? "image/jpeg" : "image/" + suffix
                result += "<img alt=\"Attached image\" src=\"data:\(mime);base64,\(data.base64EncodedString())\">"
            }
        }
        return Data((result + "</body></html>").utf8)
    }
}
