import Foundation
import CryptoKit
import Darwin

/// A viewer is a separate, explicitly published projection. It is not part of
/// a book, its history, sync, the fixed-link codec or an iCloud invitation.
/// The optional loopback reader serves these files but has no HTTP write API.
struct PiViewer {
    let directory: URL
    private let fm = FileManager.default
    private static let maximum = 512 * 1024

    enum Issue: LocalizedError {
        case unavailable, changed, damaged, forbidden, large, failed
        var errorDescription: String? {
            switch self {
            case .unavailable: return "Viewer host unavailable. Use Export to save a local copy. Existing links may work again when the host restarts."
            case .changed: return "The viewer link or host changed. Check its status and review again."
            case .damaged: return "Pi couldn’t verify the local viewer file. Check the viewer folder and its permissions."
            case .forbidden: return "Only the owner can publish a saved, conflict-free revision."
            case .large: return "This text is too large for the viewer. Use Export to save a local file."
            case .failed: return "Pi couldn’t save the viewer change. Check the link before retrying."
            }
        }
    }

    struct Publication: Codable, Equatable {
        let port: Int
        let revision: UUID
        let secret: String
        let content: PiSnapshot
    }
    struct Status: Equatable {
        let port: Int?
        let publication: Publication?
        let damaged: Bool
        var active: Bool { port != nil && publication?.port == port }
        var blocksRemoval: Bool { damaged || publication != nil }
        static let offline = Status(port: nil, publication: nil, damaged: false)
    }

    private func identifier(_ book: UUID) -> String {
        SHA256.hash(data: Data(book.uuidString.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func file(_ id: UUID) -> URL {
        directory.appendingPathComponent(identifier(id) + ".viewer")
    }

    /// The host holds service.port locked for its entire lifetime. A crashed
    /// host, a copied folder and an old port file cannot enable publishing.
    private func read(_ url: URL, checkHost: Bool = false) throws -> Data? {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw Issue.damaged
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o077 == 0,
              info.st_size > 0, info.st_size <= (checkHost ? 6 : Self.maximum) else { throw Issue.damaged }
        if checkHost {
            guard flock(fd, LOCK_SH | LOCK_NB) != 0, errno == EWOULDBLOCK else { return nil }
        }
        guard let data = try handle.read(upToCount: Self.maximum + 1), data.count == info.st_size else { throw Issue.damaged }
        return data
    }

    private func root() throws -> Int32? {
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw Issue.damaged
        }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            close(fd)
            throw Issue.damaged
        }
        return fd
    }

    func status(_ id: UUID) -> Status {
        do {
            guard let fd = try root() else { return .offline }
            defer { close(fd) }
            let marker = directory.appendingPathComponent("service.port")
            let port = (try? read(marker, checkHost: true)).flatMap {
                Int(String(decoding: $0, as: UTF8.self))
            }.flatMap { (1024...65535).contains($0) ? $0 : nil }
            let publication = try read(file(id)).map { bytes in
                let item = try JSONDecoder().decode(Publication.self, from: bytes)
                guard (1024...65535).contains(item.port), item.secret.utf8.count == 64,
                      item.secret.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { throw Issue.damaged }
                try item.content.validate()
                return item
            }
            return Status(port: port, publication: publication, damaged: false)
        } catch { return Status(port: nil, publication: nil, damaged: true) }
    }

    func excerpt(_ book: PiShareBook) throws -> PiSnapshot {
        guard book.role == .owner, book.canEdit else { throw Issue.forbidden }
        let data = book.current.content
        let text = PiSnapshot(kind: data.kind, title: data.title, text: data.summary)
        guard text.text.utf8.count <= 256 * 1024 else { throw Issue.large }
        try text.validate()
        return text
    }

    private func change(_ id: UUID, expected: Status, _ work: () throws -> Void) throws {
        guard let fd = try root() else { throw Issue.unavailable }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0, status(id) == expected else { throw Issue.changed }
        guard !expected.damaged else { throw Issue.damaged }
        try work()
    }

    func publish(_ book: PiShareBook, expected: Status, reviewed: PiSnapshot) throws {
        guard reviewed == (try excerpt(book)) else { throw Issue.changed }
        guard let port = expected.port else { throw Issue.unavailable }
        guard expected.publication == nil || expected.active else { throw Issue.changed }
        try change(book.id, expected: expected) {
            var rng = SystemRandomNumberGenerator()
            let secret = expected.publication?.secret ?? (0..<32).map { _ in
                String(format: "%02x", UInt8.random(in: .min ... .max, using: &rng))
            }.joined()
            let bytes = try JSONEncoder().encode(Publication(port: port, revision: book.head, secret: secret, content: reviewed))
            guard bytes.count <= Self.maximum else { throw Issue.large }
            let temp = directory.appendingPathComponent(UUID().uuidString + ".partial")
            let fd = open(temp.path, O_CREAT | O_EXCL | O_CLOEXEC | O_WRONLY, 0o600)
            guard fd >= 0 else { throw Issue.failed }
            defer { try? fm.removeItem(at: temp) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            do {
                try handle.write(contentsOf: bytes)
                try handle.synchronize()
                try handle.close()
            } catch { throw Issue.failed }
            guard status(book.id) == expected,
                  rename(temp.path, file(book.id).path) == 0 else { throw Issue.failed }
        }
    }

    func link(_ id: UUID, expected: Status) throws -> URL {
        guard let entry = expected.publication, expected.active else { throw Issue.unavailable }
        guard expected == status(id), let url = URL(string: "http://127.0.0.1:\(entry.port)/#\(identifier(id)).\(entry.secret)") else {
            throw Issue.changed
        }
        return url
    }

    func revoke(_ id: UUID, expected: Status) throws {
        guard expected.publication != nil else { throw Issue.changed }
        try change(id, expected: expected) {
            guard unlink(file(id).path) == 0 else { throw Issue.failed }
        }
    }
}
