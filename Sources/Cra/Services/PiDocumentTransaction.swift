import Foundation
import CryptoKit
import CraCore

/// A user-approved, local restore. Paths are derived from Pi's profile and
/// generated IDs, never from a path in the archive. Keep the immutable plan
/// until the user either accepts the copies or undoes them. Renaming that
/// plan records progress even if the app stops halfway through undo.
@MainActor
struct PiDocumentTransaction {
    enum Phase: String, CaseIterable { case pending, complete, undoing, keeping }
    struct Checkpoint: Equatable {
        let phase: Phase
        let id: UUID
        let count: Int
    }
    func checkpoint() throws -> Checkpoint? {
        guard let phase else { return nil }
        let plan = try read(phase)
        return Checkpoint(phase: phase, id: plan.id, count: plan.count)
    }
    enum Failure: LocalizedError {
        case busy, space, conflict, damaged, profile, missing
        var errorDescription: String? {
            switch self {
            case .busy: return "Finish or undo the previous restore first."
            case .space: return "Free some space for the local recovery copy, then try again."
            case .conflict: return "A restored item changed or is open. Close it and retry, or undo the unchanged copies."
            case .damaged: return "Pi could not verify the local recovery copy. Your documents are still in place."
            case .profile: return "Choose an existing profile for each Boost."
            case .missing: return "This restore has already been resolved. Reopen Document Recovery."
            }
        }
    }

    struct Appearance: Codable {
        let profile: UUID?
        let boost: Boost
    }
    struct Plan: Codable {
        var id = UUID()
        let owner: UUID?
        var spaces = [PiDocumentArchive.Space]()
        var notes = [PiNote]()
        var boards = [PiDocumentArchive.Board]()
        var appearances = [Appearance]()
        var reconnect = Set<UUID>()
        var count: Int { notes.count + boards.count + appearances.count + spaces.count }
    }

    let owner: UUID?
    var sidebar: SidebarStore?
    private let fm = FileManager.default
    private var notes: PiNoteStore { PiNoteStore(root: AppPaths.supportDir, profile: owner) }
    private var directory: URL {
        AppPaths.supportDir.appendingPathComponent("Pi Recovery " + (owner?.uuidString ?? "Default"), isDirectory: true)
    }
    private func file(_ phase: Phase) -> URL { directory.appendingPathComponent(phase.rawValue + ".restore") }
    private func sidebarReceipt(_ id: UUID) -> URL {
        directory.appendingPathComponent("Spaces-" + id.uuidString + ".restore")
    }
    private func spacesTarget() throws -> SidebarStore {
        guard let sidebar else { throw Failure.missing }
        return sidebar
    }
    private func exists(_ url: URL) -> Bool {
        fm.fileExists(atPath: url.path) || (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil
    }
    var phase: Phase? { Phase.allCases.first { exists(file($0)) } }

    /// This checksum detects a corrupted checkpoint, including one that still
    /// decodes as JSON. It is not an authentication mechanism.
    private func readPlan(_ url: URL) throws -> Plan {
        let contents = try PiDocumentArchive.bytes(url, limit: PiDocumentArchive.maxBytes + 32)
        guard contents.count > 32,
              Data(SHA256.hash(data: contents.dropFirst(32))) == contents.prefix(32) else { throw Failure.damaged }
        return try JSONDecoder().decode(Plan.self, from: contents.dropFirst(32))
    }

    private func cleanTemporaryFiles() throws {
        for name in try fm.contentsOfDirectory(atPath: directory.path) where UUID(uuidString: name) != nil {
            let url = directory.appendingPathComponent(name)
            let attrs = try fm.attributesOfItem(atPath: url.path)
            if attrs[.type] as? FileAttributeType == .typeRegular { try fm.removeItem(at: url) }
        }
    }

    private func ensureFolder(_ url: URL) throws {
        if !exists(url) {
            try fm.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw PiDocumentArchive.Failure.unsafe }
    }

    /// Check every input, generate all destination identities and persist the
    /// entire frozen selection before writing any document. A pre-existing
    /// Note, even an edited one, never becomes part of our undo set.
    func stage(notes sources: [PiNote], boards: [PiDocumentArchive.Board], boosts: [Appearance],
               reconnect: Set<Int>, spaces: [PiDocumentArchive.Space] = [], freeBytes: Int64? = nil) throws -> Int {
        guard phase == nil else { throw Failure.busy }
        var plan = Plan(owner: owner)
        plan.spaces = spaces
        let sidebarReserve = spaces.isEmpty ? 0 : try spacesTarget().piCheckRecoverySpaces(spaces)
        var seen = Set<UUID>()
        for source in sources {
            try PiDocumentArchive.validateNote(source)
            if let copy = try notes.prepareCopy(source), seen.insert(copy.id).inserted { plan.notes.append(copy) }
        }
        for (index, source) in boards.enumerated() {
            var copy = try source.prepared()
            if reconnect.contains(index) {
                guard plan.reconnect.insert(source.easel.id).inserted,
                      PiDocumentRecovery.canReconnect(source.easel.id) else { throw Failure.conflict }
                copy.easel.id = source.easel.id
            }
            guard !exists(EaselFiles.store(copy.easel.id).url), !exists(pictures(copy.easel.id)),
                  !exists(EaselFiles.store(copy.easel.id).url.appendingPathExtension("bak")) else { throw Failure.conflict }
            plan.boards.append(copy)
        }
        for input in boosts {
            plan.appearances.append(Appearance(profile: input.profile, boost: try BoostStore.prepareAppearance(input.boost)))
        }
        guard plan.count > 0 else { return 0 }
        let data = try JSONEncoder().encode(plan)
        guard data.count <= PiDocumentArchive.maxBytes else { throw PiDocumentArchive.Failure.size }
        let attributes = try fm.attributesOfFileSystem(forPath: AppPaths.supportDir.path)
        let available = freeBytes ?? (attributes[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        guard available >= Int64(data.count) * 3 + Int64(sidebarReserve) + 4_194_304 else { throw Failure.space }
        try ensureFolder(directory)
        try cleanTemporaryFiles()
        try Self.writePrivate(data, to: file(.pending))
        return plan.count
    }

    static func writePrivate(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        let temporary = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: temporary) }
        guard fm.createFile(atPath: temporary.path, contents: Data(SHA256.hash(data: data)) + data,
                            attributes: [.posixPermissions: 0o600]) else { throw PiDocumentArchive.Failure.save }
        try fm.moveItem(at: temporary, to: url)
    }

    private func read(_ expected: Phase, matching checkpoint: Checkpoint? = nil) throws -> Plan {
        try ensureFolder(directory)
        guard phase == expected else { throw Failure.missing }
        guard let plan = try? readPlan(file(expected)),
              plan.owner == owner, plan.count > 0 else { throw Failure.damaged }
        if let checkpoint, checkpoint.phase != expected || checkpoint.id != plan.id { throw Failure.missing }
        // The Spaces receipt is a second part of the checkpoint. Validate it
        // before any phase change, including when deciding whether a damaged
        // batch can be set aside. Pending may precede the sidebar write, and
        // undo or cleanup may already have removed the receipt.
        if !plan.spaces.isEmpty {
            let receipt = sidebarReceipt(plan.id)
            if exists(receipt) {
                do { try SidebarStore.piValidateRecoveryReceipt(receipt) }
                catch { throw Failure.damaged }
            } else if expected == .complete { throw Failure.damaged }
        }
        return plan
    }

    private func pictures(_ id: UUID) -> URL {
        EaselFiles.folder.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    /// Publish complete files only. The temporary file lives outside the
    /// library, including for pictures. Never replace a file another edit won.
    private func install(_ data: Data, at url: URL) throws {
        if exists(url) {
            guard try PiDocumentArchive.bytes(url) == data else { throw Failure.conflict }
            return
        }
        let temporary = directory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: temporary) }
        guard fm.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw PiDocumentArchive.Failure.save
        }
        try fm.moveItem(at: temporary, to: url)
    }

    private func encoded<T: Encodable>(_ value: T, iso: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if iso { encoder.dateEncodingStrategy = .iso8601 }
        return try encoder.encode(value)
    }

    /// An incomplete picture folder is allowed only if its entire contents
    /// are a byte-for-byte subset of this receipt. Never traverse a symlink.
    private func check(_ board: PiDocumentArchive.Board) throws {
        let id = board.easel.id
        try ensureFolder(EaselFiles.folder)
        guard board.pictures.keys.allSatisfy(Easel.isPlainFileName),
              Set(board.pictures.keys) == Set(board.easel.items.flatMap(Easel.files)) else { throw Failure.damaged }
        let url = EaselFiles.store(id).url
        guard !exists(url.appendingPathExtension("bak")) else { throw Failure.conflict }
        if exists(url) {
            guard try PiDocumentArchive.bytes(url) == encoded(board.easel, iso: true) else { throw Failure.conflict }
        }
        let folder = pictures(id)
        if exists(folder) {
            try ensureFolder(folder)
            for name in try fm.contentsOfDirectory(atPath: folder.path) {
                guard let data = board.pictures[name],
                      try PiDocumentArchive.bytes(folder.appendingPathComponent(name)) == data else { throw Failure.conflict }
            }
        }
    }

    /// Replaying after a crash uses the same identities, including in profile
    /// stores. The JSON is written last so an incomplete Easel is never listed.
    func resume(matching checkpoint: Checkpoint? = nil, profileExists: (UUID) -> Bool, afterWrite: () throws -> Void = {}) throws {
        let plan = try read(.pending, matching: checkpoint)
        guard owner.map(profileExists) != false,
              plan.appearances.allSatisfy({ $0.profile.map(profileExists) != false }) else { throw Failure.profile }
        if !plan.spaces.isEmpty {
            try spacesTarget().piRestoreSpaces(plan.spaces, owner: owner, receipt: sidebarReceipt(plan.id))
            try afterWrite()
        }
        for note in plan.notes {
            let url = try notes.recoveryFile(note.id)
            guard !exists(url.appendingPathExtension("bak")) else { throw Failure.conflict }
            try install(encoded(note), at: url)
            try afterWrite()
        }
        for board in plan.boards {
            let id = board.easel.id
            try check(board)
            if plan.reconnect.contains(id) {
                guard PiDocumentRecovery.canResumeReconnect(id) else { throw Failure.conflict }
            } else if PiDocumentRecovery.boardIsOpen(id) && !exists(EaselFiles.store(id).url) {
                throw Failure.conflict
            }
            let folder = pictures(id)
            try ensureFolder(folder)
            for (name, data) in board.pictures {
                try install(data, at: folder.appendingPathComponent(name))
                try afterWrite()
            }
            try install(encoded(board.easel, iso: true), at: EaselFiles.store(id).url)
            try afterWrite()
        }
        for (profile, group) in Dictionary(grouping: plan.appearances, by: \.profile) {
            try BoostStore.profile(profile).applyRecovery(group.map(\.boost), undo: false)
            try afterWrite()
        }
        try cleanTemporaryFiles()
        try fm.moveItem(at: file(.pending), to: file(.complete))
        if !plan.boards.isEmpty { EaselFiles.listChanged() }
        for id in plan.reconnect { PiDocumentRecovery.didReconnect(id) }
    }

    /// Rollback can itself be resumed. Never re-add deleted items, follow
    /// redirected files, or delete an edited/active document or new picture.
    func undo(matching checkpoint: Checkpoint? = nil, profileExists: (UUID) -> Bool, afterWrite: () throws -> Void = {}) throws -> Int {
        guard let current = phase, current != .keeping else { throw Failure.missing }
        let plan = try read(current, matching: checkpoint)
        if current != .undoing { try fm.moveItem(at: file(current), to: file(.undoing)) }
        var kept = 0
        if !plan.spaces.isEmpty && exists(sidebarReceipt(plan.id)) {
            if try !spacesTarget().piUndoRecoverySpaces(receipt: sidebarReceipt(plan.id)) { kept += plan.spaces.count }
            try fm.removeItem(at: sidebarReceipt(plan.id))
            try afterWrite()
        }
        for note in plan.notes {
            let url = try notes.recoveryFile(note.id)
            guard !exists(url.appendingPathExtension("bak")), !PiDocumentRecovery.noteIsOpen(note.id) else { kept += 1; continue }
            if exists(url) {
                guard (try? PiDocumentArchive.bytes(url)) == (try encoded(note)) else { kept += 1; continue }
                try fm.removeItem(at: url)
                try afterWrite()
            }
        }
        for board in plan.boards {
            let id = board.easel.id
            guard !PiDocumentRecovery.boardIsOpen(id), (try? check(board)) != nil else { kept += 1; continue }
            let file = EaselFiles.store(id).url
            let folder = pictures(id)
            if exists(file) { try fm.removeItem(at: file) }
            if exists(folder) {
                for name in try fm.contentsOfDirectory(atPath: folder.path) {
                    guard board.pictures[name] != nil else { throw Failure.conflict }
                    try fm.removeItem(at: folder.appendingPathComponent(name))
                }
                guard rmdir(folder.path) == 0 else { throw Failure.conflict }
            }
            try afterWrite()
        }
        for (profile, group) in Dictionary(grouping: plan.appearances, by: \.profile) {
            guard profile.map(profileExists) != false else { kept += group.count; continue }
            let store = BoostStore.profile(profile)
            let unchanged = group.filter { store.previewing != $0.boost.id && store.boost($0.boost.id) == $0.boost }
            kept += group.filter { store.boost($0.boost.id) != nil }.count - unchanged.count
            try store.applyRecovery(unchanged.map(\.boost), undo: true)
            try afterWrite()
        }
        if !plan.boards.isEmpty { EaselFiles.listChanged() }
        try cleanTemporaryFiles()
        try fm.removeItem(at: file(.undoing))
        return kept
    }

    func discard(matching checkpoint: Checkpoint? = nil, afterRename: () throws -> Void = {}) throws {
        guard let current = phase, current == .complete || current == .keeping else { throw Failure.missing }
        let plan = try read(current, matching: checkpoint)
        if current == .complete { try fm.moveItem(at: file(current), to: file(.keeping)) }
        try afterRename()
        if exists(sidebarReceipt(plan.id)) { try fm.removeItem(at: sidebarReceipt(plan.id)) }
        try cleanTemporaryFiles()
        try fm.removeItem(at: file(.keeping))
    }

    func quarantineDamagedPlan() throws {
        try ensureFolder(directory)
        guard let current = phase, (try? read(current)) == nil else { throw Failure.missing }
        try fm.moveItem(at: directory, to: AppPaths.supportDir.appendingPathComponent("Damaged Pi Recovery " + UUID().uuidString))
    }
}
