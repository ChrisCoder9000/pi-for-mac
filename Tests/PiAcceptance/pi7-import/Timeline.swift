import Foundation

@MainActor
enum TimelineChecks {
    static func run(_ phase: String, _ store: SidebarStore, _ source: URL, _ work: UUID) async throws {
        let stamp: Int64 = 13420000000200123
        func batch(_ folder: String, _ parts: Set<PiHistoryPart> = [.timeline]) -> PiHistoryBatch {
            PiHistoryBatch.read(dataDir: source, folder: folder, kind: .chromium, parts: parts)
        }
        func expect(_ value: Bool, _ label: String) {
            precondition(value, label)
        }
        typealias Timeline = PiVisitTimeline
        switch phase {
        case "timeline":
            let separate = batch("Events", [.browser])
            expect(separate.timeline == nil && separate.browserCount == 2, "aggregate-only source")
            let review = batch("Events")
            expect(review.browserSnapshot == nil && review.visits.isEmpty && review.typed.isEmpty, "timeline read alone")
            expect(!batch("Broken").readable && !batch("Default").readable, "no synthetic visit reconstruction")
            let both = batch("Events", [.timeline, .browser])
            expect(both.summary([.timeline, .browser]).contains("3 dated visits"), "preview")
            let snapshot = review.timeline!
            expect(snapshot.count == 3 && snapshot.skipped == 3, "filtered visits")
            try Data("Changed after approval".utf8).write(to: source.appendingPathComponent("Events/History"))
            expect(try await Timeline.apply(snapshot, to: nil) == 3, "default import")
            expect(try await Timeline.apply(snapshot, to: work) == 3, "other profile")
            expect(try await Timeline.apply(snapshot, to: nil) == 0, "retry")
            let home = try await Timeline.read(profile: nil)
            expect(home.entries.map(\.stamp) == [stamp,stamp,stamp-1000000], "microsecond timestamps")
            expect(home.entries.map(\.typed) == [true,true,false], "typed transition markers")
            expect(home.batches.count == 1 && home.batches.first?.count == 3, "one undo receipt")
            expect(try Timeline.undo(home.batches[0].id, profile: work) == 0, "wrong target")
            let firefox = PiHistoryBatch.read(dataDir: source, folder: "Default", kind: .firefox, parts: [.timeline])
            expect(firefox.timeline?.count == 2, "visible Firefox visits")
            expect(try await Timeline.apply(firefox.timeline!, to: work) == 2, "Firefox import")
            let fox = try await Timeline.read(profile: work, search: "FOX")
            expect(fox.entries.map(\.stamp) == [stamp,stamp-7] && fox.entries.map(\.typed) == [true,false], "Firefox epoch and typed events")
            expect(try await Timeline.read(profile: nil, search: "FOX").entries.isEmpty, "profile isolation")
            let mode = try FileManager.default.attributesOfItem(atPath: Timeline.file.path)[.posixPermissions] as? NSNumber
            expect(mode?.intValue == 0o600, "private file")
            print("PASS approved Chromium and Firefox events preserved microseconds, typed flags, simultaneous visits, profile isolation, private storage and exact retry")
        case "timeline-interrupt":
            _ = try await Timeline.apply(batch("Bulk").timeline!, to: work)
            fatalError("Test reader did not hold the commit")
        case "timeline-recover":
            let old = try await Timeline.read(profile: work)
            expect(old.entries.count == 5 && old.batches.count == 2, "atomic rollback")
            let more = batch("Bulk").timeline!
            expect(try await Timeline.apply(more, to: work) == 503, "replay only unseen rows")
            expect(try await Timeline.apply(more, to: work) == 0, "retry empty")
            let first = try await Timeline.read(profile: work)
            let second = try await Timeline.read(profile: work, page: 1)
            expect(first.entries.count == 50 && first.more && second.entries.count == 50, "pagination")
            expect(Set(first.entries.map(\.id)).isDisjoint(with: second.entries.map(\.id)), "nonoverlapping pages")
            expect(first.batches.count == 3 && first.batches[0].count == 503, "receipt survived interruption")
            let home = try await Timeline.read(profile: nil)
            expect(try Timeline.undo(home.batches[0].id, profile: nil) == 3, "selective undo")
            expect(try Timeline.undo(home.batches[0].id, profile: nil) == 0, "repeat undo")
            store.clearHistory(.since(ImportedTypedHistory.chromiumDate(stamp - 500000)), profile: work)
            let kept = try await Timeline.read(profile: work)
            expect(kept.batches.map(\.count).sorted() == [1,503], "range preserved older visits")
            expect(try Timeline.undo(first.batches[0].id, profile: work) == 503, "undo after range deletion")
            print("PASS interrupted import rolled back, added 503 missing visits once, paginated, restored Default and kept earlier Work events after scoped clear and undo")
        case "timeline-restart":
            expect(try await Timeline.read(profile: nil).entries.isEmpty, "Default stayed empty")
            let workRows = try await Timeline.read(profile: work)
            expect(workRows.entries.map(\.stamp) == [stamp-1000000], "kept prior visit")
            print("PASS fresh process retained unrelated visitor data and no undone visits reappeared")
        case "timeline-clear":
            store.deleteHistoryPage("https://alpine.example/", profile: work)
            expect(try await Timeline.read(profile: work).batches.isEmpty, "page deletion cleared receipts")
            print("PASS page deletion removed the final event and its receipt")
            let raw = try Data(contentsOf: Timeline.file)
            for needle in ["https://alpine.example/", "https://other.example/", "Source Alpine"] {
                expect(raw.range(of: Data(needle.utf8)) == nil, "erased visit leaked into SQLite free space")
            }
            print("PASS deleted event URLs and titles absent from the raw timeline database")
        case "timeline-privacy":
            let q = SidebarStore.wholeHistory
            let snapshot = batch("Bulk", [.browser])
            let home = ImportHistorySource(folder: "Bulk", profile: nil)
            let other = ImportHistorySource(folder: "Bulk", profile: work)
            let queue = AppPaths.file(WholeHistoryImport.folder)
            var outcomes: [Int] = []
            store.queueBrowserHistory(userData: source, sources: [home, other], kind: .chromium,
                                      reviewed: ["Bulk": snapshot]) { outcomes.append($0) }
            // Both the published and still-copying jobs must observe this erase.
            store.deleteHistoryPage("https://alpine.example/", profile: nil)
            store.clearHistory(.allTime, profile: work)
            for _ in 0..<300 where q.copying > 0 { try await Task.sleep(nanoseconds: 20_000_000) }
            store.refreshBrowserHistoryQueue(atLaunch: true)
            expect(q.queue.count == 1 && q.queue[0].profile == nil, "other profile cancelled")
            expect(outcomes == [WholeHistoryHandoff.stopped], "one cancellation acknowledged")
            let file = queue.appendingPathComponent(q.queue[0].fileName)
            let saved = try Data(contentsOf: file)
            expect(saved.range(of: Data("alpine.example".utf8)) == nil, "deleted page in waiting spool")
            let rows = SQLiteSnapshot(copying: file)!.rows(WholeHistoryImport.engineQuery)
            expect(rows.count == 1 && rows.first?["url"] as? String == "https://subframe.example/", "preserved other URL")
            var answer: (@MainActor (Int) -> Void)?
            q.engine = { _, _, _, reply in answer = reply }
            store.takeWholeHistory()
            expect(q.active != nil && answer != nil, "active job")
            store.clearHistory(.allTime, profile: nil)
            expect(!FileManager.default.fileExists(atPath: file.path), "no retry file for cleared active profile")
            answer?(-2)
            expect(!q.taking && q.queue.isEmpty && q.deferred.isEmpty && q.erasures.isEmpty, "no requeue")
            print("PASS pending page erasure kept unrelated URL, cancelled only the cleared profile and blocked a deferred retry after in-flight deletion")
            let marker = "https://private-pages.example/"
            store.recordVisit(url: marker, title: "Transient", profile: nil)
            store.recordQuerySelection(query: "private-page-selection", url: marker)
            store.saveAll()
            for name in ["history.json.bak", "commandbar.json.bak"] {
                try Data(marker.utf8).write(to: AppPaths.file(name))
            }
            store.clearHistory(.allTime)
            for name in ["history.json.bak", "commandbar.json.bak", "pi-command-bar-undo.json"] {
                expect(!FileManager.default.fileExists(atPath: AppPaths.file(name).path), "obsolete backup retained")
            }
            print("PASS local history and ranking backup copies removed on privacy clear")
        case "timeline-privacy-restart":
            store.takeWholeHistory(atLaunch: true)
            expect(SidebarStore.wholeHistory.queue.isEmpty && !PiLearningImport.available, "pending retry survived privacy clear")
            for name in ["history.json", "commandbar.json", "history.json.bak", "commandbar.json.bak"] {
                if let bytes = try? Data(contentsOf: AppPaths.file(name)) {
                    expect(bytes.range(of: Data("private-pages.example".utf8)) == nil, "private URL survived clear")
                }
            }
            print("PASS cold restart found no deleted data in Pi's history, ranking, backup or retry files")
        case "timeline-undo-backup":
            let keyword = "synthetic-query-for-pi"
            let address = "https://alpine.example/"
            let pick = ImportedCommandBarPicks.Pick(query: keyword, url: address, selectedAt: nil, kind: .page)
            let mapped = ImportHistorySource(folder: "Other", profile: work)
            let result = try PiLearningImport.apply([(mapped, batch("Other", [.typed]))], picks: [pick], in: store)
            expect(result.typed == 1 && result.picks == 1, "fresh learning import")
            expect(PiLearningImport.available, "receipt")
            let undo = try PiLearningImport.undo(in: store)
            expect(undo.restored == 2 && !PiLearningImport.available, "undo both records")
            for name in ["history.json", "commandbar.json", "history.json.bak", "commandbar.json.bak"] {
                if let bytes = try? Data(contentsOf: AppPaths.file(name)) {
                    expect(bytes.range(of: Data("alpine.example".utf8)) == nil && bytes.range(of: Data(keyword.utf8)) == nil,
                           "undo retained a private URL or learned query")
                }
            }
            print("PASS undo removed imported suggestions, query, protected receipt and any prior on-disk copies")
        case "timeline-uncommitted":
            let q = SidebarStore.wholeHistory
            let snapshot = batch("Bulk", [.browser])
            let home = ImportHistorySource(folder: "Bulk", profile: nil)
            let other = ImportHistorySource(folder: "Bulk", profile: work)
            store.recordVisit(url: "https://alpine.example/", title: "Already here", profile: nil)
            var callbacks = 0
            q.engine = { _, _, _, reply in reply(1) } // one new URL, the other already existed
            store.queueBrowserHistory(userData: source, sources: [home, other], kind: .chromium,
                                      reviewed: ["Bulk": snapshot]) { value in
                precondition(value == 1)
                callbacks += 1
            }
            for _ in 0..<300 where q.copying > 0 { try await Task.sleep(nanoseconds: 20_000_000) }
            store.takeWholeHistory(atLaunch: true)
            expect(callbacks == 2 && q.accepted.count == 2 && q.queue.isEmpty, "no early acknowledgement replay")
            store.deleteHistoryPage("https://alpine.example/", profile: nil)
            store.clearHistory(.allTime, profile: work)
            expect(q.accepted.count == 1 && q.accepted.first?.profile == nil, "only uncleared profile retained")
            let file = q.acceptedFile(q.accepted.first!)
            let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
            expect(mode?.intValue == 0o600, "uncommitted job permissions")
            let bytes = try Data(contentsOf: file)
            expect(bytes.range(of: Data("alpine.example".utf8)) == nil, "earlier page survived deletion")
            print("PASS same-process acknowledgements stayed dormant and private, deleted prior address and cleared profile removed before a simulated interrupted shutdown")
        case "timeline-uncommitted-resume":
            let q = SidebarStore.wholeHistory
            var asked = 0
            q.engine = { file, sql, profile, reply in
                let rows = SQLiteSnapshot(copying: file)!.rows(sql)
                precondition(profile == nil && rows.count == 1 && rows.first?["url"] as? String == "https://subframe.example/")
                asked += 1
                reply(1)
            }
            store.takeWholeHistory(atLaunch: true)
            store.takeWholeHistory(atLaunch: true)
            expect(asked == 1 && q.accepted.count == 1, "interrupted acknowledgement replayed once")
            q.didShutDownEngine()
            expect(q.accepted.isEmpty, "accepted history removed after engine shutdown")
            print("PASS fresh process replayed only the remaining address once and retired the acknowledgement after engine shutdown")
        case "timeline-retired":
            store.takeWholeHistory(atLaunch: true)
            let files = try FileManager.default.contentsOfDirectory(atPath: AppPaths.file(WholeHistoryImport.folder).path)
            expect(files.isEmpty, "no acknowledged, active or transient job files after clean shutdown")
            print("PASS clean restart left zero pending jobs, receipt files or retry copies")
        default: fatalError("Unknown visit fixture")
        }
    }
}
