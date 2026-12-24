import AppKit
import CraEngine

/// Installed immediately after the Easel factory so both internal page types
/// can be restored by the ordinary tab, split and window restoration paths.
@MainActor
enum PiNotes {
    private static weak var application: AppDelegate?

    static func register(_ app: AppDelegate) {
        guard application !== app else { return }
        application = app
        let previousCheck = PageEngines.isNativePage
        let previousFactory = PageEngines.nativePage
        PageEngines.isNativePage = { url in
            url.lowercased().hasPrefix("pinote:") || previousCheck?(url) == true
        }
        PageEngines.nativePage = { frame, url, delegate, incognito, profilePath in
            guard url.lowercased().hasPrefix("pinote:") else {
                return previousFactory?(frame, url, delegate, incognito, profilePath)
            }
            return PiNoteBrowser(frame: frame, address: url, delegate: delegate,
                                 incognito: incognito, profilePath: profilePath)
        }
    }

    private static func context() -> (AppDelegate, MainWindowController)? {
        guard let app = application, let main = app.main else { return nil }
        guard !main.isIncognito else {
            main.showToast("Open Notes in a regular window")
            return nil
        }
        return (app, main)
    }

    static func newNote() { create(split: false) }
    static func newSplitNote() { create(split: true) }
    static func showLibrary() { open(PiNote.libraryURL, title: "Notes") }

    private static func create(split: Bool) {
        guard let (app, main) = context() else { return }
        let profile = app.store.profileID(space: main.focusedSpaceID)
        let store = PiNoteStore(root: AppPaths.supportDir, profile: profile)
        let anchor = split ? main.selectedTabID : nil
        if let anchor, app.store.paneTabIDs(for: anchor).count >= app.store.splitPaneLimit {
            main.showToast("Cannot Add New Pane")
            return
        }
        do {
            let item = try store.create()
            if let anchor, app.store.addEmptyPane(nextTo: anchor, url: item.url, title: item.displayTitle,
                                                    window: main.windowID) != nil {
                main.refresh()
                return
            }
            open(item.url, title: item.displayTitle)
        } catch { main.showToast("Could not save this note. " + error.localizedDescription) }
    }

    private static func open(_ url: String, title: String) {
        guard let (app, main) = context() else { return }
        let store = app.store
        if let existing = store.visibleTabs(in: main.focusedSpaceID).first(where: {
            $0.tab?.url == url && store.profilePath(item: $0.id) == store.profilePath(space: main.focusedSpaceID)
        }) {
            store.selectTab(existing.id, window: main.windowID)
        } else {
            _ = store.createTab(url: url, title: title, select: true, window: main.windowID)
        }
        main.refresh()
        (main.currentBrowser as? PiNoteBrowser)?.refreshLibrary()
    }

    fileprivate static func content(frame: NSRect, address: String, incognito: Bool, path: String?) -> NSView {
        func missing(_ label: String) -> NSView {
            let view = NSView(frame: frame)
            let message = NSTextField(wrappingLabelWithString: label)
            message.alignment = .center
            message.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(message)
            NSLayoutConstraint.activate([message.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                                         message.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                                         message.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.8)])
            return view
        }
        guard let app = application, !incognito else { return missing("Notes open only in a regular window.") }
        let profile = app.store.profileID(path: path)
        // A container's path or an unknown profile must never fall back to Default.
        guard path == app.store.profilePath(profile: profile) else { return missing("Open this note in its original profile.") }
        let store = PiNoteStore(root: AppPaths.supportDir, profile: profile)
        if address == PiNote.libraryURL {
            let library = PiNoteLibrary(store: store, profile: app.store.profileName(profile))
            library.open = { note in
                guard let (app, main) = context(), app.store.profileID(space: main.focusedSpaceID) == profile else { return }
                open(note.url, title: note.displayTitle)
            }
            library.makeNote = { newNote() }
            return library
        }
        guard let id = PiNote.id(at: address), let result = try? store.load(id) else {
            return missing("This note is unavailable. Open Notes in its original profile to check the local copy.")
        }
        let editor = PiNoteEditor(store: store, loaded: result)
        editor.goToLibrary = { showLibrary() }
        editor.visit = { [weak app] address in
            guard let app, let main = app.main, !main.isIncognito,
                  app.store.profileID(space: main.focusedSpaceID) == profile,
                  PiNoteMarkdown.webLink(address) != nil else { return }
            _ = app.store.createTab(url: address, window: main.windowID)
        }
        return editor
    }
}

/// A native AppKit view bound to a single internal address. It has no website,
/// network, page script, history serialization or developer-tools contents.
final class PiNoteBrowser: CraBrowser, NativePage {
    private let address: String
    private let path: String?
    private let privatePage: Bool
    private let surface: NSView
    private let container: NSView
    private var closed = false

    @MainActor
    init(frame: NSRect, address: String, delegate: CraBrowserDelegate?, incognito: Bool, profilePath: String?) {
        self.address = address
        path = profilePath
        privatePage = incognito
        container = NSView(frame: frame)
        surface = PiNotes.content(frame: container.bounds, address: address, incognito: incognito, path: profilePath)
        super.init()
        self.delegate = delegate
        container.wantsLayer = true
        container.autoresizesSubviews = true
        surface.frame = container.bounds
        surface.autoresizingMask = [.width, .height]
        container.addSubview(surface)
        (surface as? PiNoteEditor)?.reportTitle = { [weak self] title in
            guard let self, !self.closed, self.currentTitle == title else { return }
            self.delegate?.browser(self, didChangeTitle: title)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed else { return }
            self.delegate?.browser(self, didChangeURL: self.address)
            self.delegate?.browser(self, didChangeTitle: self.currentTitle)
            self.delegate?.browser?(self, didChangeCommittedLoad: true)
            self.delegate?.browser(self, didChangeLoading: false, canGoBack: false, canGoForward: false)
            self.delegate?.browser(self, didFinishLoadingURL: self.address, title: self.currentTitle, statusCode: 200)
        }
    }

    nonisolated func owns(_ url: String) -> Bool { address == url }
    override var containerView: NSView { container }
    override var hostWindow: NSWindow? { nil }
    override var profilePath: String? { path }
    override var isIncognito: Bool { privatePage }
    override var currentURL: String { address }
    override var currentTitle: String {
        MainActor.assumeIsolated { (surface as? PiNoteEditor)?.note.displayTitle ?? "Notes" }
    }
    override var isLoading: Bool { false }
    override var hasCommittedLoad: Bool { true }
    override var canGoBack: Bool { false }
    override var canGoForward: Bool { false }
    override var isCreated: Bool { !closed }
    override var isClosed: Bool { closed }
    override var hasDevTools: Bool { false }
    override func loadURL(_ url: String) {
        guard url != address else { return }
        _ = delegate?.browser?(self, handsOffNavigationToURL: url, method: "GET")
    }
    @MainActor func refreshLibrary() { (surface as? PiNoteLibrary)?.refresh() }
    override func reload() { MainActor.assumeIsolated { refreshLibrary() } }
    override func reloadIgnoringCache() { reload() }
    override func stopLoading() {}
    override func goBack() {}
    override func goForward() {}
    override func setFocused(_ focused: Bool) {
        MainActor.assumeIsolated {
            if let editor = surface as? PiNoteEditor {
                if focused { editor.focus() } else { editor.flush() }
            }
            if focused { (surface as? PiNoteLibrary)?.focus() }
        }
    }
    override func executeJavaScript(_ script: String) {}
    override func evaluate(inIsolatedWorld world: String, params: String, completion: @escaping (String?, String?) -> Void) {
        DispatchQueue.main.async { completion(nil, "Notes are local documents") }
    }
    override func sendDevToolsMethod(_ method: String, params: String, completion: @escaping (String?, String?) -> Void) {
        DispatchQueue.main.async { completion(nil, "Notes are local documents") }
    }
    override func sslStatus() -> CraSSLStatus? { nil }
    override func probeBackgroundColor() {}
    override func print() { MainActor.assumeIsolated { (surface as? PiNoteEditor)?.bodyView.printView(nil) } }
    override func notifyMoveOrResizeStarted() {}
    override func close() {
        guard !closed else { return }
        closed = true
        MainActor.assumeIsolated {
            (surface as? PiNoteEditor)?.flush()
            surface.removeFromSuperview()
        }
        DispatchQueue.main.async { [self] in delegate?.browserDidClose(self) }
    }
}
