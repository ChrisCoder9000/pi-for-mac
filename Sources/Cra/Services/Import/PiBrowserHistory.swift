import Foundation
import SQLite3

/// The approved SQLite bytes, never an address back into a live browser profile.
/// An unlinked read-only mapping keeps large histories off the Swift heap and
/// disappears with the review, even if Pi quits before the user decides.
struct PiBrowserHistory: Sendable {
    private let bytes: Data
    let count: Int
    let skipped: Int
    let lastVisit: Date?

    struct PreviewRow: Sendable, Identifiable {
        let id: Int64
        let url: String
        let visits: Int64
        let typed: Int64
        let lastVisit: Date
    }

    static let pageSize = 50

    /// Inspect the approval snapshot in source order. Never reopen the source
    /// profile, create another history file or materialize all URL strings.
    func preview(offset: Int) throws -> [PreviewRow] {
        guard offset >= 0, offset <= count else { throw CocoaError(.fileReadUnknown) }
        return try bytes.withUnsafeBytes { data in
            var db: OpaquePointer?
            defer { sqlite3_close(db) }
            let memory = UnsafeMutablePointer(mutating: data.bindMemory(to: UInt8.self).baseAddress)
            let size = sqlite3_int64(data.count)
            guard sqlite3_open(":memory:", &db) == SQLITE_OK,
                  sqlite3_deserialize(db, "main", memory, size, size, UInt32(SQLITE_DESERIALIZE_READONLY)) == SQLITE_OK
            else { throw CocoaError(.fileReadCorruptFile) }
            let query = """
                SELECT rowid, url, visit_count, typed_count, last_visit_time
                FROM pages ORDER BY rowid LIMIT ? OFFSET ?
                """
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 1, Int64(Self.pageSize)) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 2, Int64(offset)) == SQLITE_OK
            else { throw CocoaError(.fileReadCorruptFile) }
            var rows: [PreviewRow] = []
            while true {
                let result = sqlite3_step(statement)
                if result == SQLITE_DONE, rows.count == min(Self.pageSize, count - offset) { return rows }
                guard result == SQLITE_ROW, let url = sqlite3_column_text(statement, 1) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                rows.append(PreviewRow(id: sqlite3_column_int64(statement, 0), url: String(cString: url),
                                       visits: sqlite3_column_int64(statement, 2), typed: sqlite3_column_int64(statement, 3),
                                       lastVisit: ImportedTypedHistory.chromiumDate(sqlite3_column_int64(statement, 4))))
            }
        }
    }

    init?(_ source: SQLiteSnapshot, firefox: Bool) {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("pi-pages-" + UUID().uuidString)
        let file = folder.appendingPathComponent("pages.sqlite")
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        defer { try? fm.removeItem(at: folder) }
        guard source.copy(into: file, firefox ? WholeHistoryImport.copyFirefox(into:) : WholeHistoryImport.copyChromium(into:)),
              let totals = Self.prepare(file),
              let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return nil }
        self.bytes = data
        self.count = totals.count
        self.skipped = totals.skipped
        self.lastVisit = totals.latest.map(ImportedTypedHistory.chromiumDate)
    }

    /// The engine accepts only web URLs. Keep its input and reviewed totals
    /// together. Never queue URL credentials, embedded NULs or broken counters.
    private static func prepare(_ file: URL) -> (count: Int, skipped: Int, latest: Int64?)? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return nil }
        let filter = """
            PRAGMA secure_delete=ON;
            DELETE FROM pages WHERE pi_web_url(url) = 0
                OR typeof(visit_count) != 'integer' OR visit_count NOT BETWEEN 1 AND 2147483647
                OR typeof(typed_count) != 'integer' OR typed_count NOT BETWEEN 0 AND 2147483647
                OR typeof(last_visit_time) != 'integer' OR last_visit_time <= 0;
            """
        guard Self.installURLFilter(db), sqlite3_exec(db, filter, nil, nil, nil) == SQLITE_OK else { return nil }
        let skipped = Int(sqlite3_changes(db))
        guard let totals = SQLite.rows(db, "SELECT COUNT(*) AS n, MAX(last_visit_time) AS latest FROM pages").first,
              let count = totals["n"] as? Int64 else { return nil }
        return (Int(count), skipped, totals["latest"] as? Int64)
    }

    static func installURLFilter(_ db: OpaquePointer?) -> Bool {
        sqlite3_create_function_v2(db, "pi_web_url", 1, SQLITE_UTF8, nil, { context, _, columns in
            guard let column = columns?[0], sqlite3_value_type(column) == SQLITE_TEXT,
                  let s = sqlite3_value_text(column), let raw = String(validatingUTF8: UnsafeRawPointer(s).assumingMemoryBound(to: CChar.self)),
                  raw.utf8.count == sqlite3_value_bytes(column),
                  let url = URLComponents(string: raw), let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https", url.host?.isEmpty == false,
                  url.user == nil, url.password == nil, url.url != nil else {
                sqlite3_result_int(context, 0)
                return
            }
            sqlite3_result_int(context, 1)
        }, nil, nil, nil) == SQLITE_OK
    }

    var byteCount: Int64 { Int64(bytes.count) }

    /// An unpublished copy cannot be discovered by Chromium. A combined
    /// sidebar import holds it until its own disk writes have been verified.
    func stage(_ job: WholeHistoryImport.Job, in directory: URL, verify: Bool) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let target = directory.appendingPathComponent(job.fileName)
        let part = target.appendingPathExtension("part")
        let descriptor = open(part.path, O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: bytes)
            if verify { try handle.synchronize() }
            try handle.close()
            return part
        } catch {
            try? handle.close()
            try? fm.removeItem(at: part)
            throw error
        }
    }

    /// Publish only a complete file. A crash before the rename leaves a .part
    /// that the launch cleanup can remove, never a partial engine job.
    func publish(_ part: URL, as job: WholeHistoryImport.Job, verify: Bool) throws {
        let target = part.deletingLastPathComponent().appendingPathComponent(job.fileName)
        if verify {
            var info = stat()
            guard lstat(part.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_nlink == 1, info.st_mode & 0o077 == 0, info.st_size == byteCount,
                  try Data(contentsOf: part, options: .mappedIfSafe) == bytes else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        guard renamex_np(part.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    func enqueue(_ job: WholeHistoryImport.Job, in directory: URL) throws {
        let part = try stage(job, in: directory, verify: false)
        let fm = FileManager.default
        defer { try? fm.removeItem(at: part) }
        try publish(part, as: job, verify: false)
    }
}

/// An approved aggregate job waiting for Chromium is itself a copy of
/// browsing history. Scrub that copy too, including jobs still being copied.
struct PiHistoryErasure {
    let range: BrowsingDataClear.Range
    let url: String?

    /// Work only on private queue files. A damaged or empty job cannot safely
    /// be retried after a deletion. Never open Chromium's live database here.
    func keep(_ file: URL) -> Bool {
        guard url != nil || range != .allTime else { return false }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK,
              sqlite3_exec(db, "PRAGMA trusted_schema=OFF; PRAGMA secure_delete=ON", nil, nil, nil) == SQLITE_OK else { return false }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let condition: String
        let value: Any
        if let url { condition = "url = ?"; value = url }
        else {
            switch range {
            case .allTime: return false
            case .before(let d), .since(let d):
                condition = range == .since(d) ? "last_visit_time >= ?" : "last_visit_time < ?"
                value = PiVisitTimeline.chromiumTime(d)
            }
        }
        guard sqlite3_prepare_v2(db, "DELETE FROM pages WHERE " + condition, -1, &stmt, nil) == SQLITE_OK else { return false }
        SQLite.bind(stmt, [value])
        return sqlite3_step(stmt) == SQLITE_DONE && !SQLite.rows(db, "SELECT 1 FROM pages LIMIT 1").isEmpty
    }
}

extension SidebarStore {
    func eraseImportedVisits(_ range: BrowsingDataClear.Range, profile: UUID?, allProfiles: Bool = false, url: String? = nil) {
        PiVisitTimeline.clear(range, profile: profile, allProfiles: allProfiles, url: url)
        let handoff = Self.wholeHistory
        let erasure = PiHistoryErasure(range: range, url: url)
        refreshBrowserHistoryQueue()
        for job in handoff.accepted where allProfiles || job.profile == profile {
            if !erasure.keep(handoff.acceptedFile(job)) { handoff.discardAccepted(job) }
        }
        let jobs = Set(handoff.queue).union(handoff.reviewedJobs.keys.compactMap(WholeHistoryImport.Job.init(fileName:)))
        for job in jobs where allProfiles || job.profile == profile {
            handoff.erasures[job, default: []].append(erasure)
        }
        if !jobs.isEmpty { refreshBrowserHistoryQueue() }
    }
}

/// Chromium holds an open SQLite statement until it runs out of rows. Unlinking
/// the file cannot interrupt that reader. Supply at most one history-thread turn
/// per statement and wait for its acknowledgement before releasing another.
@MainActor
final class PiHistoryDelivery {
    static let batchSize = 499
    private let file: URL
    private let profilePath: String?
    private let submit: WholeHistoryHandoff.Engine
    private let done: @MainActor (Int) -> Void
    private var preparation: Task<[Int64]?, Never>?
    private var pending: UUID?
    private var cancelled = false
    private var identifiers: [Int64] = []
    private var position = 0
    private(set) var added = 0

    init(file: URL, profilePath: String?, submit: @escaping WholeHistoryHandoff.Engine,
         done: @escaping @MainActor (Int) -> Void) {
        self.file = file
        self.profilePath = profilePath
        self.submit = submit
        self.done = done
    }

    /// Keep only integer keys. Sorting a single time avoids repeated full-table
    /// sorts and skips no surviving rows if a privacy action removes earlier
    /// pages between batches. Pi's spool is a plain rowid table, never VACUUMed.
    private nonisolated static func orderedIDs(_ file: URL) -> [Int64]? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard !Task.isCancelled,
              sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW, nil) == SQLITE_OK,
              sqlite3_exec(db, "PRAGMA trusted_schema=OFF", nil, nil, nil) == SQLITE_OK else { return nil }
        sqlite3_progress_handler(db, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let query = "SELECT rowid FROM pages ORDER BY last_visit_time DESC, rowid ASC"
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return nil }
        var keys: [Int64] = []
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW:
                guard sqlite3_column_type(stmt, 0) == SQLITE_INTEGER else { return nil }
                keys.append(sqlite3_column_int64(stmt, 0))
            case SQLITE_DONE: return keys
            default: return nil
            }
        }
    }

    func start() {
        let task = Task.detached(priority: .utility) { [file] in Self.orderedIDs(file) }
        preparation = task
        Task { [weak self] in
            let keys = await task.value
            guard let self, !self.cancelled else { return }
            self.preparation = nil
            guard let keys else { self.done(-1); return }
            self.identifiers = keys
            self.sendNext()
        }
    }

    func cancel() {
        cancelled = true
        pending = nil
        preparation?.cancel()
    }

    private func sendNext() {
        guard !cancelled else { return }
        guard position < identifiers.count else { done(added); return }
        let keys = identifiers[position...].prefix(Self.batchSize)
        // The only SQL substitutions are SQLite Int64 keys and a fixed bound.
        let selection = keys.map(String.init).joined(separator: ",")
        let sql = """
            SELECT url, title, visit_count, typed_count, last_visit_time FROM pages
            WHERE rowid IN (\(selection)) ORDER BY last_visit_time DESC, rowid ASC LIMIT \(Self.batchSize)
            """
        let token = UUID()
        pending = token
        position += keys.count
        submit(file, sql, profilePath) { [weak self] answer in
            guard let self, self.pending == token, !self.cancelled else { return }
            self.pending = nil
            guard answer >= 0 else { self.done(answer); return }
            self.added += answer
            // Yield between batches even if the engine replied synchronously.
            DispatchQueue.main.async { [weak self] in self?.sendNext() }
        }
    }
}

extension WholeHistoryHandoff {
    /// Production Chromium accepts SQL and has no per-task cancellation API.
    /// Keep the queue's one-result contract across the bounded submissions.
    func connectBrowser(_ submit: @escaping Engine) {
        engine = { [weak self] file, _, path, done in
            guard let self else { return }
            let delivery = PiHistoryDelivery(file: file, profilePath: path, submit: submit, done: done)
            self.delivery = delivery
            delivery.start()
        }
    }

    func canStop(_ job: WholeHistoryImport.Job) -> Bool {
        queue.contains(job) && (active != job || delivery != nil)
    }

    func revokeDelivery() {
        delivery?.cancel()
        delivery = nil
        active = nil
        attempt = nil
    }
}

extension PiHistoryErasure {
    /// Chrome may still be reading the current turn. Scrub a private copy and
    /// atomically replace the spool so the next turn and crash recovery both
    /// see the same rows. Never open or change a destination profile database.
    static func scrubActive(_ file: URL, rules: [Self]) -> Bool {
        guard !rules.contains(where: { $0.range == .allTime && $0.url == nil }) else { return false }
        let copy = file.appendingPathExtension(UUID().uuidString + ".part")
        let fm = FileManager.default
        do {
            try fm.copyItem(at: file, to: copy)
            defer { try? fm.removeItem(at: copy) }
            guard rules.allSatisfy({ $0.keep(copy) }) else { return false }
            return rename(copy.path, file.path) == 0
        } catch { return false }
    }
}
