import AppKit
import SwiftUI

/// Keep the first-run picker and sidebar preview entirely in AppKit. A new
/// installation has no pages to restore and does not need Chromium's profile
/// services until someone actually chooses to start browsing or import.
@MainActor
final class PiFirstLaunch: NSObject, NSApplicationDelegate, NSWindowDelegate {
    enum Choice {
        case empty, browsers, sidebar(ImportPlan, Data?)
    }

    private let browser: AppDelegate
    private var window: PiImportPanel?
    private var choice: Choice?
    private var watch: Timer?
    private var links: [URL] = []
    private var finished = false

    private init(browser: AppDelegate) { self.browser = browser }

    static func offer(to browser: AppDelegate) {
        guard Bundle.main.bundleIdentifier == "local.pi.desktop", browser.needsOnboarding,
              browser.store.allTabs().isEmpty,
              !WebAppLaunch.startedByLauncher(arguments: CommandLine.arguments),
              !FileManager.default.fileExists(atPath: AppPaths.chromiumCache.appendingPathComponent("Local State").path)
        else { return }
        let welcome = PiFirstLaunch(browser: browser)
        let menu = NSApp.mainMenu
        NSApp.delegate = welcome
        // The framework owns NSApplication.run. Use a modal AppKit session
        // just for the native preview, before the engine starts that loop.
        welcome.present()
        if let panel = welcome.window, !welcome.finished {
            NSApp.runModal(for: panel)
        }
        welcome.watch?.invalidate()
        welcome.window?.orderOut(nil)
        welcome.window?.contentView = nil
        NSApp.mainMenu = menu
        NSApp.delegate = browser
        guard let choice = welcome.choice else {
            CraLog.flush()
            exit(0)
        }
        browser.firstLaunchChoice = choice
        if !welcome.links.isEmpty { browser.application(NSApp, open: welcome.links) }
    }

    private func present() {
        guard !finished else { return }
        let menu = NSMenu()
        let appMenu = NSMenu(title: "Pi")
        appMenu.addItem(withTitle: "Quit Pi", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let item = NSMenuItem()
        item.submenu = appMenu
        menu.addItem(item)
        NSApp.mainMenu = menu
        let size = ArcRestoreSheet.size(firstRun: true, visible: NSScreen.main?.visibleFrame.size ?? .zero)
        let panel = PiImportPanel(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Welcome to Pi"
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let store = browser.store
        panel.contentView = NSHostingView(rootView: ArcRestoreSheet(firstRun: true, size: size,
            destinations: store.profiles, defaultProfile: store.defaultProfileName ?? "Default",
            moreSources: { [weak self] in self?.finish(.browsers) },
            revision: { PiSidebarHistory.revision(in: store) },
            finish: { [weak self] plan, expected in
                self?.finish(plan.map { .sidebar($0, expected) } ?? .empty)
            }))
        panel.center()
        window = panel
        if HitchMonitor.background { panel.orderBack(nil) }
        else { panel.makeKeyAndOrderFront(nil) }
        CraLog.note("Pi welcome ready before Chromium")
        // The normal command reader takes over at the first browser action.
        if let file = browser.prepareCommandFile() {
            let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.browser.pollCommandFile(file) { url in
                        guard !self.finished else { return false }
                        if self.previewCommand(url) { return true }
                        self.finish(.empty)
                        return false
                    }
                }
            }
            watch = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    /// Same private command channel used by the desktop tests. A peek or
    /// keyboard event must operate on the real welcome panel, without
    /// dismissing it or starting a browser as a side effect of inspection.
    private func previewCommand(_ url: URL) -> Bool {
        guard url.scheme == "cra", url.host == "debug", let window,
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return false }
        func value(_ key: String) -> String? { query.first { $0.name == key }?.value }
        if value("quit") == "1" { finish(nil); return true }
        if let tag = value("windowState"), ["welcome", "preview"].contains(tag) {
            CraLog.note("window state \(tag): native welcome visible=\(window.isVisible ? 1 : 0) modal=\(NSApp.modalWindow === window ? 1 : 0)")
            return true
        }
        guard value("target") == "sheet", let chord = value("key"),
              ["\r,36,0", "\u{1B},53,0"].contains(chord) else { return false }
        let key = String(chord.prefix(1))
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                        timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: window.windowNumber, context: nil,
                                        characters: key, charactersIgnoringModifiers: key,
                                        isARepeat: false, keyCode: key == "\r" ? 36 : 53),
           !window.performKeyEquivalent(with: event) {
            window.sendEvent(event)
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        links += urls
        if !urls.isEmpty { finish(.empty) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        finish(nil)
        return .terminateCancel
    }

    func windowWillClose(_ notification: Notification) { finish(nil) }

    private func finish(_ choice: Choice?) {
        guard !finished else { return }
        finished = true
        self.choice = choice
        DispatchQueue.main.async {
            NSApp.stopModal()
            // End the event wait even if a link or timer woke the run loop.
            if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero,
                modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApp.postEvent(event, atStart: true)
            }
        }
    }
}
