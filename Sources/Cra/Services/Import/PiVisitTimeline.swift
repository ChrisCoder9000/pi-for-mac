import Foundation
import SQLite3

/// One approved snapshot of actual visits. A URL's count or last-visit date
/// cannot reconstruct earlier events. Keep those fields out of this query.
struct PiVisitSnapshot: Sendable {
    let count: Int
    let skipped: Int
    let latest: Date?
    fileprivate let bytes: Data

    init?(_ source: SQLiteSnapshot, firefox: Bool) {
        let pages = firefox ? "moz_places" : "urls"
        let events = firefox ? "moz_historyvisits" : "visits"
        let join = firefox ? "place_id" : "url"
        let stamp = firefox ? "visit_date" : "visit_time"
        let type = firefox ? "visit_type" : "transition"
        guard source.columns(of: pages).isSuperset(of: ["id", "url", "title", "hidden"]),
              source.columns(of: events).isSuperset(of: ["id", join, stamp, type]) else { return nil }

        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("pi-events-" + UUID().uuidString)
        let file = folder.appendingPathComponent("events.sqlite")
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        defer { try? fm.removeItem(at: folder) }
        let epoch = firefox ? WholeHistoryImport.firefoxEpochOffset : 0
        let typed = firefox ? "v.visit_type = 2" : "(v.transition & 255) = 1"
        // Embedded resources and subframes are not visits to a page. An
        // imported redirect is kept when the source marks its page visible.
        let visible = firefox ? "v.visit_type IN (1, 2, 3, 5, 6, 9)" : "(v.transition & 255) NOT IN (3, 4)"
        guard source.copy(into: file, { schema in
            """
            CREATE TABLE \(schema).events AS
            SELECT p.url AS url, COALESCE(p.title,'') AS title, v.\(stamp) + \(epoch) AS stamp,
                   (\(typed)) AS typed, v.id AS source_id
              FROM main.\(events) v JOIN main.\(pages) p ON p.id = v.\(join)
             WHERE p.hidden = 0 AND typeof(v.\(type)) = 'integer' AND \(visible)
                   AND typeof(v.\(stamp)) = 'integer' AND v.\(stamp) > 0
            """
        }) else { return nil }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              PiBrowserHistory.installURLFilter(db),
              sqlite3_exec(db, """
                PRAGMA secure_delete=ON;
                DELETE FROM events WHERE pi_web_url(url) = 0 OR typeof(stamp) != 'integer'
                   OR stamp > 265046774399999999 OR typeof(source_id) != 'integer'
                   OR typeof(title) != 'text' OR instr(title, char(0)) != 0;
                """, nil, nil, nil) == SQLITE_OK else { return nil }
        let excluded = Int(sqlite3_changes(db))
        guard let totals = SQLite.rows(db, "SELECT COUNT(*) AS n, MAX(stamp) AS latest FROM events").first,
              let n = totals["n"] as? Int64,
              let data = try? Data(contentsOf: file, options: .alwaysMapped) else { return nil }
        self.count = Int(n)
        self.skipped = excluded
        self.latest = (totals["latest"] as? Int64).map(ImportedTypedHistory.chromiumDate)
        self.bytes = data
    }
}

/// Pi's optional, local-only visit timeline. Chromium still owns its own
/// History database. A batch and its receipt are one SQLite transaction.
enum PiVisitTimeline {
    struct Entry: Identifiable, Sendable {
        let id: Int64
        let url: String
        let title: String
        let stamp: Int64
        let typed: Bool
    }
    struct Batch: Identifiable, Sendable {
        let id: UUID
        let date: Date
        let count: Int
    }
    struct Page: Sendable {
        var entries: [Entry] = []
        var batches: [Batch] = []
        var more = false
    }
    static let pageSize = 50
    static var file: URL { AppPaths.file("pi-visit-timeline.sqlite") }
    private enum Failure: Error { case storage, invalid }
    private static let queue = DispatchQueue(label: "pi.visit-timeline", qos: .userInitiated)
    private static func key(_ profile: UUID?) -> String { profile?.uuidString ?? "Default" }

    private static func run(_ db: OpaquePointer, _ sql: String, _ values: [Any?] = [],
                            row: ((OpaquePointer) throws -> Void)? = nil) throws {
        var query: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK, let query else { throw Failure.storage }
        defer { sqlite3_finalize(query) }
        SQLite.bind(query, values)
        while true {
            switch sqlite3_step(query) {
            case SQLITE_DONE: return
            case SQLITE_ROW: try row?(query)
            default: throw Failure.storage
            }
        }
    }

    private static func database<T>(_ body: (OpaquePointer) throws -> T) throws -> T {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW,
                              nil) == SQLITE_OK, let db = handle else { throw Failure.storage }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        sqlite3_busy_timeout(db, 3_000)
        guard sqlite3_exec(db, """
            PRAGMA trusted_schema = OFF;
            PRAGMA secure_delete = ON;
            PRAGMA synchronous = FULL;
            PRAGMA temp_store = MEMORY;
            CREATE TABLE IF NOT EXISTS timeline (
                id INTEGER PRIMARY KEY AUTOINCREMENT, profile TEXT NOT NULL, batch TEXT NOT NULL,
                imported REAL NOT NULL, url TEXT NOT NULL, title TEXT NOT NULL,
                stamp INTEGER NOT NULL, typed INTEGER NOT NULL, occurrence INTEGER NOT NULL,
                UNIQUE (profile, url, stamp, typed, occurrence)
            );
            CREATE INDEX IF NOT EXISTS timeline_order ON timeline(profile, stamp DESC, id DESC);
            CREATE INDEX IF NOT EXISTS timeline_batches ON timeline(profile, batch, imported);
            """, nil, nil, nil) == SQLITE_OK else { throw Failure.storage }
        return try body(db)
    }

    /// The immutable approved bytes stay mapped until the connection closes.
    /// No path to the live browser or transient copy of its history survives.
    /// Ordering equal visits by the source ID preserves intentional repeats,
    /// even when the source has multiple visits at the very same microsecond.
    static func apply(_ snapshot: PiVisitSnapshot, to profile: UUID?) async throws -> Int {
        guard snapshot.count > 0 else { return 0 }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    try snapshot.bytes.withUnsafeBytes { bytes in
                        try database { db in
                            try run(db, "ATTACH DATABASE ':memory:' AS approved")
                            let memory = UnsafeMutablePointer(mutating: bytes.bindMemory(to: UInt8.self).baseAddress)
                            let length = sqlite3_int64(bytes.count)
                            guard sqlite3_deserialize(db, "approved", memory, length, length,
                                                      UInt32(SQLITE_DESERIALIZE_READONLY)) == SQLITE_OK else { throw Failure.invalid }
                            try run(db, "BEGIN")
                            defer { if sqlite3_get_autocommit(db) == 0 { try? run(db, "ROLLBACK") } }
                            try run(db, """
                                INSERT INTO timeline(profile,batch,imported,url,title,stamp,typed,occurrence)
                                SELECT ?, ?, ?, url, title, stamp, typed,
                                    ROW_NUMBER() OVER (PARTITION BY url, stamp, typed ORDER BY source_id)
                                FROM approved.events WHERE true
                                ON CONFLICT(profile,url,stamp,typed,occurrence) DO NOTHING
                                """, [key(profile), UUID().uuidString, Date().timeIntervalSince1970])
                            let added = Int(sqlite3_changes(db))
                            try run(db, "COMMIT")
                            return added
                        }
                    }
                })
            }
        }
    }

    static func read(profile: UUID?, search: String = "", page: Int = 0) async throws -> Page {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    guard FileManager.default.fileExists(atPath: file.path) else { return Page() }
                    return try database { db in
                        var result = Page()
                        let profileKey = key(profile)
                        try run(db, """
                            SELECT id,url,title,stamp,typed FROM timeline
                            WHERE profile=? AND (?='' OR instr(lower(url),lower(?)) OR instr(lower(title),lower(?)))
                            ORDER BY stamp DESC,id DESC LIMIT ? OFFSET ?
                            """, [profileKey, search, search, search, pageSize + 1, max(0, page) * pageSize]) { s in
                            if result.entries.count == pageSize { result.more = true; return }
                            result.entries.append(Entry(id: sqlite3_column_int64(s, 0), url: String(cString: sqlite3_column_text(s, 1)),
                                                        title: String(cString: sqlite3_column_text(s, 2)), stamp: sqlite3_column_int64(s, 3),
                                                        typed: sqlite3_column_int(s, 4) != 0))
                        }
                        try run(db, """
                            SELECT batch, imported, COUNT(*) FROM timeline WHERE profile=?
                            GROUP BY batch, imported ORDER BY imported DESC
                            """, [profileKey]) { s in
                            guard let id = UUID(uuidString: String(cString: sqlite3_column_text(s, 0))) else { throw Failure.invalid }
                            result.batches.append(Batch(id: id, date: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)),
                                                        count: Int(sqlite3_column_int64(s, 2))))
                        }
                        return result
                    }
                })
            }
        }
    }

    @discardableResult
    static func undo(_ batch: UUID, profile: UUID?) throws -> Int {
        try queue.sync {
            guard FileManager.default.fileExists(atPath: file.path) else { return 0 }
            return try database { db in
                try run(db, "DELETE FROM timeline WHERE profile=? AND batch=?", [key(profile), batch.uuidString])
                return Int(sqlite3_changes(db))
            }
        }
    }

    static func chromiumTime(_ date: Date) -> Int64 {
        let unix = (date.timeIntervalSince1970 * 1_000_000).rounded()
        guard let micros = Int64(exactly: unix), micros <= Int64.max - WholeHistoryImport.firefoxEpochOffset
        else { return unix < 0 ? Int64.min : Int64.max }
        return micros + WholeHistoryImport.firefoxEpochOffset
    }

    static func clear(_ range: BrowsingDataClear.Range, profile: UUID?, allProfiles: Bool = false, url: String? = nil) {
        queue.sync {
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            do {
                try database { db in
                    var clause = "DELETE FROM timeline WHERE (? OR profile=?)"
                    var values: [Any?] = [allProfiles, key(profile)]
                    if let url { clause += " AND url=?"; values.append(url) }
                    switch range {
                    case .allTime: break
                    case .since(let date), .before(let date):
                        clause += range == .since(date) ? " AND stamp >= ?" : " AND stamp < ?"
                        values.append(chromiumTime(date))
                    }
                    try run(db, clause, values)
                }
            } catch { CraLog.note("import: could not clear the local visit timeline") }
        }
    }
}
