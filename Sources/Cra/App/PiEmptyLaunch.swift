import AppKit

/// Cover the otherwise unprotected interval before Chromium claims its own
/// SingletonLock. Use a separate inode. The kernel drops the lock on a crash.
/// A normal second launch after startup still uses Chromium's URL handoff.
enum PiStartupLease {
    static func reserve(in folder: URL) -> Int32? {
        let url = folder.appendingPathComponent(".pi-startup.lock")
        let fd = open(url.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard fd >= 0 else { return nil }
        var metadata = stat()
        guard fstat(fd, &metadata) == 0, metadata.st_uid == getuid(),
              metadata.st_mode & S_IFMT == S_IFREG, metadata.st_nlink == 1,
              metadata.st_mode & 0o077 == 0 else { close(fd); return nil }
        var pid = getpid()
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let busy = errno == EWOULDBLOCK
            defer { close(fd) }
            guard busy else { return nil }
            if pread(fd, &pid, MemoryLayout<pid_t>.size, 0) == MemoryLayout<pid_t>.size, pid > 0,
               ProcessInfo.processInfo.environment["CRA_TEST_BACKGROUND"] != "1",
               let owner = NSRunningApplication(processIdentifier: pid),
               owner.bundleIdentifier == Bundle.main.bundleIdentifier {
                owner.activate()
            }
            NSLog("Pi is already starting with this profile")
            exit(EX_TEMPFAIL)
        }
        _ = pwrite(fd, &pid, MemoryLayout<pid_t>.size, 0)
        return fd
    }
}

/// An empty window uses AppKit only. Save the first input and subsequent events
/// until the engine, native command handlers and menu monitors are all ready.
/// No DNS provider, resolver policy, retry interval or Chromium feature changes.
@MainActor
final class PiEmptyLaunch {
    private(set) var waiting = true
    private(set) var quitting = false
    private weak var browserWindow: NSWindow?
    private var actions: [() -> Void] = []
    private var events: [NSEvent] = []

    static func eligible(_ app: AppDelegate) -> Bool {
        let store = app.store
        guard Bundle.main.bundleIdentifier == "local.pi.desktop",
              !app.needsOnboarding, app.firstLaunchChoice == nil,
              store.prefs.windows.count == 1, let session = store.prefs.windows.first,
              !session.fullScreen, !session.isIncognito, store.allTabs().isEmpty,
              !store.settings.startOnNewTab, !store.settings.keepInMenuBar,
              !store.settings.notifyMe, !store.settings.loadPinnedTabsOnLaunch,
              !WebAppLaunch.startedByLauncher(arguments: CommandLine.arguments),
              ProcessInfo.processInfo.environment[MCPAgentLaunch.environmentKey] != "1",
              !UserDefaults.standard.bool(forKey: "mcpEnabled"),
              app.composition.sync.location == nil, !CredentialImport.hasPending,
              ExtensionStore.shared.entries.isEmpty else { return false }
        // A pending import is real startup work, even if it has no tabs.
        let directory = AppPaths.file(WholeHistoryImport.folder)
        if FileManager.default.fileExists(atPath: directory.path) {
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path),
                  files.allSatisfy({ WholeHistoryImport.Job(fileName: $0) == nil && WholeHistoryHandoff.uncommittedJob($0) == nil }) else { return false }
        }
        let direct = ["--load-extension", "--remote-debugging-", "--app=", "--app-id=", "--new-window", "--incognito"]
        return !CommandLine.arguments.dropFirst().contains { arg in
            direct.contains(where: arg.hasPrefix) || (!arg.hasPrefix("-") && URL(string: arg)?.scheme != nil)
        }
    }

    private static let input: NSEvent.EventTypeMask = [
        .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
        .beginGesture, .magnify, .rotate, .swipe, .smartMagnify, .tabletPoint, .pressure,
        .keyUp, .leftMouseUp, .rightMouseUp, .otherMouseUp, .leftMouseDragged, .rightMouseDragged,
        .otherMouseDragged, .endGesture
    ]

    // The engine may pump events between initialization and whenReady.
    // In particular a mouse-up must never overtake the click that woke Pi.
    func capture(_ event: NSEvent) -> Bool {
        guard Self.input.contains(NSEvent.EventTypeMask(rawValue: 1 << event.type.rawValue)),
              NSApp.modalWindow == nil, let browserWindow else { return false }
        var target = event.window ?? NSApp.keyWindow
        while let parent = target?.parent { target = parent }
        guard target === browserWindow else { return false }
        if waiting {
            switch event.type {
            case .leftMouseUp, .rightMouseUp, .otherMouseUp, .keyUp, .endGesture: return false
            default: break
            }
        }
        events.append(event)
        wake()
        return true
    }

    func wait(in window: NSWindow, app: AppDelegate) {
        browserWindow = window
        if !HitchMonitor.background { NSApp.activate(ignoringOtherApps: true) }
        CraLog.note("Pi empty window ready before Chromium")
        // A complete desktop command wakes Pi. Leave the line unread so that
        // the normal handler owns it, including any commands that follow it.
        var watcher: Timer?
        if let file = app.prepareCommandFile() {
            watcher = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self, weak app] _ in
                MainActor.assumeIsolated {
                    app?.pollCommandFile(file) { url in
                        guard let self, self.waiting else { return false }
                        if url.absoluteString == "cra://debug?quit=1" {
                            NSApp.terminate(nil)
                            return true
                        }
                        if self.postFixtureKey(url, in: window) { return true }
                        self.wake()
                        return false
                    }
                }
            }
        }
        defer { watcher?.invalidate() }
        // Chromium owns NSApplication.run. Dispatch drawing and lifecycle
        // events here without starting a second application or a modal session.
        while waiting && window.isVisible {
            autoreleasepool {
                guard let event = NSApp.nextEvent(matching: .any, until: .distantFuture, inMode: .default, dequeue: true)
                    else { return }
                NSApp.sendEvent(event)
                NSApp.updateWindows()
            }
        }
        waiting = false
    }

    func requestTermination() {
        // CraApplication.terminate would otherwise ask an engine that has
        // not yet started to close all browsers.
        if waiting {
            quitting = true
            wake()
        } else if !quitting {
            wake { NSApp.terminate(nil) }
        }
    }

    // Same private command channel as PiFirstLaunch. A key addressed to the
    // idle window must go through the application's actual event queue.
    private func postFixtureKey(_ url: URL, in window: NSWindow) -> Bool {
        guard HitchMonitor.background, url.scheme == "cra", url.host == "debug",
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              query.contains(where: { $0.name == "target" && $0.value == "idle" }),
              let key = query.first(where: { $0.name == "key" })?.value?.split(separator: ","),
              key.count == 3, key[0].count == 1, let code = UInt16(key[1]), let mods = UInt(key[2]),
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .init(rawValue: mods),
                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                  context: nil, characters: String(key[0]), charactersIgnoringModifiers: String(key[0]),
                  isARepeat: false, keyCode: code) else { return false }
        NSApp.postEvent(event, atStart: false)
        return true
    }

    func wake(_ action: (() -> Void)? = nil) {
        if let action { actions.append(action) }
        guard waiting else { return }
        waiting = false
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(event, atStart: true)
        }
    }

    func resume() {
        for event in events.reversed() { NSApp.postEvent(event, atStart: true) }
        events.removeAll()
        for action in actions { action() }
        actions.removeAll()
    }
}
