import Foundation

// The watcher's debug-only Desktop command is outside these test cases.
enum MediaScanner {
    static func url(_ folder: MediaLibrary.Folder) -> URL? { preconditionFailure("unexpected Desktop access") }
}

@MainActor
enum DownloadTransferTests {
    private static let fm = FileManager.default

    static func run(_ root: URL) async throws {
        let saved = ProcessInfo.processInfo.environment[DownloadsFolder.environmentKey]
        defer {
            if let saved { setenv(DownloadsFolder.environmentKey, saved, 1) }
            else { unsetenv(DownloadsFolder.environmentKey) }
        }
        retry(root)
        ambiguousControls()
        profileFilters()
        try watchdog(root)
        try await destinations(root.appendingPathComponent("destinations"))
        try folderTransfers(root.appendingPathComponent("tray"))
        try await watch(root.appendingPathComponent("watched"))
    }

    private static func retry(_ root: URL) {
        let clock = ManualScheduler()
        let history = DownloadHistory(clock: clock)
        let file = root.appendingPathComponent("retry.zip")
        func report(_ received: Int64, failed: Bool = false) {
            history.report(id: 1, name: failed ? "" : file.lastPathComponent, path: failed ? "" : file.path,
                           received: received, total: 1024, percent: -1, complete: false,
                           cancelled: false, failed: failed, now: clock.now)
        }
        report(0)
        clock.advance(by: 1)
        report(100)
        precondition(history.live[0].bytesPerSecond == 100)
        report(100, failed: true)
        let interrupted = history.live[0]
        precondition(interrupted.bytesPerSecond == nil && interrupted.name == file.lastPathComponent)
        precondition(!history.hasRunningDownloads && interrupted.path == file.path)
        clock.advance(by: 90)
        report(100)
        history.hide(.live(interrupted))
        precondition(history.hasRunningDownloads && history.live.count == 1, "stale Hide removed a retry")
        precondition(history.live[0].bytesPerSecond == nil && history.live[0].moved == clock.now)
        precondition(DownloadList.holdsBin(history.live, now: clock.now))
        clock.advance(by: 1)
        report(125)
        precondition(history.live[0].bytesPerSecond == 25)
        report(0)
        precondition(history.live[0].bytesPerSecond == nil)
        clock.advance(by: 1)
        report(10)
        precondition(history.live[0].bytesPerSecond == 10)
        clock.advance(by: 6)
        report(10)
        precondition(history.live[0].bytesPerSecond == nil, "stalled downloads should not show a growing ETA")
        clock.advance(by: 1)
        report(20)
        clock.advance(by: 1)
        report(30)
        precondition(history.live[0].bytesPerSecond == 10)
        report(10, failed: true)
        history.hide(.live(history.live[0]))
        precondition(history.live.isEmpty)
        print("PASS retry after interruption, stale Hide, stall interval, rollback and speed")
    }

    private static func ambiguousControls() {
        let history = DownloadHistory(clock: ManualScheduler())
        let first = PiTransferIndex.Origin(profile: "Default", incognito: false, webKit: false, rawID: 2)
        let second = PiTransferIndex.Origin(profile: "Work", incognito: false, webKit: false, rawID: 2)
        let row = history.transfers.record(first, running: true)
        precondition(history.canControl(row))
        let revision = history.controlRevision
        let unplaced = history.transfers.record(second, running: true)
        precondition(history.controlRevision != revision && !history.canControl(row))
        let blocked = history.controlRevision
        precondition(history.transfers.record(second, running: true) == unplaced)
        precondition(history.controlRevision == blocked && !history.canControl(unplaced))
        precondition(history.transfers.record(second, running: false) == unplaced)
        precondition(history.controlRevision != blocked && history.canControl(row))
        print("PASS unplaced profile collisions refresh controls without an additional visible row")
    }

    private static func profileFilters() {
        let history = DownloadHistory(clock: ManualScheduler())
        func report(_ profile: String, incognito: Bool = false, paused: Bool = false,
                    failed: Bool = false, cancelled: Bool = false) -> UInt32 {
            let origin = PiTransferIndex.Origin(profile: profile, incognito: incognito, webKit: false, rawID: 7)
            let row = history.transfers.record(origin, running: !failed && !cancelled)
            history.report(id: row, name: "same.pdf", path: "", received: 5, total: 10, percent: 50,
                           complete: false, cancelled: cancelled, failed: failed, paused: paused, incognito: incognito)
            return row
        }
        func rows(_ profiles: Set<String>, incognito: Bool = false, query: String = "") -> Set<UInt32> {
            var filter = DownloadFilter()
            filter.profiles = profiles
            return Set(history.library(query: query, incognito: incognito).compactMap { item in
                guard case .live(let transfer) = item, history.matches(item, filter: filter) else { return nil }
                return transfer.id
            })
        }
        let home = report("Default")
        let work = report("Work", paused: true)
        let privateWork = report("Work", incognito: true)
        precondition(Set([home, work, privateWork]).count == 3)
        precondition(rows(["Default"]) == [home])
        precondition(rows(["Work"], query: "SAME") == [work])
        precondition(rows(["Work"], query: "other").isEmpty)
        precondition(rows(["Work"], incognito: true) == [privateWork])
        precondition(rows(["Default"], incognito: true).isEmpty)
        precondition(report("Default", cancelled: true) == home)
        precondition(report("Work", failed: true) == work)
        precondition(rows(["Default"]) == [home] && rows(["Work"]) == [work])
        precondition(report("Work") == work)
        history.report(id: 99, name: "unknown", path: "", received: 1, total: 2, percent: 50,
                       complete: false, cancelled: false, failed: false)
        precondition(rows([]) == [home, work, 99])
        precondition(rows(["Default", "Work"]) == [home, work])
        var filter = DownloadFilter()
        filter.profiles = ["Default"]
        let legacy = DownloadHistory.Entry(id: UUID(), path: "legacy.pdf", date: Date())
        precondition(history.matches(.finished(legacy), filter: filter))
        filter.profiles = ["Work"]
        precondition(!history.matches(.finished(legacy), filter: filter))
        print("PASS Library profile filters preserve colliding IDs across pause, failure, cancel, retry and private windows")
    }

    private static func watchdog(_ root: URL) throws {
        let clock = ManualScheduler()
        let history = DownloadHistory(clock: clock)
        var ended = Set<UInt32>()
        let watchdog = DownloadWatchdog(history: history) { row, _, _ in
            ended.insert(row.id)
            history.removedByChrome(id: row.id, now: clock.now)
        }
        defer { watchdog.tearDown() }
        let names = ["link", "folder", "held.zip", "other.zip.CRDOWNLOAD", "larger.zip", "complete.zip"]
        for (index, name) in names.enumerated() {
            let file = root.appendingPathComponent(name)
            switch name {
            case "link": try fm.createSymbolicLink(at: file, withDestinationURL: root.appendingPathComponent("complete.zip"))
            case "folder": try fm.createDirectory(at: file, withIntermediateDirectories: false)
            default: try Data(repeating: 1, count: name == "larger.zip" ? 6 : 5).write(to: file)
            }
            let id = UInt32(index)
            history.report(id: id, name: name, path: file.path, received: 1, total: 5, percent: 20,
                           complete: false, cancelled: false, failed: false, now: clock.now)
            watchdog.report(id, active: true)
        }
        let partial = root.appendingPathComponent("held.zip.crdownload")
        try fm.createSymbolicLink(at: partial, withDestinationURL: root.appendingPathComponent("absent"))
        clock.advance(by: 8)
        precondition(ended == [5], "only a regular, exact-size final file should finish")
        try fm.removeItem(at: partial)
        clock.advance(by: 2)
        precondition(ended == [2, 5])
        print("PASS watchdog excludes partials, dangling neighbours, links, directories and older oversized files")
    }

    private static func destinations(_ folder: URL) async throws {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        setenv(DownloadsFolder.environmentKey, folder.path, 1)
        let partial = folder.appendingPathComponent("report.pdf.crdownload")
        try Data([1]).write(to: partial)
        try fm.createSymbolicLink(at: folder.appendingPathComponent("report (1).pdf"),
                                  withDestinationURL: folder.appendingPathComponent("absent"))
        let history = DownloadHistory.shared
        let live = folder.appendingPathComponent("report (2).pdf")
        history.report(id: 37, name: live.lastPathComponent, path: live.path, received: 0, total: 10, percent: 0,
                       complete: false, cancelled: false, failed: false, paused: true)
        var answers = [String]()
        for profile in [nil, "/Profile 1"] {
            DownloadDestinations.destination(profilePath: profile, suggestedName: "report.pdf") { url in
                answers.append(url?.lastPathComponent ?? "cancelled")
            }
        }
        try await wait("simultaneous name requests") { answers.count == 2 }
        precondition(Set(answers) == ["report (3).pdf", "report (4).pdf"])
        let bytes = try Data(contentsOf: partial)
        precondition(bytes == Data([1]))
        history.removedByChrome(id: 37)
        let free = await withCheckedContinuation { continuation in
            DownloadDestinations.destination(profilePath: nil, suggestedName: "report.pdf") { continuation.resume(returning: $0) }
        }
        precondition(free?.path == live.path)
        print("PASS naming preserves Chromium partials, dangling links, paused targets and simultaneous requests")
    }

    private static func folderTransfers(_ folder: URL) throws {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        func path(_ name: String) -> URL { folder.appendingPathComponent(name) }
        let time = Date(timeIntervalSinceReferenceDate: 700_000_000)
        func write(_ name: String, _ seconds: Double, empty: Bool = false) throws {
            try (empty ? Data() : Data([7, 8])).write(to: path(name))
            try fm.setAttributes([.modificationDate: time.addingTimeInterval(seconds)], ofItemAtPath: path(name).path)
        }
        func list() -> [String] {
            DownloadsFolderWatcher.newest(in: folder.path, hidden: [path("user-hidden").path])
                .map { ($0.path as NSString).lastPathComponent }
        }
        try write("movie.part", 1)
        try write("page.download", 2)
        try write("report", 3, empty: true)
        try write("report.part", 4)
        try write("backup", 5, empty: true)
        try write("backup.crdownload", 6)
        try write("other.CRDOWNLOAD", 7)
        try write("user-hidden", 8)
        try write(".dot", 9)
        try write("empty", 10, empty: true)
        try write("Résumé.pdf", 11)
        try write("edited", 11)
        try fm.createSymbolicLink(at: path("empty.part"), withDestinationURL: path("movie.part"))
        try fm.createDirectory(at: path("Safari.DOWNLOAD"), withIntermediateDirectories: false)
        try write("Safari.DOWNLOAD/unfinished", 30)
        try fm.createDirectory(at: path("Photos"), withIntermediateDirectories: false)
        try write("Photos/nested", 31)
        try fm.setAttributes([.modificationDate:time.addingTimeInterval(12)],ofItemAtPath:path("Photos").path)
        let finished = ["Photos", "Résumé.pdf", "edited", "empty", "page.download", "movie.part"]
        precondition(list() == finished, "temporary transfer or hidden file leaked into tray")
        try fm.removeItem(at: path("report.part"))
        try write("report", 20)
        try fm.moveItem(at: path("Safari.DOWNLOAD"), to: path("Completed"))
        try fm.setAttributes([.modificationDate:time.addingTimeInterval(19)],ofItemAtPath:path("Completed").path)
        precondition(list() == ["report", "Completed"] + finished, "completed files did not reappear by date")
        for i in 0..<32 { try write("f-\(i)", Double(50+i)) }
        precondition(list() == (12...31).reversed().map { "f-\($0)" }, "bounded recent-file order")
        print("PASS real top-level scan, transfer pairs, standalone suffixes, packages, completion, tie order, symlinks and 20-row cap")
    }

    private static func watch(_ folder: URL) async throws {
        setenv(DownloadsFolder.environmentKey, folder.path, 1)
        let clock = ManualScheduler()
        let store = SidebarStore(clock: clock)
        let watcher = DownloadsFolderWatcher()
        watcher.start(store: store, scheduler: clock)
        func names() -> Set<String> { Set(DownloadHistory.shared.folder.map(\.name)) }
        watcher.wanted() // Not present at first hover.
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        for name in [".hidden", "big.zip.crdownload", "video.CRDOWNLOAD", "sample.part", "movie.download"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        let nested = folder.appendingPathComponent("nested")
        try fm.createDirectory(at: nested, withIntermediateDirectories: false)
        try Data().write(to: nested.appendingPathComponent("child"))
        try fm.createSymbolicLink(at: folder.appendingPathComponent("link"), withDestinationURL: nested)
        watcher.wanted()
        try await wait("retry first hover") { names() == ["sample.part", "movie.download", "nested"] }
        store.settings.mediaHidden.append(folder.appendingPathComponent("sample.part").path)
        try await wait("hidden file") { names() == ["movie.download", "nested"] }

        func settle(_ label: String, expected: Set<String>) async throws {
            try await wait(label) {
                clock.advance(by: 0.4)
                return names() == expected
            }
        }
        try Data().write(to: folder.appendingPathComponent("first"))
        try await settle("watch after initially absent directory", expected: ["movie.download", "nested", "first"])
        try fm.moveItem(at: folder, to: folder.appendingPathExtension("previous"))
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data().write(to: folder.appendingPathComponent("replacement"))
        try await settle("renamed folder replaced", expected: ["replacement"])
        try Data().write(to: folder.appendingPathComponent("another"))
        try await settle("replacement receives events", expected: ["replacement", "another"])
        try fm.removeItem(at: folder)
        try await settle("deletion clears folder", expected: [])
        print("PASS hover retry, suffixes, hidden files, nested files, links, rename, reattachment and deletion")
    }

    private static func wait(_ label: String, until ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !ready() {
            precondition(ContinuousClock.now < deadline, "timed out waiting for \(label)")
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
