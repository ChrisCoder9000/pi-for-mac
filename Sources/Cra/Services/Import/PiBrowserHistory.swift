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

    /// Publish only a complete file. A crash before the rename leaves a .part
    /// that the launch cleanup can remove, never a partial engine job.
    func enqueue(_ job: WholeHistoryImport.Job, in directory: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let target = directory.appendingPathComponent(job.fileName)
        let part = target.appendingPathExtension("part")
        guard fm.createFile(atPath: part.path, contents: bytes, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? fm.removeItem(at: part) }
        try fm.moveItem(at: part, to: target)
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
