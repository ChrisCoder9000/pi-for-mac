import Foundation

/// A browser history file, Pi's local completions and the recent-page list are separate choices.
enum PiHistoryPart: String, CaseIterable, Hashable, Sendable {
    case typed, visits, browser, timeline

    var title: String {
        switch self {
        case .typed: "Typed addresses"
        case .visits: "Recently visited pages"
        case .browser: "Browser history totals"
        case .timeline: "Individual visits"
        }
    }

    var explanation: String {
        switch self {
        case .typed: "Complete addresses in the Command Bar. Up to 1,000 per profile."
        case .visits: "Suggest recent pages without learning typed counts. Up to 3,000 per profile."
        case .timeline: "Keep dated visits locally in Archive → Imported History. Undo by batch in each profile."
        case .browser: "Send URL totals, typed counts and last visits to Chromium. This can affect suggestions and cannot be undone here."
        }
    }
}

/// The local rows reviewed are the same rows later applied. Chromium imports its own aggregate file separately.
struct PiHistoryBatch: Sendable {
    var typed: [ImportedTypedHistory.Row] = []
    var visits: [ImportedTypedHistory.Row] = []
    var browserCount: Int?
    var browserSnapshot: PiBrowserHistory?
    var timeline: PiVisitSnapshot?
    var latest: Date?
    var readable = true

    /// Only the recent-page category contributes suggestions. Typed addresses
    /// and full-history totals were approved for different destinations.
    static func pinSuggestions(_ batches: [PiHistoryBatch]) -> [TopSite] {
        var sites: [String: TopSite] = [:]
        for batch in batches where batch.readable {
            for row in batch.visits where row.visitCount > 0 {
                guard var site = TopSite(url: row.url, title: row.title, visits: row.visitCount) else { continue }
                if let previous = sites[site.host] {
                    site.title = previous.title
                    site.visits += previous.visits
                }
                sites[site.host] = site
            }
        }
        return Array(sites.values.sorted { $0.visits == $1.visits ? $0.host < $1.host : $0.visits > $1.visits }.prefix(16))
    }

    static func read(dataDir: URL, folder: String, kind: ImportSource.Kind,
                     parts: Set<PiHistoryPart>) -> PiHistoryBatch {
        guard !parts.isEmpty, kind.keepsTypedHistory, !folder.isEmpty,
              !folder.contains("/"), folder != ".", folder != ".." else { return PiHistoryBatch(readable: false) }
        let firefox = kind == .firefox || kind == .zen
        let url: URL
        if firefox {
            guard let profile = FirefoxImporter.defaultProfile(root: dataDir) else { return PiHistoryBatch(readable: false) }
            url = profile.appendingPathComponent("places.sqlite")
        } else {
            url = dataDir.appendingPathComponent(folder).appendingPathComponent("History")
            let root = dataDir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
            guard url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root) else { return PiHistoryBatch(readable: false) }
        }
        let table = firefox ? "moz_places" : "urls"
        let time = firefox ? "last_visit_date" : "last_visit_time"
        guard let db = SQLiteSnapshot(copying: url),
              db.columns(of: table).isSuperset(of: ["url", "title", "visit_count", "hidden", time]) else {
            return PiHistoryBatch(readable: false)
        }
        if parts.contains(.typed) || parts.contains(.browser) {
            if firefox {
                guard db.columns(of: table).isSuperset(of: ["id", "typed"]),
                      db.columns(of: "moz_historyvisits").isSuperset(of: ["place_id", "visit_type"])
                else { return PiHistoryBatch(readable: false) }
            } else if !db.columns(of: table).contains("typed_count") { return PiHistoryBatch(readable: false) }
        }
        func date(_ t: Int64) -> Date {
            firefox ? Date(timeIntervalSince1970: Double(t) / 1_000_000) : ImportedTypedHistory.chromiumDate(t)
        }
        func rows(_ sql: String, typed: Bool) -> [ImportedTypedHistory.Row] {
            db.rows(sql).compactMap { row in
                guard let url = row["url"] as? String else { return nil }
                // Clamp damaged counters before the merger adds together URL variants.
                let n = min(Int64(Int32.max), max(0, row["visit_count"] as? Int64 ?? 0))
                let t = min(Int64(Int32.max), max(0, row["typed_count"] as? Int64 ?? 0))
                return .init(url: url, title: row["title"] as? String ?? "", typedCount: typed ? Int(t) : 0,
                             visitCount: typed && !parts.contains(.visits) ? 0 : Int(n),
                             lastVisit: date(row[time] as? Int64 ?? 0))
            }
        }
        var batch = PiHistoryBatch()
        if parts.contains(.typed) {
            batch.typed = rows(firefox ? ImportedTypedHistory.firefoxQuery : ImportedTypedHistory.query, typed: true)
        }
        if parts.contains(.visits) {
            let chromium = ImportedVisitHistory.query.replacingOccurrences(of: "typed_count", with: "0 AS typed_count")
            batch.visits = rows(firefox ? ImportedVisitHistory.firefoxQuery : chromium, typed: false)
        }
        if parts.contains(.browser) {
            guard let snapshot = PiBrowserHistory(db, firefox: firefox) else { return PiHistoryBatch(readable: false) }
            batch.browserSnapshot = snapshot
            batch.browserCount = snapshot.count
            batch.latest = snapshot.lastVisit
        }
        if parts.contains(.timeline) {
            batch.timeline = PiVisitSnapshot(db, firefox: firefox)
            if batch.timeline == nil && parts == [.timeline] { return PiHistoryBatch(readable: false) }
        }
        let times = batch.typed.map(\.lastVisit) + batch.visits.map(\.lastVisit) + [batch.latest, batch.timeline?.latest].compactMap { $0 }
        batch.latest = times.max()
        return batch
    }

    func summary(_ parts: Set<PiHistoryPart>) -> String {
        guard readable else { return "History is missing or unreadable. This profile will be skipped." }
        var details = [String]()
        if parts.contains(.typed) {
            let n = ImportedTypedHistory.merging(typed, into: [:], profile: nil).count
            details.append("\(n) typed addresses")
        }
        if parts.contains(.visits) {
            let n = ImportedVisitHistory.merging(visits, into: [:], profile: nil).count
            details.append("\(n) recent pages")
        }
        if let n = browserCount { details.append("\(n) browser URL totals, no individual visit events") }
        if parts.contains(.timeline) {
            if let timeline {
                details.append("\(timeline.count) dated visits in Pi")
                if timeline.skipped > 0 { details.append("\(timeline.skipped) unsupported visits excluded") }
            } else { details.append("Individual visits unavailable") }
        }
        if let excluded = browserSnapshot?.skipped, excluded > 0 { details.append("\(excluded) unsupported rows excluded") }
        if let latest { details.append("Latest " + latest.formatted(date: .abbreviated, time: .shortened)) }
        return details.joined(separator: " · ")
    }
}

@MainActor
enum PiLearningImport {
    struct Result {
        var typed = 0, visited = 0, picks = 0, retained = 0
    }

    /// The receipt only holds changed rows and newly inserted ranking keys. It stays out of sync.
    private struct Change: Codable {
        let before: HistoryEntry?
        let after: HistoryEntry
    }
    private struct Receipt: Codable {
        let pages: [Change]
        let picks: [String: String]
    }
    enum Failure: Error { case persistence, missingProfile, invalid }
    private static var file: URL { AppPaths.file("pi-command-bar-undo.json") }
    static var available: Bool { FileManager.default.fileExists(atPath: file.path) }
    static func discard() { try? FileManager.default.removeItem(at: file) }

    /// Don't trim an existing Pi page to make room for an import. Existing keys may still be enriched at the cap.
    static func apply(_ batches: [(ImportHistorySource, PiHistoryBatch)], picks: [ImportedCommandBarPicks.Pick],
                      in store: SidebarStore) throws -> Result {
        store.waitForSecondaryLoad()
        var history = store.history
        var result = Result()
        func accept(_ entries: [HistoryEntry]) -> Int {
            var n = 0
            for entry in entries {
                guard history.count < SidebarStore.historyCap || history[entry.url] != nil else {
                    result.retained += 1
                    continue
                }
                history[entry.url] = entry
                n += 1
            }
            return n
        }
        for (target, batch) in batches where batch.readable {
            if let id = target.profile, !store.profiles.contains(where: { $0.id == id }) { throw Failure.missingProfile }
            result.typed += accept(ImportedTypedHistory.merging(batch.typed, into: history, profile: target.profile))
            result.visited += accept(ImportedVisitHistory.merging(batch.visits, into: history, profile: target.profile))
        }
        let rank = ImportedCommandBarPicks.merging(picks, into: store.ranking)
        let added = rank.queriesToSelected.filter { store.ranking.queriesToSelected[$0.key] == nil }
        result.picks = added.count
        let pages = history.values.compactMap { row -> Change? in
            let previous = store.history[row.url]
            return previous == row ? nil : Change(before: previous, after: row)
        }
        guard !pages.isEmpty || !added.isEmpty else { return result }
        let data = try JSONEncoder().encode(Receipt(pages: pages, picks: added))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = file.deletingLastPathComponent().appendingPathComponent(".pi-learning-" + UUID().uuidString)
        guard FileManager.default.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600])
        else { throw Failure.persistence }
        defer { try? FileManager.default.removeItem(at: tmp) }
        if available { _ = try FileManager.default.replaceItemAt(file, withItemAt: tmp) }
        else { try FileManager.default.moveItem(at: tmp, to: file) }
        guard store.saveImportedLearning(history, ranking: rank) else { throw Failure.persistence }
        if result.typed > 0 { CraLog.note("import: \(result.typed) typed addresses into history") }
        if result.visited > 0 { CraLog.note("import: \(result.visited) visited pages into history") }
        if result.picks > 0 { CraLog.note("import: \(result.picks) command bar picks") }
        return result
    }

    static func undo(in store: SidebarStore) throws -> (restored: Int, kept: Int) {
        let receipt = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: file))
        store.waitForSecondaryLoad()
        var history = store.history, ranking = store.ranking
        var restored = 0, kept = 0
        for change in receipt.pages {
            let url = change.after.url
            guard change.before == nil || change.before?.url == url else { throw Failure.invalid }
            // history.json has second precision after a restart. Preserve any subsequent visit or edit.
            var expected = change.after
            if let current = history[url], current.lastVisit.timeIntervalSince1970.rounded(.down) ==
                expected.lastVisit.timeIntervalSince1970.rounded(.down) {
                expected.lastVisit = current.lastVisit
            }
            if history[url] == expected {
                history[url] = change.before
                restored += 1
            } else { kept += 1 }
        }
        for (query, url) in receipt.picks {
            if ranking.queriesToSelected[query] == url {
                ranking.queriesToSelected[query] = nil
                restored += 1
            } else { kept += 1 }
        }
        guard store.saveImportedLearning(history, ranking: ranking) else { throw Failure.persistence }
        try FileManager.default.removeItem(at: file)
        return (restored, kept)
    }
}

extension SidebarStore {
    /// Browser-only imports do not repopulate the two unchecked local learning categories.
    /// A -2 answer leaves the job queued. Failures remove the observer only after a final answer.
    @MainActor
    func queueBrowserHistory(userData: URL, sources: [ImportHistorySource], kind: ImportSource.Kind,
                             reviewed: [String: PiHistoryBatch]? = nil,
                             browserResult: @escaping @MainActor (Int) -> Void) {
        let handoff = Self.wholeHistory
        let destination = AppPaths.file(WholeHistoryImport.folder)
        for source in sources {
            let folder = source.folder
            guard kind.keepsTypedHistory, !folder.isEmpty, !folder.contains("/"), folder != ".", folder != "..",
                  source.profile.map({ id in profiles.contains { $0.id == id } }) ?? true else {
                browserResult(-1)
                continue
            }
            let job = WholeHistoryImport.Job(profile: source.profile)
            handoff.reviewedJobs[job.fileName] = browserResult
            handoff.copying += 1
            DispatchQueue.global(qos: .utility).async { [weak self] in
                // A missing reviewed snapshot must never trigger a fresh, unapproved source read.
                let snapshot: PiBrowserHistory?
                if let reviewed { snapshot = reviewed[folder]?.browserSnapshot }
                else {
                    snapshot = PiHistoryBatch.read(dataDir: userData, folder: folder, kind: kind, parts: [.browser]).browserSnapshot
                }
                let copied = snapshot.map { (try? $0.enqueue(job, in: destination)) != nil } ?? false
                DispatchQueue.main.async {
                    handoff.copying -= 1
                    if copied { self?.takeWholeHistory() }
                    else {
                        handoff.erasures[job] = nil
                        handoff.reviewedJobs.removeValue(forKey: job.fileName)?(-1)
                    }
                }
            }
        }
    }
}
