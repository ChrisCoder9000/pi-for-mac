import AppKit
import CryptoKit
import SQLite3
import CraCore

@MainActor
struct LinkReview {
    let store: SidebarStore
    var selection: ImportPlan
    var firstRun = false, reviewingHistory = false, historySelected = true
    var selectedExtensions = Set<String>()
    var passwordCount = 0, signInCount = 0
    var source: String? = "Synthetic"
    var selectedHistory = [ImportedProfile(folder: "Work", name: "Synthetic Work")]
    var historyBatches: [String: PiHistoryBatch]
    var parts: Set<PiHistoryPart> = [.browser]
    func historyParts(for folder: String) -> Set<PiHistoryPart> { parts }
}

@main @MainActor private enum Linked {
    typealias H = PiSidebarHistory
    static let fm = FileManager.default
    static let marker = "https://approved.example/"
    static var directory: URL { AppPaths.file(WholeHistoryImport.folder) }
    static func names() -> [String] { (try? fm.contentsOfDirectory(atPath: directory.path)) ?? [] }
    static func check(_ ok: Bool, _ why: String) { precondition(ok, why) }

    static func fixture(_ store: SidebarStore) throws -> LinkReview {
        let work = store.createProfile(name: "Work")
        store.save()
        store.flushSaves()
        let root = AppPaths.file("fixture")
        let folder = root.appendingPathComponent("Work")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let history = folder.appendingPathComponent("History")
        var db: OpaquePointer?
        check(sqlite3_open(history.path, &db) == SQLITE_OK, "open synthetic source")
        let sql = """
            CREATE TABLE urls(url TEXT,title TEXT,visit_count INTEGER,typed_count INTEGER,last_visit_time INTEGER,hidden INTEGER);
            INSERT INTO urls VALUES ('\(marker)','Original',7,3,13420000000200123,0);
            INSERT INTO urls VALUES ('https://hidden.example/','Hidden',2,1,13420000000200123,1);
            """
        check(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK && sqlite3_close(db) == SQLITE_OK, "synthetic history")
        let batch = PiHistoryBatch.read(dataDir: root, folder: "Work", kind: .chromium, parts: [.browser])
        check(batch.browserCount == 1, "review counts")
        // No subsequent read of the source may influence the approved spool.
        try Data("unreviewed".utf8).write(to: history, options: .atomic)
        var plan = ImportPlan(source: "Synthetic")
        let repeatTab = ImportedItem(pageTitle: "Keep both", url: "https://same.example/")
        plan.spaces = [ImportedSpace(piSourceID: "test.0", title: "From Source", emoji: "", theme: nil,
                                     today: [repeatTab, repeatTab], profile: ImportedProfile(folder: "Work", name: "Work"))]
        plan.archive = [ImportedArchiveEntry(pageTitle: "Archive", url: "https://archive.example/",
                                             archivedAt: Date(timeIntervalSince1970: 1600000000), reason: .manual)]
        plan.piReviewedArchive = true
        plan.piDestinations = ["Work": .existing(work.directoryName)]
        return LinkReview(store: store, selection: plan, historyBatches: ["Work": batch])
    }

    static func main() throws {
        guard AppPaths.supportDir.path.contains("/pi-history-link."), CommandLine.arguments.count == 2 else { exit(3) }
        let phase = CommandLine.arguments[1]
        let store = AppComposition(clock: ManualScheduler()).store
        store.waitForSecondaryLoad()
        let q = SidebarStore.wholeHistory
        func unchanged() {
            check(store.orderedSpaces.count == 1 && store.profiles.count == 1 && store.allTabs().isEmpty, "pre-import graph")
            check(store.archive.isEmpty && store.integrityProblems().isEmpty && !H.hasPending, "pre-import archive")
        }
        func committed() {
            check(store.orderedSpaces.count == 2 && store.allTabs().count == 2, "one space and two intentional tabs")
            check(store.archive.count == 1 && store.orderedSpaces.last?.profileID == store.profiles.first?.id, "archive and mapping")
            check(store.integrityProblems().isEmpty && store.history[marker] == nil, "no command bar side effect")
        }
        if phase == "clean" {
            q.engine = { _,_,_,_ in fatalError("unapproved replay") }
            store.takeWholeHistory(atLaunch: true)
            check(names().isEmpty && !H.available && q.queue.isEmpty, "retired queue and journal")
            unchanged()
            return
        }
        if phase.hasPrefix("resume-") {
            var requests = 0
            q.engine = { file, query, path, reply in
                requests += 1
                check(path == store.profilePath(profile: store.profiles.first!.id), "wrong destination")
                let rows = SQLiteSnapshot(copying: file)!.rows(query)
                check(rows.count == 1 && rows.first?["url"] as? String == marker, "approved snapshot")
                reply(1)
            }
            store.takeWholeHistory(atLaunch: true)
            store.takeWholeHistory(atLaunch: true)
            let published = phase == "resume-published"
            check(requests == (published ? 1 : 0), "ambiguous or duplicate replay")
            if phase != "resume-staged" { committed() }
            check(H.hasPending == (phase == "resume-staged" || phase == "resume-saved"), "journal boundary")
            try H.undo(in: store)
            unchanged()
            check(names().isEmpty && q.accepted.isEmpty, "undo purged only owned files")
            print("PASS \(phase) verified recovery boundary and idempotent restart")
            return
        }
        var model = try fixture(store)
        let plan = model.selection
        let browser = H.browserJob(for: plan, in: store, profiles: model.selectedHistory,
                                   parts: model.historyParts(for:), batches: model.historyBatches)!
        let expected = H.revision(in: store)
        let target = directory.appendingPathComponent(browser.job.fileName)
        let part = target.appendingPathExtension("part")
        if phase == "review" {
            check(model.linkedHistoryReview && !H.available && names().isEmpty, "preview wrote data")
            func excluded(_ change: (inout LinkReview) -> Void) {
                var copy = model
                change(&copy)
                check(!copy.linkedHistoryReview, "unsupported option enrolled")
            }
            excluded { $0.firstRun = true }
            excluded { $0.passwordCount = 1 }
            excluded { $0.signInCount = 1 }
            excluded { $0.selectedExtensions.insert("private") }
            excluded { $0.parts.insert(.timeline) }
            excluded { $0.parts.insert(.typed) }
            excluded { $0.parts.insert(.visits) }
            excluded { $0.historySelected = false }
            excluded { $0.selection.settings.showToolbar = true }
            excluded { $0.reviewingHistory = true }
            excluded { $0.historyBatches = [:] }
            excluded { $0.selectedHistory.append(ImportedProfile(folder: "Other", name: "Other")) }
            excluded { $0.selection.piDestinations["Work"] = .create }
            excluded { $0.selection.piDestinations["Work"] = .existing("Removed") }
            excluded { $0.selection.piDestinations["Work"] = .skip }
            model.selection.piDestinations["Work"] = .existing("Default")
            check(model.linkedHistoryReview, "explicit Default target")
            do { _ = try H.stage(plan, in: store, expected: expected, freeBytes: 0, browser: browser); fatalError("low space") }
            catch H.Failure.full {}
            unchanged()
            print("PASS preview stayed read-only, scoped Default and Work, rejected 15 unsupported choices and low capacity")
            return
        }
        if phase == "denied" {
            try Data("block".utf8).write(to: directory)
            do { _ = try H.commit(plan, in: store, expected: expected, browser: browser); fatalError("queue unavailable") }
            catch H.Failure.persistence {}
            check(try Data(contentsOf: directory) == Data("block".utf8), "overwrote unrelated file")
            try fm.removeItem(at: directory)
            unchanged()
            print("PASS queue staging failure preceded all sidebar writes")
            return
        }
        if phase == "stale" {
            var changed = plan
            changed.piDestinations["Work"] = .existing("Default")
            do { _ = try H.commit(changed, in: store, expected: expected, browser: browser); fatalError("target changed") }
            catch H.Failure.stale {}
            unchanged()
            print("PASS mismatched history and sidebar targets stopped before mutation")
            return
        }
        if phase == "damaged" {
            try H.save(before: store.document, after: store.document, sources: ["previous"])
        }
        do {
            _ = try H.commit(plan, in: store, expected: expected, browser: browser) { step in
                if step == .staged {
                    let mode = try! fm.attributesOfItem(atPath: part.path)[.posixPermissions] as! NSNumber
                    check(mode.intValue == 0o600 && names() == [part.lastPathComponent], "private staged copy")
                    if phase == "staged" { _exit(92) }
                }
                if step == .saved {
                    if phase == "saved" { _exit(92) }
                    if phase == "damaged" { try! Data("corrupt".utf8).write(to: part) }
                }
                if step == .finalized, phase == "finalized" {
                    check(!H.hasPending && H.available && names() == [part.lastPathComponent], "inert before publication")
                    _exit(92)
                }
                if step == .published, phase == "published" { _exit(92) }
            }
        } catch {
            guard phase == "damaged" else { throw error }
            unchanged()
            check(names().isEmpty && H.previousSources == ["previous"], "previous receipt lost")
            try H.discard()
            print("PASS corrupted staging after sidebar persistence rolled back the sidebar, archive and prior checkpoint")
            return
        }
        committed()
        check(names() == [browser.job.fileName], "one job only")
        var reply: (@MainActor (Int) -> Void)?
        q.engine = { _,_,_,_ in fatalError("wrong engine") }
        if phase == "active" {
            q.connectBrowser { _,_,_,callback in reply = callback }
            store.takeWholeHistory()
            let limit = Date().addingTimeInterval(5)
            while reply == nil && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            check(reply != nil && q.active == browser.job, "running job")
        } else if phase == "accepted" {
            q.engine = { _,_,_,callback in callback(1) }
            store.takeWholeHistory()
            check(q.accepted == [browser.job], "acknowledgement retained")
        } else { check(phase == "waiting", "unknown mode") }
        let other = WholeHistoryImport.Job(profile: nil)
        try browser.snapshot.enqueue(other, in: directory)
        q.deferred.insert(other)
        if phase == "waiting" { store.refreshBrowserHistoryQueue() }
        try H.undo(in: store)
        reply?(1)
        unchanged()
        check(names() == [other.fileName] && q.accepted.isEmpty && !q.taking && q.deferred == [other],
              "other job changed or late callback accepted")
        try fm.removeItem(at: directory.appendingPathComponent(other.fileName))
        print("PASS \(phase) scoped undo preserved another job and dropped stale callbacks")
    }
}
