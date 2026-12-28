import Foundation
import SQLite3

/// Real delivery adapter and SQLite statements, with a controllable Chromium
/// callback. Every URL and job here belongs to the disposable test root.
@MainActor
enum HistoryDeliveryChecks {
    struct Batch {
        let path: String?
        let urls: [String]
        let reply: @MainActor (Int) -> Void
    }

    static func run(_ phase: String, _ store: SidebarStore, _ source: URL, _ work: UUID) async throws {
        let q = SidebarStore.wholeHistory
        let folder = AppPaths.file(WholeHistoryImport.folder)
        let fm = FileManager.default
        let snapshot = PiHistoryBatch.read(dataDir: source, folder: "Delivery", kind: .chromium, parts: [.browser]).browserSnapshot!
        let expected = (0..<1021).reversed().map { "https://delivery.example/\($0)" }
        precondition(snapshot.count == expected.count)
        var calls: [Batch] = []
        var outcomes: [Int] = []
        q.connectBrowser { file, sql, path, reply in
            let rows = SQLiteSnapshot(copying: file)!.rows(sql)
            let urls = rows.map { $0["url"] as! String }
            precondition(urls.count < 500 && urls.count <= PiHistoryDelivery.batchSize)
            calls.append(Batch(path: path, urls: urls, reply: reply))
        }
        func add(_ profile: UUID?) throws -> WholeHistoryImport.Job {
            let job = WholeHistoryImport.Job(profile: profile)
            try snapshot.enqueue(job, in: folder)
            q.reviewedJobs[job.fileName] = { outcomes.append($0) }
            return job
        }
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<500 where !condition() { try await Task.sleep(nanoseconds: 10_000_000) }
            precondition(condition(), "Expected delivery state did not arrive")
        }
        func files() -> [String] {
            (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        }
        switch phase {
        case "delivery-stop":
            let pending = try add(nil)
            store.takeWholeHistory()
            precondition(q.canStop(pending) && store.stopBrowserHistory(pending))
            precondition(!q.taking && files().isEmpty && calls.isEmpty)
            let job = try add(nil)
            let previous = store.history
            store.takeWholeHistory()
            try await wait { calls.count == 1 }
            precondition(calls[0].urls == Array(expected.prefix(PiHistoryDelivery.batchSize)))
            let other = try add(work)
            store.refreshBrowserHistoryQueue()
            let stale = calls[0].reply
            stale(calls[0].urls.count)
            try await wait { calls.count == 2 }
            stale(-2)
            precondition(q.active == job && q.canStop(job))
            precondition(store.stopBrowserHistory(job) && !store.stopBrowserHistory(job))
            precondition(q.active == other && files() == [other.fileName])
            calls[1].reply(-2)
            calls[1].reply(1)
            try await wait { calls.count == 3 }
            precondition(calls[2].path == store.profilePath(profile: work))
            store.clearHistory(.allTime, profile: work)
            calls[2].reply(1)
            try await Task.sleep(nanoseconds: 50_000_000)
            precondition(calls.count == 3 && q.accepted.isEmpty && q.deferred.isEmpty && !q.taking)
            precondition(files().isEmpty && q.reviewedJobs.isEmpty && outcomes == Array(repeating: WholeHistoryHandoff.revoked, count: 3))
            precondition(store.history == previous)
            print("PASS pending stop, second-batch stop and independent profile privacy clear rejected stale, duplicate and deferred callbacks")
        case "delivery-filter":
            store.takeWholeHistory(atLaunch: true)
            precondition(!q.taking && files().isEmpty)
            let job = try add(nil)
            store.takeWholeHistory()
            try await wait { calls.count == 1 }
            let file = folder.appendingPathComponent(job.fileName)
            var reader: OpaquePointer?
            defer { sqlite3_close(reader) }
            // Hold a read lock on the old file like Chromium's active statement.
            precondition(sqlite3_open_v2(file.path, &reader, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
            precondition(sqlite3_exec(reader, "BEGIN; SELECT url FROM pages LIMIT 1", nil, nil, nil) == SQLITE_OK)
            let removed = expected[650]
            store.deleteHistoryPage(removed, profile: nil)
            precondition(q.active == job && q.erasures.isEmpty)
            let bytes = try Data(contentsOf: file)
            precondition(bytes.range(of: Data(removed.utf8)) == nil)
            calls[0].reply(calls[0].urls.count)
            for i in 1...2 {
                try await wait { calls.count == i + 1 }
                calls[i].reply(calls[i].urls.count)
            }
            try await wait { !q.taking }
            precondition(calls.flatMap(\.urls) == expected.filter { $0 != removed })
            precondition(outcomes == [1020] && q.accepted == [job] && files().count == 1)
            q.didShutDownEngine()
            precondition(files().isEmpty)
            print("PASS targeted erasure during an open SQLite read preserved all 1,020 other URLs in newest-first order")
        case "delivery-retry":
            let job = try add(nil)
            store.takeWholeHistory()
            try await wait { calls.count == 1 }
            calls[0].reply(3)
            try await wait { calls.count == 2 }
            calls[1].reply(-2)
            precondition(q.deferred == [job] && q.partial[job] == 3 && outcomes.isEmpty)
            store.retryBrowserHistory(job)
            for i in 2...4 {
                try await wait { calls.count == i + 1 }
                calls[i].reply(0)
            }
            try await wait { !q.taking }
            precondition(outcomes == [3] && q.accepted == [job] && q.partial.isEmpty)
            precondition(calls.dropFirst(2).flatMap(\.urls) == expected)
            q.didShutDownEngine()
            precondition(files().isEmpty)
            print("PASS partial acknowledgement and zero-add retry retained a private recovery copy until clean shutdown")
        case "delivery-quit", "delivery-interrupt":
            let job = phase == "delivery-quit" ? try add(nil) : WholeHistoryImport.Job(fileName: files().first!)!
            store.takeWholeHistory(atLaunch: true)
            try await wait { calls.count == 1 }
            precondition(calls[0].urls == Array(expected.prefix(PiHistoryDelivery.batchSize)))
            calls[0].reply(4)
            try await wait { calls.count == 2 }
            if phase == "delivery-quit" {
                q.didShutDownEngine()
                calls[1].reply(4)
                try await Task.sleep(nanoseconds: 30_000_000)
                precondition(calls.count == 2 && !q.taking)
            }
            precondition(outcomes.isEmpty && files() == [job.fileName])
            if phase == "delivery-interrupt" {
                // The isolated parent kills only this child once a real
                // second statement has run and its callback is still held.
                let marker = folder.deletingLastPathComponent().appendingPathComponent("delivery-started")
                try Data(job.fileName.utf8).write(to: marker, options: .atomic)
                try await Task.sleep(nanoseconds: 20_000_000_000)
                fatalError("Expected the test parent to interrupt delivery")
            }
            print("PASS orderly shutdown retained the original spool after partial delivery with no final acknowledgement")
        case "delivery-resume":
            let job = WholeHistoryImport.Job(fileName: files().first!)!
            store.takeWholeHistory(atLaunch: true)
            let coincident = expected[99]
            var saved = Set(expected.prefix(4) + [coincident])
            for i in 0...2 {
                try await wait { calls.count == i + 1 }
                let count = calls[i].urls.filter { saved.insert($0).inserted }.count
                calls[i].reply(count)
            }
            try await wait { !q.taking }
            precondition(calls.flatMap(\.urls) == expected && saved == Set(expected))
            precondition(q.accepted == [job] && files().count == 1)
            q.didShutDownEngine()
            precondition(files().isEmpty)
            print("PASS cold replay started from the newest row after interruption, skipped existing URLs and retired the entire spool on shutdown")
        default: fatalError("Unknown delivery fixture")
        }
    }
}
