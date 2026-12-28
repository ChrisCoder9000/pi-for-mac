import AppKit
import Observation
import Sparkle

/// Sparkle manages the signed feed, scheduling, staging and replacement. Pi owns
/// the sidebar, review window, and the once-per-install, offline changelog.
@MainActor
@Observable
final class SoftwareUpdater: NSObject {
    private(set) var phase: Phase = .idle

    /// Downloaded and waiting for a restart: "An update is ready!" in the sidebar.
    private(set) var readyRelease: Release?

    /// Found by a background check while automatic updates are off.
    private(set) var foundRelease: Release?

    private(set) var updatedTo: String?
    let updatedRows: [UpdatedCardRow] = [.whatsNew, .star]

    /// The close button on a banner hides it until the next launch (Arc counts these in
    /// autoUpdateBannerDismissalCount).
    var bannerDismissed = false

    /// One Pi setting for silent downloads. With downloads off, the sidebar still
    /// offers releases unless the user has also turned off scheduled checks.
    var automaticallyChecks = false {
        didSet {
            guard let updater, automaticallyChecks != updater.automaticallyChecksForUpdates else { return }
            updater.automaticallyChecksForUpdates = automaticallyChecks
        }
    }

    var automaticallyUpdates = false {
        didSet {
            guard let updater, automaticallyUpdates != updater.automaticallyDownloadsUpdates else { return }
            updater.automaticallyDownloadsUpdates = automaticallyUpdates
        }
    }

    // Sparkle always includes untagged releases. Opting in broadens the
    // selection from the same signed feed. It never rewrites the feed URL.
    private(set) var includesExperimental = UserDefaults.standard.bool(forKey: Keys.experimental)
    private(set) var channelBusy = false
    private(set) var isAvailable = false
    private(set) var unavailableReason = "Move Pi to Applications to enable updates."
    private(set) var lastCheckDate: Date?
    @ObservationIgnored private var feedURL: String?
    @ObservationIgnored private var changelog: SoftwareUpdater?
    @ObservationIgnored private(set) var shouldShowNotes = false

    /// This launch came from an automatic restart, so it should not take focus.
    private(set) var launchedByAutoUpdate = false

    @ObservationIgnored private var updater: SPUUpdater?

    @ObservationIgnored private weak var app: AppDelegate?

    @ObservationIgnored private var window: UpdaterWindowController?

    @ObservationIgnored private var installNow: (() -> Void)?

    @ObservationIgnored private var choiceReply: ((SPUUserUpdateChoice) -> Void)?

    @ObservationIgnored private var cancellation: (() -> Void)?

    @ObservationIgnored private var acknowledgement: (() -> Void)?

    /// The last release Sparkle offered, so a staged copy of it can be found (showReady has no item).
    private(set) var offeredRelease: Release?

    // MARK: Cra.app replaced while it runs

    /// The version of the Cra.app on disk once it is another build than this running copy (InstalledBundle):
    /// `brew upgrade --greedy` or a copy put over it. Its banner says "An update is ready!", as for Sparkle's.
    private(set) var replacedBy: String?

    /// This copy's version, read before anything could replace the bundle.
    @ObservationIgnored private var runningBundle: InstalledBundle.Version?

    @ObservationIgnored private var bundleCheck: ScheduledWork?

    @ObservationIgnored private var bundleCheckClock: Scheduler?

    @ObservationIgnored private var bundleCheckIsActive: @MainActor () -> Bool = { NSApp?.isActive ?? false }

    @ObservationIgnored private var bundleObservers: [NSObjectProtocol] = []

    /// "Downloads in progress" is up for Install and Relaunch.
    @ObservationIgnored private var askingAboutDownloads = false
}

extension SoftwareUpdater {
    static let shared = SoftwareUpdater()

    struct Release: Equatable {
        var version: String
        var build: String
        var notes: String?

        init(version: String, build: String) {
            self.version = version
            self.build = build
        }

        init(_ item: SUAppcastItem) {
            version = item.displayVersionString
            build = item.versionString
            notes = PiUpdatePolicy.notes(item.itemDescription)
        }
    }

    /// What the updater window shows (Arc's UpdaterWindowView).
    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case updated(Release)
        case found(Release, downloaded: Bool)
        case downloading(received: UInt64, expected: UInt64)
        case extracting
        case readyToInstall
        case installing
        case failed(String)
    }

    func debugUpdated(_ v: String?) { if PiUpdatePolicy.isFixture { updatedTo = v } }

    /// Shows the "An update is ready!" banner for `version` (screenshots, cra://debug?bannerReady=).
    func debugReady(_ version: String?) { guard PiUpdatePolicy.isFixture else { return }; readyRelease = version.map { Release(version: $0, build: $0) } }

    /// Shows "New Cra Version Available" for `version` as a scheduled check found it, with no answer for Sparkle
    /// pending, as after Sparkle ended its session (dismissUpdateInstallation): cra://debug?bannerFound= (#2002).
    func debugFound(_ version: String?) { guard PiUpdatePolicy.isFixture else { return }; foundRelease = version.map { Release(version: $0, build: $0) } }

    /// What the "ready" banner says, and the toast says for a window whose sidebar is hidden.
    var notice: UpdateNotice? {
        UpdateNotice.current(ready: readyRelease?.version ?? replacedBy, found: foundRelease?.version, dismissed: bannerDismissed)
    }

    /// Clicking the banner, or the toast's button: restart into it, or show the found update.
    func act(on notice: UpdateNotice) {
        switch notice {
        case .ready where readyRelease == nil && replacedBy != nil:
            // Cra.app on disk is already the new one: starting it again is the whole update.
            app?.relaunch()
        case .ready: checkForUpdates(nil)
        case .available: showFoundUpdate()
        }
    }

    /// Settings ▸ Advanced, next to Check for Updates: when Sparkle last looked.
    var lastCheckSummary: String {
        guard isAvailable else { return unavailableReason }
        guard let date = lastCheckDate else { return L10n.tr("Not checked yet.") }
        return L10n.tr("Last checked \(L10n.ago(date)).")
    }

    private enum Keys {
        static let pendingBuild = "pi.update.pendingBuild"
        static let seenBuild = "pi.update.seenBuild"
        static let experimental = "pi.update.experimental"
    }

    var canChangeChannel: Bool {
        isAvailable && phase == .idle && readyRelease == nil && foundRelease == nil && replacedBy == nil
    }

    func chooseExperimental(_ enabled: Bool) {
        guard includesExperimental != enabled, let updater, canChangeChannel else { return }
        guard !updater.sessionInProgress else {
            channelBusy = true
            return
        }
        channelBusy = false
        includesExperimental = enabled
        UserDefaults.standard.set(enabled, forKey: Keys.experimental)
        if automaticallyChecks { updater.resetUpdateCycleAfterShortDelay() }
    }

    func prepareLaunchFlags() {
        // Pi never forces a restart for inactivity or trusts a migrated Cra preference.
        launchedByAutoUpdate = false
        guard PiUpdatePolicy.endpoint != nil,
              let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String else { return }
        let defaults = UserDefaults.standard
        shouldShowNotes = PiUpdatePolicy.shouldCelebrate(current: build,
            pending: defaults.string(forKey: Keys.pendingBuild), seen: defaults.string(forKey: Keys.seenBuild))
    }

    func start(app: AppDelegate) {
        self.app = app
        guard updater == nil, let endpoint = PiUpdatePolicy.endpoint else { return }
        feedURL = endpoint
        let client = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        do {
            client.sendsSystemProfile = false
            try client.start()
            // Read the user's per-Mac preferences before the binding observers are connected.
            automaticallyChecks = client.automaticallyChecksForUpdates
            automaticallyUpdates = client.automaticallyDownloadsUpdates
            lastCheckDate = client.lastUpdateCheckDate
            updater = client
            isAvailable = true
            showNotesWhenActive()
        } catch {
            unavailableReason = error.localizedDescription
            CraLog.note("Pi could not start the updater: \(error.localizedDescription)")
        }
    }

    /// Wait for a normal, foreground window. Don't steal focus on a login launch,
    /// interrupt importing, or count a failed relaunch as a successful installation.
    func showNotesWhenActive() {
        guard shouldShowNotes, isAvailable, let app, !app.isOnboarding,
              NSApp.isActive || PiUpdatePolicy.isFixture else { return }
        openReleaseNotes()
    }

    /// Development builds too: scripts/build.sh replaces build/Cra.app under a running copy the same way.
    private func watchInstalledBundle(clock: Scheduler) {
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String).flatMap { short in
            (info?["CFBundleVersion"] as? String).map { InstalledBundle.Version(short: short, build: $0) }
        }
        watchInstalledBundle(clock: clock, running: version)
    }

    func watchInstalledBundle(clock: Scheduler, running: InstalledBundle.Version?,
                              isActive: @escaping @MainActor () -> Bool = { NSApp?.isActive ?? false }) {
        bundleObservers.forEach(NotificationCenter.default.removeObserver)
        bundleObservers.removeAll()
        bundleCheck?.cancel()
        bundleCheck = nil
        runningBundle = running
        bundleCheckClock = clock
        bundleCheckIsActive = isActive
        guard runningBundle != nil else { return }
        updateBundleCheckTimer(active: isActive())
        let nc = NotificationCenter.default
        bundleObservers = [
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateBundleCheckTimer(active: true)
                    self?.checkInstalledBundle()
                }
            },
            nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateBundleCheckTimer(active: false) }
            },
        ]
    }

    private func updateBundleCheckTimer(active: Bool) {
        if active {
            guard bundleCheck == nil, runningBundle != nil, let clock = bundleCheckClock else { return }
            bundleCheck = clock.every(30) { [weak self] in
                guard let self, self.bundleCheckIsActive() else { return }
                self.checkInstalledBundle()
            }
        } else {
            bundleCheck?.cancel()
            bundleCheck = nil
        }
    }

    /// Reads Cra.app's Info.plist on disk: every 30 s while active, when Cra comes forward, and at once when a page's
    /// process ended (PerfEngine): one that can't start is how a replaced bundle shows itself first.
    func checkInstalledBundle() {
        guard let runningBundle else { return }
        let plist = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let onDisk = (try? Data(contentsOf: plist)).flatMap(InstalledBundle.Version.init(infoPlist:))
            let version = InstalledBundle.replacement(running: runningBundle, onDisk: onDisk)
            DispatchQueue.main.async {
                guard let self, version != self.replacedBy else { return }
                self.replacedBy = version
                if let version {
                    CraLog.note("updater: Cra.app on disk is \(version) (\(onDisk?.build ?? "")), not this copy; restart offered")
                }
            }
        }
    }

    // MARK: Actions

    @objc func checkForUpdates(_ sender: Any?) {
        guard let updater, isAvailable else {
            phase = .failed(unavailableReason)
            showWindow()
            return
        }
        // A downloaded update is one click from installing; Sparkle would only resume it.
        if readyRelease != nil {
            phase = .readyToInstall
            showWindow()
            return
        }
        if choiceReply != nil || cancellation != nil || acknowledgement != nil || phase == .extracting || phase == .installing {
            showWindow()
            return
        }
        guard updater.canCheckForUpdates else {
            phase = .failed("Pi is checking in the background. Try again in a moment.")
            showWindow()
            return
        }
        updater.checkForUpdates()
    }

    /// Install and Relaunch asks before cancelling a running download (#272); the `downloadGuards`
    /// readout reads it too (#491).
    var relaunchAsksAboutDownloads: Bool { DownloadHistory.shared.hasRunningDownloads }

    /// Restart into the downloaded update (the banner, Install and Relaunch).
    func installAndRelaunch() {
        // The restart would cancel a running download: ask first, as quitting does (#272). The
        // scheduled background update waits for a normal quit.
        var restarts = installNow != nil || phase == .readyToInstall
        if case .found(_, downloaded: true) = phase { restarts = true }
        guard restarts, relaunchAsksAboutDownloads else { return restartIntoUpdate() }
        // Asked once the click that got here is over. Inside the updater window's SwiftUI button action, the
        // question's own SwiftUI buttons took no click until that action returned, which it never did while the
        // question waited: neither answer did anything (X, 17 Nov 2026).
        guard !askingAboutDownloads else { return }
        askingAboutDownloads = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let restart = app?.confirmQuitCancellingDownloads() == true
            askingAboutDownloads = false
            if restart { restartIntoUpdate() }
        }
    }

    private func restartIntoUpdate() {
        if let reply = choiceReply {
            choiceReply = nil
            switch phase {
            case .readyToInstall, .found(_, downloaded: true): app?.prepareForUpdateRelaunch()
            default: break  // .install on an update that isn't downloaded starts the download
            }
            reply(.install)
        } else if let install = installNow {
            // Sparkle accepts the block again if the quit gets cancelled (a page's beforeunload).
            phase = .installing
            app?.prepareForUpdateRelaunch()
            install()
        }
    }

    /// The banner for an update found while automatic updates are off.
    func showFoundUpdate() {
        // Sparkle may have ended the original background session already.
        checkForUpdates(nil)
    }

    /// Later, Cancel, Close and the window's close button.
    func dismissWindowAction(closeWindow: Bool = true) {
        let reply = choiceReply, cancel = cancellation, acknowledge = acknowledgement
        choiceReply = nil
        cancellation = nil
        acknowledgement = nil
        foundRelease = nil
        if readyRelease == nil { phase = .idle }
        if closeWindow { window?.close() }
        reply?(.dismiss)
        cancel?()
        acknowledge?()
    }

    /// The banner's close button. A found update is answered "later" so Sparkle goes back
    /// to its schedule; the others hide until the next launch. The found one goes whether or
    /// not Sparkle still waits for that answer: once its session was over there was nothing to
    /// answer, and the banner couldn't be dismissed (#2002).
    func dismissBanner() {
        if readyRelease != nil {
            bannerDismissed = true
        } else if foundRelease != nil {
            dismissWindowAction()
            foundRelease = nil
        } else {
            updatedTo = nil
        }
    }

    func openRepository() {
        guard let app else { return }
        let browser = app.useNormalWindow()
        _ = app.store.createTab(url: "https://github.com/ChrisCoder9000/pi-for-mac", select: true, window: browser.windowID)
        browser.showWindow(nil)
    }

    /// A separate presentation model lets Help show the installed changelog while a
    /// different update is downloading, without consuming Sparkle's pending reply.
    func openReleaseNotes() {
        let info = Bundle.main.infoDictionary
        var release = Release(version: info?["CFBundleShortVersionString"] as? String ?? "dev",
                              build: info?["CFBundleVersion"] as? String ?? "")
        if let source = Bundle.main.url(forResource: "PiChangelog", withExtension: "txt") {
            release.notes = PiUpdatePolicy.notes(try? String(contentsOf: source, encoding: .utf8))
        }
        let model = changelog ?? SoftwareUpdater()
        changelog = model
        model.phase = .updated(release)
        if shouldShowNotes {
            shouldShowNotes = false
            updatedTo = release.version
            let defaults = UserDefaults.standard
            defaults.set(release.build, forKey: Keys.seenBuild)
            defaults.removeObject(forKey: Keys.pendingBuild)
        }
        model.showWindow()
    }

    private func showWindow() {
        if window == nil { window = UpdaterWindowController(updater: self) }
        window?.showWindow(nil)
        window?.window?.makeKeyAndOrderFront(nil)
        if !PiUpdatePolicy.isFixture { NSApp.activate(ignoringOtherApps: true) }
    }

    /// `cra://debug?updaterRelaunch=<button>`: the updater window at Ready to Install, its Install and Relaunch
    /// clicked the way a person's click arrives (an event through the window, so through SwiftUI's button), and once
    /// "Downloads in progress" asks, `button` clicked the same way. Logs the window the question hangs from and
    /// whether the answer got through (X, 17 Nov 2026: over the updater window neither button answered).
    /// `cra://debug?updaterOffer=<label>&phase=offer|checking`: the updater window offering a release whose appcast
    /// carries its notes (no request leaves the Mac), or checking, then "updater window <label>: <w>x<h> <phase>"
    /// once SwiftUI has sized it, and the window closed. The offer has Arc's changelog column beside the
    /// controls; every other state stays the 270 pt column (#1890).
    func debugUpdaterWindow(label: String, offer: Bool) {
        guard PiUpdatePolicy.isFixture else { return }
        if offer {
            var release = Release(version: "9.9.9", build: "999999999999")
            release.notes = "One change\nAnother change"
            offeredRelease = release
            phase = .found(release, downloaded: false)
        } else {
            phase = .checking
        }
        showWindow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, let w = window?.window else { CraLog.note("updater window \(label): none"); return }
            CraLog.note("updater window \(label): \(Int(w.frame.width))x\(Int(w.frame.height)) \(offer ? "offer" : "checking")")
            phase = .idle
            offeredRelease = nil
            window?.close()
        }
    }

    func debugRelaunchClick(answer: String) {
        guard PiUpdatePolicy.isFixture else { return }
        let label = "updater relaunch \(answer)"
        phase = .readyToInstall
        showWindow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let w = self?.window?.window, DialogClick.post("Install and Relaunch", in: w) else {
                CraLog.note("\(label): no Install and Relaunch button"); return
            }
            // Timers in the common modes run inside the question's modal loop too.
            let started = Date()
            let poll = Timer(timeInterval: 0.25, repeats: true) { timer in
                MainActor.assumeIsolated {
                    guard let dialog = AppDialog.presented, dialog.title == L10n.tr("Downloads in progress"), let panel = dialog.window else {
                        if Date().timeIntervalSince(started) > 5 { timer.invalidate(); CraLog.note("\(label): no question") }
                        return
                    }
                    timer.invalidate()
                    let parent = panel.sheetParent
                    let over = parent === w ? "the updater window" : parent == nil ? "no window" : "a browser window"
                    let fits = (parent?.frame.width ?? 0) >= panel.frame.width ? "fits" : "hangs off it"
                    // A button SwiftUI never laid out has no frame to click: the question can't be answered either.
                    let clicked = DialogClick.post(answer, in: panel)
                    let check = Timer(timeInterval: 1.5, repeats: false) { _ in
                        MainActor.assumeIsolated {
                            let answered = !dialog.isShowing
                            CraLog.note("\(label): asked over \(over) (\(fits)), \(answered ? "answered" : clicked ? "not answered" : "not answered, its buttons never laid out")")
                            // Not answered: closed the way Esc closes it, so the run goes on.
                            if !answered, let cancel = dialog.actions.cancelIndex { dialog.select(cancel) }
                        }
                    }
                    RunLoop.main.add(check, forMode: .common)
                }
            }
            RunLoop.main.add(poll, forMode: .common)
        }
    }

    func windowDidClose() {
        switch phase {
        case .checking, .upToDate, .found, .failed, .downloading, .updated: dismissWindowAction(closeWindow: false)
        default: break
        }
    }

    /// Only a re-signed test bundle inside its disposable profile can use these commands.
    func debugPiUpdate(_ command: String) {
        guard PiUpdatePolicy.isFixture else { return }
        let model = changelog?.window?.window?.isVisible == true ? changelog! : self
        let name: String
        var release = model.readyRelease ?? model.offeredRelease
        var primary = "Install and Relaunch"
        switch model.phase {
        case .idle: name = "idle"
        case .updated(let r): name = "updated"; release = r
        case .checking: name = "checking"
        case .found(let r, let downloaded):
            name = downloaded ? "ready" : "found"
            release = r
            if !downloaded { primary = "Download" }
        case .readyToInstall: name = "ready"
        case .upToDate: name = "upToDate"
        case .downloading: name = "downloading"
        case .extracting: name = "extracting"
        case .installing: name = "installing"
        case .failed: name = "failed"
        }
        let panel = model.window?.window
        switch command {
        case "state":
            let hasNotes = release?.notes?.contains("Pi test changelog") == true
            CraLog.note("pi update state phase=\(name) visible=\(panel?.isVisible == true) version=\(release?.version ?? "-") notes=\(hasNotes)")
        case "check", "review": checkForUpdates(nil)
        case "notes": openReleaseNotes()
        case "install", "later", "close":
            let button = command == "install" ? primary : command == "later" ? "Remind Me Later" : name == "updated" ? "Done" : "Close"
            if let panel, panel.isVisible, !DialogClick.post(button, in: panel) {
                CraLog.note("pi update could not click \(button)")
            }
        default: break
        }
    }
}

// MARK: - SPUUpdaterDelegate

extension SoftwareUpdater: SPUUpdaterDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        includesExperimental ? ["experimental"] : []
    }

    func feedURLString(for updater: SPUUpdater) -> String? { feedURL }

    /// The update is downloaded and extracted. Keeping the block lets the banner and the
    /// review window install it now. Otherwise it installs on normal quit.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock: @escaping () -> Void) -> Bool {
        installNow = immediateInstallationBlock
        readyRelease = Release(item)
        foundRelease = nil
        bannerDismissed = false
        UserDefaults.standard.set(item.versionString, forKey: Keys.pendingBuild)
        phase = .readyToInstall
        lastCheckDate = updater.lastUpdateCheckDate
        return true
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        UserDefaults.standard.set(item.versionString, forKey: Keys.pendingBuild)
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        lastCheckDate = updater.lastUpdateCheckDate
        CraLog.note("Pi update stopped: \(error.localizedDescription)")
    }
}

// MARK: - SPUUserDriver

extension SoftwareUpdater: SPUUserDriver {
    /// Checks are configured in the app bundle. Never consent to an unexpected profile request.
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        self.cancellation = cancellation
        phase = .checking
        showWindow()
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                         reply: @escaping (SPUUserUpdateChoice) -> Void) {
        cancellation = nil
        choiceReply = reply
        let release = Release(appcastItem)
        offeredRelease = release
        lastCheckDate = updater?.lastUpdateCheckDate
        phase = .found(release, downloaded: state.stage != .notDownloaded)
        if state.userInitiated {
            showWindow()
        } else {
            foundRelease = release
            bannerDismissed = false
        }
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        guard downloadData.data.count <= 16_384 else { return }
        if case .found(var r, let downloaded) = phase,
           let notes = PiUpdatePolicy.notes(String(data: downloadData.data, encoding: .utf8)) {
            r.notes = notes
            offeredRelease = r
            if foundRelease?.build == r.build { foundRelease = r }
            phase = .found(r, downloaded: downloaded)
        }
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        cancellation = nil
        self.acknowledgement = acknowledgement
        lastCheckDate = updater?.lastUpdateCheckDate
        phase = .upToDate
        showWindow()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        CraLog.note("Pi software update error: \(error.localizedDescription)")
        cancellation = nil
        // Background checks fail quietly (offline, GitHub down); only a window the user
        // is looking at reports it.
        guard window?.window?.isVisible == true else { acknowledgement(); return }
        self.acknowledgement = acknowledgement
        phase = .failed(error.localizedDescription)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        foundRelease = nil
        self.cancellation = cancellation
        phase = .downloading(received: 0, expected: 0)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        phase = .downloading(received: 0, expected: expectedContentLength)
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        if case .downloading(let received, let expected) = phase {
            phase = .downloading(received: received + length, expected: max(expected, received + length))
        }
    }

    func showDownloadDidStartExtractingUpdate() {
        cancellation = nil
        phase = .extracting
    }

    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        choiceReply = reply
        phase = .readyToInstall
        if window?.window?.isVisible != true { showWindow() }
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool,
                              retryTerminatingApplication: @escaping () -> Void) {
        phase = .installing
        app?.prepareForUpdateRelaunch()
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func showUpdateInFocus() {
        if phase != .idle { showWindow() }
    }

    func dismissUpdateInstallation() {
        choiceReply = nil
        cancellation = nil
        acknowledgement = nil
        guard readyRelease == nil else { return }
        foundRelease = nil
        phase = .idle
        window?.close()
    }
}

extension SoftwareUpdater: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        isAvailable && (readyRelease != nil || updater?.canCheckForUpdates == true || choiceReply != nil || cancellation != nil)
    }
}
