import AppKit
import CraEngine
import UniformTypeIdentifiers

/// Help ▸ Export Diagnostics…: a zip a user can attach to an issue or send by mail. Holds
/// Cra's and Chromium's logs (this launch and the last), the on-screen pages' state, the GPU
/// report, recent crash reports and the performance recorder's perf.json (GitHub #91).
/// Addresses are cut to their host and the home folder to `~`; with Settings ▸ Performance ▸
/// "Hide site names" recognized hosts become site-1, site-2… in every file.
/// Logs can include arbitrary third-party text. Review the archive before sharing.
@MainActor
enum Diagnostics {
    /// Asks where to save, unless `destination` is given (cra://debug?exportDiagnostics=<path>).
    static func export(windows: [MainWindowController], store: SidebarStore, to destination: URL? = nil) {
        CraLog.note("diagnostics export started")
        HitchMonitor.mark("diagnostics-export")
        collectPages(windows: windows, store: store) { pages in
            CraEngineRuntime.sendBrowserDevToolsMethod("SystemInfo.getInfo", params: "{}") { gpu, error in
                // The profile's size is measured off the main thread.
                PerfRecorder.exportFiles { perf, perfSites in
                    checkExtensions { extensions in
                        save(pages: pages, gpu: gpu ?? "{\"error\": \"\(error ?? "no answer")\"}", perf: perf, perfSites: perfSites,
                             extensions: extensions, store: store, to: destination)
                    }
                }
            }
        }
    }

    /// Which extensions' backgrounds answer, and each extension process's CPU over the time it took to ask.
    private static func checkExtensions(_ done: @escaping ([String]) -> Void) {
        let before = PerfProcessSampler.extensionProcesses(), start = Perf.now()
        ExtensionPulseCheck.report { answers in
            // Healthy backgrounds answer in milliseconds, too short to measure a process over.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let lines = answers + PerfProcessReading.lines(before: before, after: PerfProcessSampler.extensionProcesses(),
                                                               seconds: Double(Perf.now() - start) / 1e9)
                for l in lines { CraLog.note("diagnostics: \(l)") }
                done(lines)
            }
        }
    }

    private static func collectPages(windows: [MainWindowController], store: SidebarStore, completion: @escaping (String) -> Void) {
        var sections: [String] = []
        var pending: [(String, CraBrowser)] = []
        for (n, w) in windows.enumerated() {
            let m = w.browsers!
            var s = "Window \(n + 1)\(w.window?.isKeyWindow == true ? " (key)" : ""): \(m.runtimes.count) live pages, frame \(w.window.map { NSStringFromRect($0.frame) } ?? "-"), display \(PageProbe.refreshRate(w.window?.screen))\n"
            for id in m.visibleTabIDs {
                let item = store.item(id)
                let incognito = store.isIncognito(item: id)
                let saved = incognito ? "(incognito)" : item?.tab.map { CraLog.host($0.url) } ?? "(no tab)"
                guard let rt = m.runtime(for: id) else { s += "  on screen \(id.uuidString.prefix(8)): \(saved), no page\n"; continue }
                let page = incognito ? "(incognito)" : CraLog.host(rt.browser.currentURL)
                s += "  on screen \(id.uuidString.prefix(8)): sidebar \(saved), page \(page), loading=\(rt.browser.isLoading) \(PageProbe.viewState(rt))\n"
                if !incognito { pending.append(("  probe \(id.uuidString.prefix(8)): ", rt.browser)) }
            }
            s += "\n" + w.embeddedPagesDump()
            sections.append(s)
        }
        var probes: [String] = Array(repeating: "", count: pending.count)
        let group = DispatchGroup()
        for (i, (label, browser)) in pending.enumerated() {
            group.enter()
            PageProbe.run(browser) { probes[i] = label + $0; group.leave() }
        }
        group.notify(queue: .main) {
            completion(sections.joined(separator: "\n") + "\n" + probes.joined(separator: "\n") + "\n")
        }
    }

    private static func save(pages: String, gpu: String, perf: [(name: String, text: String)], perfSites: Set<String>,
                             extensions: [String], store: SidebarStore, to chosen: URL?) {
        let stamp: String = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH.mm"
            return f.string(from: Date())
        }()
        let name = "Pi Diagnostics \(stamp)"
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = staging.appendingPathComponent(name, isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        } catch { saveFailed(); return }
        var files: [String] = []
        var failed = false
        let home = NSHomeDirectory()
        var sites = store.settings.perfHidesSiteNames ? SiteNames(hosts: knownSites(store).union(perfSites)) : nil
        func write(_ text: String, _ file: String) {
            var out = DiagnosticsRedaction.redact(text, home: home)
            if sites != nil { out = sites!.apply(out) }
            do {
                try Data(out.utf8).write(to: folder.appendingPathComponent(file))
                files.append(file)
            } catch { failed = true }
        }

        CraLog.flush()
        write(summary(store: store, extensions: extensions), "summary.txt")
        write(pages, "pages.txt")
        write(gpu, "gpu.json")
        if perf.contains(where: { $0.name.hasPrefix("perf/") }) { try? fm.createDirectory(at: folder.appendingPathComponent("perf"), withIntermediateDirectories: true) }
        var hang = 0
        for (file, text) in perf {
            if ["perf.json", "perf/perf.json", "perf/blackbox.previous.json", "perf/history.json"].contains(file) {
                write(text, file)
            } else if file.hasPrefix("perf/hang-"), file.hasSuffix(".json") {
                hang += 1
                write(text, "perf/hang-\(hang).json")
            }
        }
        for (url, file) in [(CraLog.file, "cra.log"), (CraLog.previousFile, "cra.previous.log"),
                            (AppPaths.log, "chromium.log"), (CraLog.chromiumPreviousFile, "chromium.previous.log")] {
            if (try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])).map({
                $0.isRegularFile == true && $0.isSymbolicLink == false
            }) == true, let data = try? Data(contentsOf: url) { write(String(decoding: data, as: UTF8.self), file) }
        }
        // macOS writes one for Cra and for each helper (renderer, GPU) that crashed.
        let reports = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports", isDirectory: true)
        let weekAgo = Date().addingTimeInterval(-7 * 86400)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        let crashes = ((try? fm.contentsOfDirectory(at: reports, includingPropertiesForKeys: Array(keys))) ?? []).filter {
            guard DiagnosticsRedaction.isCraCrashReport($0.lastPathComponent),
                  let info = try? $0.resourceValues(forKeys: keys) else { return false }
            return info.isRegularFile == true && info.isSymbolicLink == false && (info.contentModificationDate ?? .distantPast) > weekAgo
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        if !crashes.isEmpty {
            try? fm.createDirectory(at: folder.appendingPathComponent("crashes"), withIntermediateDirectories: true)
            for (index, c) in crashes.enumerated() {
                if let data = try? Data(contentsOf: c) {
                    write(String(decoding: data, as: UTF8.self), "crashes/report-\(index + 1)." + c.pathExtension)
                }
            }
        }
        guard !failed else { saveFailed(); return }
        guard let destination = chosen ?? askWhere(name + ".zip", folder: folder, files: files, hidden: sites != nil) else { return }

        // Build separately. Cancellation or an interrupted compression must
        // never destroy an existing archive at the chosen destination.
        let archive = staging.appendingPathComponent("archive.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc", "--keepParent", folder.path, archive.path]
        let ended = ProcessExit(ditto)
        do {
            try ditto.run()
            ended.wait()
        } catch { saveFailed(); return }
        guard ditto.terminationStatus == 0 else { saveFailed(); return }
        do { try Data(contentsOf: archive, options: .mappedIfSafe).write(to: destination, options: .atomic) }
        catch { saveFailed(); return }
        CraLog.note("diagnostics exported (\(crashes.count) crash reports)")
        if chosen == nil { NSWorkspace.shared.activateFileViewerSelecting([destination]) }
    }

    /// Every site the zip can name: the log's, the sidebar's, the history's and the archive's
    /// (Chromium's log names the sites of the same tabs).
    private static func knownSites(_ store: SidebarStore) -> Set<String> {
        var hosts = CraLog.sitesSeen
        let urls = store.allTabs().compactMap { $0.tab?.url } + store.history.values.map(\.url)
            + store.archive.compactMap { $0.item.tab?.url }
        for u in urls { if let h = SiteNames.siteHost(of: u) { hosts.insert(h) } }
        // The proxy servers extensions set (summary.txt's Proxy section, cra.log).
        for c in ExtensionStore.shared.proxyControllers.values.joined() { hosts.formUnion(c.hosts) }
        return hosts
    }

    private static func saveFailed() {
        let alert = AppDialog(title: L10n.tr("Pi couldn’t save the diagnostics"), message: L10n.tr("Try another folder."))
        alert.runModal()
    }

    private static func askWhere(_ fileName: String, folder: URL, files: [String], hidden: Bool) -> URL? {
        let review = DiagnosticsPreview(folder: folder, files: files)
        let alert = NSAlert()
        alert.messageText = L10n.tr("Review diagnostics")
        alert.informativeText = (hidden ? L10n.tr("Recognized site names are hidden.") : L10n.tr("Site names are visible.")) + " " +
            L10n.tr("Logs may still contain private text. Inspect each file before saving. Pi won’t send this archive.")
        alert.accessoryView = review
        alert.addButton(withTitle: L10n.tr("Cancel"))
        let save = alert.addButton(withTitle: L10n.tr("Save ZIP…"))
        review.onSelectionChanged = { [weak save] anyIncluded in save?.isEnabled = anyIncluded }
        save.isEnabled = !review.included.isEmpty
        guard alert.runModal() == .alertSecondButtonReturn, !review.included.isEmpty else { return nil }
        // Only remove files from this export’s private staging folder. If an
        // exclusion fails, no ZIP may be offered, even at an existing path.
        do {
            for file in files where !review.included.contains(file) {
                try FileManager.default.removeItem(at: folder.appendingPathComponent(file))
            }
        } catch { saveFailed(); return nil }
        let panel = NSSavePanel()
        panel.title = L10n.tr("Export Diagnostics")
        panel.message = L10n.tr("Save a local archive of logs, performance data, page state and recent crash reports. Review the files for private information before sharing.")
        panel.nameFieldStringValue = fileName
        panel.allowedContentTypes = [.zip]
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func summary(store: SidebarStore, extensions: [String]) -> String {
        let info = Bundle.main.infoDictionary
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        let displays = NSScreen.screens.map { screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            return DisplayDiagnostics(width: Int(screen.frame.width), height: Int(screen.frame.height), scale: Int(screen.backingScaleFactor),
                                      maximumHz: screen.maximumFramesPerSecond,
                                      minimumHz: DisplayDiagnostics.hz(interval: screen.maximumRefreshInterval),
                                      builtIn: CGDisplayIsBuiltin(id) != 0, main: screen == NSScreen.screens.first)
        }
        // Chromium switches part of its window tracking off under Stage Manager (crbug 448103577).
        let stageManager = UserDefaults.standard.persistentDomain(forName: "com.apple.WindowManager")?["GloballyEnabled"] as? Bool ?? false
        var lines = [
            "Pi \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))",
            EngineVersion.label(chromium: CraEngineRuntime.chromiumVersion()),
            "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion), \(String(cString: model)), \(ProcessInfo.processInfo.physicalMemory >> 30) GB, \(ProcessInfo.processInfo.activeProcessorCount) cores",
            DisplayDiagnostics.summary(displays),
            "Stage Manager: \(stageManager ? "on" : "off")",
            // The sidebar goes opaque under it, like AppKit's materials (GitHub #156).
            "Reduce transparency: \(NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? "on" : "off"), increase contrast: \(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? "on" : "off")",
            "Running from: \(Bundle.main.bundleURL.deletingLastPathComponent().path == "/Applications" ? "Applications" : "other folder")",
            "Up for: \(Int(ProcessInfo.processInfo.systemUptime / 60)) min (Mac), \(Int(-(NSRunningApplication.current.launchDate ?? Date()).timeIntervalSinceNow / 60)) min (Pi)",
            "Embedded pages: \(EmbeddedPages.isEnabled), Chrome-style hosting: \(CraEngineRuntime.chromeHosting())",
            "Secure DNS: \(["automatic", "secure", "off"].first { $0 == CraEngineRuntime.secureDNSMode() } ?? "unknown")",
            "",
            "Spaces: \(store.spaces.count), profiles: \(store.profiles.count), tabs: \(store.allTabs().count)",
        ]
        // Sites the user listed (Developer Mode, Picture in Picture, link routes) are counted, not named.
        if let data = try? JSONEncoder().encode(store.settings),
           var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            // Collections can contain profile IDs, paths, custom search addresses,
            // filters and site lists. Retain counts, numeric flags and known
            // enum choices. Unknown text fields are private by default.
            let choices: Set<String> = [
                "autoArchive", "searchEngine", "defaultLinkDestination", "appLinks", "adBlocker",
                "tabSleepAfter", "websiteAppearance", "littleWindowArchiveAfter", "newTabOpens",
                "calendarMeetingLink", "sidebarDensity", "readerFont", "readerWidth",
                "readerTheme", "sidebarSide", "crashReports"
            ]
            for (key, value) in json {
                if let list = value as? [Any] { json[key] = list.count }
                else if let map = value as? [String: Any] { json[key] = map.count }
                else if let text = value as? String, !choices.contains(key) {
                    json[key] = !text.isEmpty
                }
            }
            if let pretty = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) {
                lines += ["", "Settings:", String(decoding: pretty, as: UTF8.self)]
            }
        }
        // Extensions with webRequest or declarativeNetRequest reset page loading when they start
        // (the blank restored tab fixed in 0.1.22), so their permissions are listed too.
        lines += ["", "Extensions:"]
        for (index, e) in ExtensionStore.shared.entries.enumerated() {
            let manifest = (try? Data(contentsOf: e.url.appendingPathComponent("manifest.json")))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let permissions = ((manifest?["permissions"] as? [Any]) ?? []).compactMap { $0 as? String }
                .filter { ["webRequest", "webRequestBlocking", "declarativeNetRequest", "declarativeNetRequestWithHostAccess",
                           "declarativeNetRequestFeedback", "proxy"].contains($0) }
            let off = ExtensionStore.chromiumProfiles().filter { e.isInstalled(inProfile: $0) && !e.isEnabled(inProfile: $0) }
            lines.append("  Extension \(index + 1)\(e.managedByChrome ? " web store" : "")" +
                         (permissions.isEmpty ? "" : " " + permissions.joined(separator: ",")) +
                         (off.isEmpty ? "" : " off in \(off.count) profiles"))
        }
        // Extension labels, background errors and proxy configurations can
        // contain personal text even when the user opted to keep site names.
        let responses = extensions.filter { $0.contains("answered in ") }.count
        let timeouts = extensions.filter { $0.contains("no answer in ") }.count
        lines += ["", "Extensions running now: \(responses) answered, \(timeouts) timed out", "", "Proxy:"]
        let proxies = ExtensionStore.shared.proxyControllers
        if proxies.isEmpty { lines.append("  not set by an extension") }
        for (index, profile) in proxies.keys.sorted().enumerated() {
            lines.append("  Profile \(index + 1): \(proxies[profile]?.count ?? 0) proxy extensions")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Show the already redacted files. Loading one at a time avoids retaining
/// additional copies of every log and crash report while the sheet is open.
@MainActor
final class DiagnosticsPreview: NSView {
    private let folder: URL
    let picker = NSPopUpButton(frame: .zero, pullsDown: false)
    let scroll = NSTextView.scrollableTextView()
    let include = NSButton(checkboxWithTitle: L10n.tr("Include this file in the ZIP"), target: nil, action: nil)
    private let count = NSTextField(labelWithString: "")
    private(set) var included: Set<String>
    var onSelectionChanged: ((Bool) -> Void)?

    init(folder: URL, files: [String]) {
        self.folder = folder
        included = Set(files)
        super.init(frame: NSRect(x: 0, y: 0, width: 490, height: 346))
        picker.frame = NSRect(x: 0, y: 314, width: 490, height: 32)
        picker.addItems(withTitles: files)
        picker.target = self
        picker.action = #selector(displayFile)
        picker.setAccessibilityLabel(L10n.tr("Diagnostic file"))
        scroll.frame = NSRect(x: 0, y: 0, width: 490, height: 274)
        scroll.borderType = .bezelBorder
        if let text = scroll.documentView as? NSTextView {
            text.isEditable = false
            text.isRichText = false
            text.isAutomaticLinkDetectionEnabled = false
            text.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            text.textContainerInset = NSSize(width: 8, height: 6)
            text.setAccessibilityLabel(L10n.tr("Diagnostic file contents"))
        }
        include.target = self
        include.action = #selector(toggleInclusion)
        include.frame = NSRect(x: 0, y: 282, width: 324, height: 24)
        count.alignment = .right
        count.textColor = .secondaryLabelColor
        count.frame = NSRect(x: 324, y: 282, width: 166, height: 21)
        addSubview(picker)
        addSubview(include)
        addSubview(count)
        addSubview(scroll)
        displayFile()
    }

    required init?(coder: NSCoder) { nil }

    @objc private func displayFile() {
        guard let file = picker.titleOfSelectedItem, let text = scroll.documentView as? NSTextView else { return }
        let contents = try? String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
        text.string = contents ?? L10n.tr("Unable to read this file. Cancel and try again.")
        include.isEnabled = contents != nil
        if contents == nil { included.remove(file) }
        include.state = included.contains(file) ? .on : .off
        updateCount()
        text.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }

    @objc private func toggleInclusion() {
        guard let file = picker.titleOfSelectedItem else { return }
        if include.state == .on { included.insert(file) } else { included.remove(file) }
        updateCount()
    }

    private func updateCount() {
        count.stringValue = L10n.tr("\(included.count) of \(picker.numberOfItems) included")
        onSelectionChanged?(!included.isEmpty)
    }
}
