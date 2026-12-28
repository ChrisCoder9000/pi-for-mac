import AppKit

/// Puts what else is in the Downloads folder into the list that hovering the Library button opens, as Arc does
/// (`DownloadsFolderFeed`, #1747): the folder's top level, read off the main thread and again whenever something in it
/// is added, removed or renamed. Nothing reads the folder at launch, so a launch asks macOS for nothing (#757): the
/// first hover on the Library button, or the Library opened, starts it, and macOS asks then if Cra may not read
/// Downloads yet (as for the screenshot folder, ScreenshotWatcher.libraryOpened).
@MainActor
final class DownloadsFolderWatcher {
    static let shared = DownloadsFolderWatcher()

    private weak var store: SidebarStore?
    private var scheduler: Scheduler = LiveScheduler.shared
    private var source: DispatchSourceFileSystemObject?
    private var watched: URL?
    private var pending: ScheduledWork?
    private var reading = false
    private var readAgain = false

    /// Posted when the list's folder rows change, so a pointer already on the Library button opens the list (the first
    /// read lands after the hover began).
    static let changed = Notification.Name("CraDownloadsFolderChanged")

    func start(store: SidebarStore, scheduler: Scheduler? = nil) {
        guard self.store == nil else { return }
        self.store = store
        self.scheduler = scheduler ?? LiveScheduler.shared
        // Hide from Cra keeps a file off the list, here as on Library ▸ Media: read again without it.
        observeChanges(of: { [weak store] in store?.settings.mediaHidden ?? [] }) { [weak self] _ in
            if self?.watched != nil { self?.read() }
        }
    }

    /// The list may show now: the first time, watch the folder; each time, read it, since the folder's watch hears
    /// files come, go and be renamed, not a file changed where it is, and the list is ordered by that date.
    func wanted() {
        let folder = DownloadsFolder.current
        guard store != nil else { return }
        if source == nil || watched?.path != folder.path { watch(folder) }
        read()
    }

    private func watch(_ folder: URL) {
        pending?.cancel()
        pending = nil
        source?.cancel()
        source = nil
        watched = folder
        let fd = open(folder.path, O_EVTONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else {
            CraLog.note("downloads folder: can't watch \(folder.path) (\(String(cString: strerror(errno))))")
            return
        }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .revoke], queue: .main)
        s.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let current = self.source, current.handle == fd else { return }
                // A file descriptor follows a renamed folder. Reopen the original path
                // after the burst, or try again on the next hover if it is still gone.
                if !current.data.isDisjoint(with: [.rename, .delete, .revoke]) {
                    current.cancel()
                    self.source = nil
                    self.watched = nil
                    self.publish([])
                }
                // A download or a copy writes in bursts: one read once it settles.
                self.pending?.cancel()
                self.pending = self.scheduler.after(0.3) { [weak self] in self?.wanted() }
            }
        }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
    }

    private func read() {
        guard let store, let folder = watched else { return }
        if reading { readAgain = true; return }
        reading = true
        let hidden = Set(store.settings.mediaHidden)
        let scan = Task.detached(priority: .utility) { Self.newest(in: folder.path, hidden: hidden) }
        Task {
            let files = await scan.value
            reading = false
            // Don't restore a hidden row or publish a stale scan after a folder swap.
            if readAgain { readAgain = false; read(); return }
            guard watched == folder, hidden == Set(store.settings.mediaHidden) else { return }
            publish(files)
        }
    }

    private func publish(_ files: [DownloadsFolderFeed.File]) {
        let rows = DownloadsFolderFeed.entries(files)
        guard rows != DownloadHistory.shared.folder else { return }
        DownloadHistory.shared.folder = rows
        CraLog.note("downloads folder in the list: \(rows.count)")
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    /// The folder's top level, one name at a time (readdir, as MediaFolderScan reads Library ▸ Media's folders), each
    /// file or folder with the date it last changed. Links are left out, and so is what the Finder hides.
    nonisolated static func newest(in folder: String, hidden: Set<String>) -> [DownloadsFolderFeed.File] {
        var newest = DownloadsFolderFeed.Newest(hidden: hidden)
        guard let real = realpath(folder, nil) else { return [] }
        // The folder's path as given, so the rows' paths match the downloads' own (DownloadList.tray takes each file once).
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        let base = String(cString: real)
        free(real)
        guard let d = opendir(base) else { return [] }
        defer { closedir(d) }
        let directory = dirfd(d)
        // A standalone movie.part or page.download is a legitimate row in
        // Arc's tray. Distinguish an in-progress package or a paired transfer
        // using only top-level metadata. Never open a file or follow a link.
        func fileSize(_ name: String) -> off_t? {
            var sibling = stat()
            guard fstatat(directory, name, &sibling, AT_SYMLINK_NOFOLLOW) == 0,
                  sibling.st_mode & S_IFMT == S_IFREG else { return nil }
            return sibling.st_size
        }
        while let entry = readdir(d) {
            let type = entry.pointee.d_type
            guard type == DT_REG || type == DT_DIR || type == DT_UNKNOWN else { continue }
            let name = DirectoryEntry.name(entry)
            guard name != ".", name != ".." else { continue }
            autoreleasepool {
                let path = prefix + name
                guard newest.wants(path) else { return }
                var info = stat()
                guard fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                      [S_IFREG, S_IFDIR].contains(info.st_mode & S_IFMT),
                      info.st_flags & UInt32(UF_HIDDEN) == 0 else { return }
                let suffix = (name as NSString).pathExtension.lowercased()
                if info.st_mode & S_IFMT == S_IFDIR {
                    if suffix == "download" { return } // Safari's unfinished package.
                } else {
                    // Firefox can reserve a zero-byte destination beside its .part file.
                    if suffix == "part", fileSize((name as NSString).deletingPathExtension) == 0 { return }
                    if info.st_size == 0, fileSize(name + ".part") != nil || fileSize(name + ".crdownload") != nil { return }
                }
                let changed = info.st_mtimespec
                newest.add(.init(path: path, date: Date(timeIntervalSince1970: Double(changed.tv_sec) + Double(changed.tv_nsec) / 1e9)))
            }
        }
        return newest.files
    }

    /// For scenarios: a file (a name ending in "/" makes a folder) in the test run's own Downloads folder, or with
    /// "-<name>" deleted again. Only in a test run, never the real Downloads.
    /// `onDesktop` puts it on the Desktop of the run's throwaway home, never the real one.
    static func writeTestFile(named name: String, onDesktop: Bool = false) {
        let environment = ProcessInfo.processInfo.environment
        guard environment[DownloadsFolder.environmentKey] != nil, !onDesktop || environment["CFFIXED_USER_HOME"] != nil,
              let folder = onDesktop ? MediaScanner.url(.desktop) : DownloadsFolder.current else {
            CraLog.note("downloads folder file: not a test run"); return
        }
        let fm = FileManager.default
        let delete = name.hasPrefix("-")
        let clean = String(delete ? name.dropFirst() : Substring(name))
        let url = folder.appendingPathComponent((clean as NSString).lastPathComponent, isDirectory: clean.hasSuffix("/"))
        if delete {
            try? fm.removeItem(at: url)
        } else if clean.hasSuffix("/") {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        } else {
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // A .png is a real picture, 32 x 24, for what copies one (library-copies-picture-and-file).
            let picture = url.pathExtension == "png" ? NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 24, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:]) : nil
            fm.createFile(atPath: url.path, contents: picture ?? Data("Cra".utf8))
        }
        CraLog.note("downloads folder file: \(name)")
    }
}
