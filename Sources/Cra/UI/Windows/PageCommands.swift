import AppKit
import ImageIO
import CraEngine

/// What a window hands the page commands that both kinds of window run (#333): the page in front
/// (a browser window's open tab, or a Little Window's or Peek's own page), the window that holds it
/// and that window's toast.
@MainActor
protocol PageCommandHost: AnyObject {
    var commandBrowser: CraBrowser? { get }
    var commandFocusRevision: UInt { get }
    /// The page's address and title; nil when the window shows no page.
    var commandPage: (url: String, title: String)? { get }
    var commandWindow: NSWindow? { get }
    /// Where the page sits on screen: Share's list hangs from its top centre.
    var commandPageScreenRect: NSRect? { get }
    /// The page's colour as its toolbar takes it (a CSS hex), for Capture in Portrait Mode's Use Website Color.
    var commandPageColor: String? { get }
    func showCommandToast(_ text: String, action: ShinyToast.Action?)
}

/// Share…, Copy URL as Quote, Save Page As, the two page captures and Jump to Selection, on the
/// page of the window in front. A Little Window in front runs them on its own page, not on the tab
/// of the browser window behind it (#333).
@MainActor
enum PageCommands {
    /// File ▸ Share…'s list, kept while it is open.
    private static var sharePicker: NSSharingServicePicker?

    /// File ▸ Share… (GitHub #279): the system's whole share list for the page in front (Arc's has
    /// Add to Reading List, AirDrop, Mail, Notes, Copy, Edit Extensions…), hanging from the top
    /// centre of the page as Arc 1.172.1 shows it.
    static func share(_ host: PageCommandHost) {
        guard let url = host.commandPage.flatMap({ SerializedURL.parse($0.url) }),
              let window = host.commandWindow, let content = window.contentView else { return }
        let page = host.commandPageScreenRect.map { content.convert(window.convertFromScreen($0), from: nil) } ?? content.bounds
        let top = content.isFlipped ? page.minY : page.maxY
        let anchor = NSRect(x: page.midX - 1, y: content.isFlipped ? top : top - 1, width: 2, height: 1)
        let picker = NSSharingServicePicker(items: [url])
        sharePicker = picker
        picker.show(relativeTo: anchor, of: content, preferredEdge: content.isFlipped ? .maxY : .minY)
    }

    // A reply belongs to the document that initiated it, even if the same
    // URL reloads or focus moves to another pane and back in the meantime.
    @MainActor
    private final class DocumentRequest {
        private weak var host: PageCommandHost?
        private weak var browser: CraBrowser?
        let page: (url: String, title: String)
        private let address: String
        private let navigation: Int
        private let focus: UInt
        enum Step { case reading, choosing, exporting, done }
        private var step = Step.reading

        init?(_ host: PageCommandHost, browser: CraBrowser) {
            guard !browser.isClosed, let page = host.commandPage else { return nil }
            self.host = host
            self.browser = browser
            self.page = page
            address = browser.currentURL
            navigation = browser.navigationStarts
            focus = host.commandFocusRevision
        }

        var current: Bool {
            guard step != .done, let host, let browser, !browser.isClosed else { return false }
            return browser === host.commandBrowser && host.commandFocusRevision == focus
                && browser.navigationStarts == navigation && browser.currentURL == address
                && host.commandPage?.url == page.url
        }

        func advance(_ expected: Step, to next: Step = .done) -> (PageCommandHost, CraBrowser)? {
            guard step == expected, current, let host, let browser else { return nil }
            step = next
            return (host, browser)
        }
    }

    // Keep rapid repeated shortcuts from opening a second sheet for one
    // document. The outstanding callbacks own the request, never this map.
    private static let saving = NSMapTable<CraBrowser, DocumentRequest>.weakToWeakObjects()

    /// Arc's Edit ▸ Copy URL as Quote (⌃⇧⌘C): the page's selection in quotes with a link that
    /// scrolls to it (CleanURL.quote; Arc's own link goes through arc.net).
    static func copyURLAsQuote(_ host: PageCommandHost) {
        guard let b = host.commandBrowser, let request = DocumentRequest(host, browser: b) else { return }
        b.sendDevToolsMethod("Runtime.evaluate", params: #"{"expression":"getSelection().toString()","returnByValue":true}"#) { result, _ in
            MainActor.assumeIsolated {
                guard let (host, _) = request.advance(.reading) else { return }
                let value = result.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
                let text = (value?["result"] as? [String: Any])?["value"] as? String ?? ""
                guard let quote = CleanURL.quote(text, url: request.page.url) else { host.showCommandToast(L10n.tr("Select Text to Copy as a Quote"), action: nil); return }
                AppDelegate.pasteboard.clearContents()
                AppDelegate.pasteboard.setString(quote, forType: .string)
                host.showCommandToast(L10n.tr("Copied URL as Quote"), action: nil)
            }
        }
    }

    /// Arc's File ▸ Save Page As (⇧⌘S): Chrome's two formats, a single-file web archive or the
    /// page's HTML. A PDF is saved as itself, downloaded from its address, as Arc does (GitHub #1699).
    static func savePageAs(_ host: PageCommandHost) {
        guard let b = host.commandBrowser, saving.object(forKey: b)?.current != true,
              let request = DocumentRequest(host, browser: b) else { return }
        saving.setObject(request, forKey: b)
        b.sendDevToolsMethod(SavePageAs.probe.method, params: SavePageAs.probe.params) { result, _ in
            MainActor.assumeIsolated {
                guard let (host, b) = request.advance(.reading, to: .choosing) else { return }
                let type = SavePageAs.contentType(fromProbeReply: result)
                switch SavePageAs.action(contentType: type) {
                case .downloadDocument:
                    CraLog.note("save page as: \(type ?? "?") downloads itself")
                    b.sendDevToolsMethod(SavePageAs.download.method, params: SavePageAs.download.params) { _, error in
                        MainActor.assumeIsolated {
                            guard let (host, _) = request.advance(.choosing), let error else { return }
                            NSLog("Cra: save PDF failed: %@", error)
                            host.showCommandToast(L10n.tr("Couldn’t Save the Page"), action: nil)
                        }
                    }
                case .chooseFormat:
                    guard let window = host.commandWindow else { return }
                    chooseFormatAndSave(request, over: window)
                }
            }
        }
    }

    private static func chooseFormatAndSave(_ request: DocumentRequest, over window: NSWindow) {
        SavePageFormat.choose(title: request.page.title, over: window) { selected, dest in
            guard let (_, b) = request.advance(.choosing, to: dest == nil ? .done : .exporting), let dest else { return }
            b.sendDevToolsMethod(selected.request.method, params: selected.request.params) { result, error in
                MainActor.assumeIsolated {
                    guard let (host, _) = request.advance(.exporting) else { return }
                    let o = result.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
                    let text = selected == .singleFile ? o?["data"] as? String : (o?["result"] as? [String: Any])?["value"] as? String
                    guard error == nil, let text, !text.isEmpty, (try? Data(text.utf8).write(to: dest, options: .atomic)) != nil else {
                        NSLog("Cra: save page failed: %@", error ?? "no data")
                        host.showCommandToast(L10n.tr("Couldn’t Save the Page"), action: nil)
                        return
                    }
                    host.showCommandToast(L10n.tr("Page Saved"), action: nil)
                }
            }
        }
    }

    /// Capture the entire document at its current scroll position without moving the viewport.
    static func captureFullPage(_ host: PageCommandHost) {
        guard let browser = host.commandBrowser else { return }
        host.showCommandToast(L10n.tr("Capture in Progress"), action: nil)
        inspectCapture(host, browser, address: browser.currentURL, attemptsLeft: 8)
    }

    private static func inspectCapture(_ host: PageCommandHost, _ browser: CraBrowser,
                                       address: String, attemptsLeft: Int) {
        guard browser === host.commandBrowser, browser.currentURL == address else { return }
        let options: [String: Any] = ["expression": PiPageExtent.PageState.expression, "returnByValue": true]
        guard let data = try? JSONSerialization.data(withJSONObject: options) else { return }
        browser.sendDevToolsMethod("Runtime.evaluate", params: String(decoding: data, as: UTF8.self)) { [weak host, weak browser] reply, _ in
            MainActor.assumeIsolated {
                guard let host, let browser, browser === host.commandBrowser, browser.currentURL == address else { return }
                let state = PiPageExtent.PageState.parse(reply)
                if state?.pending == true, attemptsLeft > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak host, weak browser] in
                        guard let host, let browser else { return }
                        inspectCapture(host, browser, address: address, attemptsLeft: attemptsLeft - 1)
                    }
                    return
                }
                captureDocument(host, browser, address: address, state: state)
            }
        }
    }

    /// Chromium paints fixed elements at the current scroll offset when capturing outside
    /// the viewport. Anchor them once at the top and put the reader back after either result.
    private static var framing = Set<ObjectIdentifier>()
    private static func withPageAtTop(_ browser: CraBrowser, parameters: String,
                                      completion: @escaping @MainActor (String?) -> Void) {
        let id = ObjectIdentifier(browser)
        guard framing.insert(id).inserted else { return }
        let start = """
        (() => {
          const saved = [scrollX, scrollY, performance.timeOrigin];
          if (scrollX !== 0 || scrollY !== 0) window.scrollTo({top:0,left:0,behavior:'instant'});
          return saved;
        })()
        """
        func evaluate(_ expression: String, _ done: @escaping @MainActor (String?) -> Void) {
            let input: [String: Any] = ["expression": expression, "returnByValue": true]
            guard let data = try? JSONSerialization.data(withJSONObject: input) else { done(nil); return }
            browser.sendDevToolsMethod("Runtime.evaluate", params: String(decoding: data, as: UTF8.self)) { result, _ in
                MainActor.assumeIsolated { done(result) }
            }
        }
        let finish: @MainActor (String?) -> Void = { result in
            framing.remove(id)
            completion(result)
        }
        evaluate(start) { reply in
            guard let reply, let json = try? JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String:Any],
                  let result = json["result"] as? [String:Any], let pos = result["value"] as? [Double],
                  pos.count == 3, pos.allSatisfy({ $0.isFinite }) else { finish(nil); return }
            let restore = """
            (() => {
              if (performance.timeOrigin !== \(pos[2])) return false;
              if (scrollX === 0 && scrollY === 0)
                window.scrollTo({top:\(pos[1]),left:\(pos[0]),behavior:'instant'});
              return true;
            })()
            """
            browser.captureScreenshot(params: parameters) { shot, _ in
                MainActor.assumeIsolated {
                    // Do not undo a later user scroll, or deliver an image from a replaced document.
                    evaluate(restore) { reply in
                        guard let reply, let json = try? JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String:Any],
                              let result = json["result"] as? [String:Any], result["value"] as? Bool == true
                        else { finish(nil); return }
                        finish(shot)
                    }
                }
            }
        }
    }

    private static func captureDocument(_ host: PageCommandHost, _ browser: CraBrowser, address: String,
                                        state: PiPageExtent.PageState?) {
        browser.sendDevToolsMethod("Page.getLayoutMetrics", params: "{}") { [weak host, weak browser] result, _ in
            MainActor.assumeIsolated {
                guard let host, let browser, browser === host.commandBrowser, browser.currentURL == address else { return }
                guard let result, let m = try? JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any],
                      let size = (m["cssContentSize"] ?? m["contentSize"]) as? [String: Any],
                      let w = size["width"] as? Double, let h = size["height"] as? Double else {
                    host.showCommandToast("Couldn’t measure this page", action: nil)
                    return
                }
                let backing = Double(host.commandWindow?.backingScaleFactor ?? 2)
                guard let plan = PiPageExtent(width: w, height: h, density: max(backing, state?.density ?? backing)) else {
                    host.showCommandToast("Page too large. Capture a selection instead.", action: nil)
                    return
                }
                withPageAtTop(browser, parameters: plan.parameters) { [weak host, weak browser] shot in
                    MainActor.assumeIsolated {
                        guard let host, let browser, browser === host.commandBrowser, browser.currentURL == address else { return }
                        guard let shot, let o = try? JSONSerialization.jsonObject(with: Data(shot.utf8)) as? [String: Any],
                              let b64 = o["data"] as? String, let png = Data(base64Encoded: b64),
                              let source = CGImageSourceCreateWithData(png as CFData, nil),
                              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                              let width = props[kCGImagePropertyPixelWidth] as? Int,
                              let height = props[kCGImagePropertyPixelHeight] as? Int,
                              plan.coversDocument(pixelWidth: width, pixelHeight: height) else {
                            host.showCommandToast("Full page unavailable. Capture a selection instead.", action: nil)
                            return
                        }
                        let scaled = plan.scale < 0.999
                        let incomplete = state.map { $0.frames || $0.pending || $0.missing } ?? true
                        let notice = incomplete ? (scaled ? "Scaled copy · Check frames and images" : "Copied · Check frames and images")
                            : (scaled ? "Scaled full page copied" : L10n.tr("Screenshot Copied to Clipboard"))
                        if ProcessInfo.processInfo.environment["CRA_TEST_PASTEBOARD"] != nil {
                            CraLog.note("Pi full page \(width)x\(height) scaled=\(scaled) review=\(incomplete)")
                        }
                        deliverCapture(host, png, message: notice)
                    }
                }
            }
        }
    }

    /// Arc's Capture in Portrait Mode (GitHub #1295): the visible page, as laid out in the window, in Arc's popover
    /// (PortraitCapturePopover), hung off the page's left edge as Arc 1.176.1 does from File ▸ Capture in Portrait
    /// Mode, or under `anchor` (a button). Its button copies the framed image with the shutter sound and the toast.
    /// Set by the developer bar's Capture Window button just before it asks for the capture, so the popover hangs
    /// under that button as Arc's does; File ▸ Capture in Portrait Mode leaves it nil (the page's left edge).
    static var nextPortraitAnchor: (view: NSView, rect: NSRect, edge: NSRectEdge)?

    static func capturePortrait(_ host: PageCommandHost, anchor: (view: NSView, rect: NSRect, edge: NSRectEdge)? = nil) {
        let anchor = anchor ?? nextPortraitAnchor
        nextPortraitAnchor = nil
        guard let b = host.commandBrowser, let window = host.commandWindow, let content = window.contentView else { return }
        if PortraitCapturePopover.shared.isShown { PortraitCapturePopover.shared.close(); return }
        let deadline = PortraitCapturePopover.shared.deadline(for: anchor?.view)
        let siteColor = PortraitCapture.parseColor(host.commandPageColor)
        b.captureScreenshot(params: #"{"format":"png","optimizeForSpeed":true}"#) { [weak host, weak window] shot, error in
            Task { @MainActor [weak host, weak window] in
                if let deadline, PortraitCapturePopover.shared.deadline(for: anchor?.view) != deadline { return }
                guard let host, let window, window.isVisible else { return }
                guard let shot, let o = try? JSONSerialization.jsonObject(with: Data(shot.utf8)) as? [String: Any],
                      let b64 = o["data"] as? String, let png = Data(base64Encoded: b64), let page = NSImage(data: png),
                      page.size.width > 0, page.size.height > 0 else {
                    NSLog("Cra: portrait capture failed: %@", error ?? "no data")
                    host.showCommandToast(L10n.tr("Capture Failed"), action: nil)
                    return
                }
                let pageRect = host.commandPageScreenRect.map { content.convert(window.convertFromScreen($0), from: nil) } ?? content.bounds
                let place = anchor.flatMap { $0.view.window === window ? $0 : nil } ?? (content, pageRect, .minX)
                let source = PortraitCapturePopover.Source(page: page, siteColor: siteColor, wallpaperURL: desktopPicture(for: window))
                if let deadline {
                    try? await Task.sleep(until: deadline, clock: .continuous)
                    guard PortraitCapturePopover.shared.deadline(for: anchor?.view) == deadline,
                          anchor?.view.window === window, PortraitCapturePopover.takesHover(window), host.commandBrowser === b else { return }
                }
                PortraitCapturePopover.shared.show(relativeTo: place.rect, of: place.view, edge: place.edge, source: source) { [weak host] png, size in
                    guard let host else { return }
                    CraLog.note("portrait capture copied \(Int(size.width))x\(Int(size.height))")
                    deliverCapture(host, png)
                }
            }
        }
    }

    /// The window's screen's desktop picture, for Use Desktop Wallpaper; nil when macOS gives none it can draw.
    private static func desktopPicture(for window: NSWindow) -> URL? {
        guard let screen = window.screen ?? NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
              let image = NSImage(contentsOf: url), image.size.width > 0 else { return nil }
        return url
    }

    /// Arc's (and Chrome's) Edit ▸ Find ▸ Jump to Selection (⌘J): the page scrolls its selection into view.
    static func jumpToSelection(_ browser: CraBrowser?) {
        browser?.executeJavaScript("(()=>{const s=getSelection();if(!s.rangeCount)return;const n=s.getRangeAt(0).startContainer;"
            + "(n.nodeType===1?n:n.parentElement)?.scrollIntoView({block:'center'});})()")
    }

    /// The clipboard, the shutter and the toast with Save, for every page capture.
    private static func deliverCapture(_ host: PageCommandHost, _ png: Data, message: String = L10n.tr("Screenshot Copied to Clipboard")) {
        copyCapture(png)
        CaptureSound.play()
        host.showCommandToast(message, action: ShinyToast.Action(title: L10n.tr("Save")) { [weak host] in
            guard let host, let window = host.commandWindow else { return }
            saveCapture(png, over: window, host: host)
        })
    }

    static func copyCapture(_ png: Data) {
        // The test copy's own board with CRA_TEST_PASTEBOARD, so a scenario never overwrites what the user copied.
        let pasteboard = AppDelegate.pasteboard
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        pasteboard.setData(png, forType: .png)
        if let tiff = NSImage(data: png)?.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
    }

    /// The overlay and the toast share a save sheet. A separate destination
    /// is remembered in memory for each browser window until that window closes.
    static func saveCapture(_ png: Data, over window: NSWindow, host: PageCommandHost, done: @escaping () -> Void = {}) {
        let sheet = CaptureImageSaveSheet(image: png, suggested: captureFileName(),
                                          owner: window.parent ?? window, downloads: DownloadsFolder.current)
        sheet.present(over: window, done: done)
    }

    static func captureFileName() -> String { LibraryCaptures.fileName() }
}

/// A local save sheet keeps the capture responsive. AppKit's remote file
/// browser may synchronously wait for a view service even in beginSheetModal.
/// Only an explicit folder selection needs the full system browser.
@MainActor
final class CaptureImageSaveSheet: NSPanel {
    private static let folders = NSMapTable<NSWindow, NSURL>.weakToStrongObjects()
    private let nameField = NSTextField()
    private let location = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let saveButton = NSButton()
    private let chooseButton = NSButton()
    private let cancelButton = NSButton()
    private weak var ownerWindow: NSWindow?
    private var folder: URL
    private let imageData: Data
    private var writing = false

    init(image: Data, suggested: String, owner: NSWindow, downloads: URL) {
        imageData = image
        ownerWindow = owner
        folder = Self.folders.object(forKey: owner) as URL? ?? downloads
        super.init(contentRect: NSRect(x: 0, y: 0, width: 470, height: 190),
                   styleMask: [.titled], backing: .buffered, defer: false)
        title = L10n.tr("Save Capture Image")
        isReleasedWhenClosed = false
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: 14)
        heading.frame = NSRect(x: 22, y: 151, width: 420, height: 20)
        nameField.stringValue = suggested
        nameField.target = self
        nameField.action = #selector(save)
        nameField.cell?.sendsActionOnEndEditing = false
        nameField.frame = NSRect(x: 22, y: 112, width: 426, height: 25)
        nameField.setAccessibilityLabel(L10n.tr("File name"))
        nameField.identifier = .init("pi.capture.filename")
        location.lineBreakMode = .byTruncatingMiddle
        location.frame = NSRect(x: 23, y: 76, width: 295, height: 19)
        location.textColor = .secondaryLabelColor
        location.setAccessibilityLabel(L10n.tr("Folder"))
        updateLocation()
        status.textColor = .systemRed
        status.font = .systemFont(ofSize: 11)
        status.frame = NSRect(x: 22, y: 51, width: 426, height: 17)
        func button(_ view: NSButton, _ title: String, _ action: Selector, _ frame: NSRect) {
            view.bezelStyle = .rounded
            view.title = title
            view.frame = frame
            view.target = self
            view.action = action
        }
        button(chooseButton, L10n.tr("Choose Folder…"), #selector(choose), NSRect(x: 316, y: 68, width: 138, height: 32))
        button(cancelButton, L10n.tr("Cancel"), #selector(cancelOperation(_:)), NSRect(x: 244, y: 12, width: 102, height: 32))
        button(saveButton, L10n.tr("Save"), #selector(save), NSRect(x: 354, y: 12, width: 100, height: 32))
        cancelButton.keyEquivalent = "\u{1b}"
        saveButton.keyEquivalent = "\r"
        for view in [heading, nameField, location, status, chooseButton, cancelButton, saveButton] as [NSView] {
            contentView?.addSubview(view)
        }
        initialFirstResponder = nameField
        defaultButtonCell = saveButton.cell as? NSButtonCell
    }

    private func updateLocation() {
        location.stringValue = (folder.path as NSString).abbreviatingWithTildeInPath
        location.toolTip = folder.path
    }

    func present(over window: NSWindow, done: @escaping () -> Void) {
        guard window.attachedSheet == nil else { done(); return }
        // A browser's Save Page menu item may take Command-S before
        // AppKit consults the field editor. Intercept only this sheet's keys.
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self, self.sheetParent != nil, self.attachedSheet == nil,
                  self.isSaveShortcut(event) else { return event }
            self.save()
            return nil
        }
        window.beginSheet(self) { _ in
            if let monitor { NSEvent.removeMonitor(monitor) }
            // A cancellation can arrive in the very turn that attached the
            // sheet. Keep the overlay in its away state until the queued
            // resign-key check from opening the sheet has run.
            DispatchQueue.main.async { done() }
        }
        makeFirstResponder(nameField)
        let stem = (nameField.stringValue as NSString).deletingPathExtension
        nameField.currentEditor()?.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
    }

    private func isSaveShortcut(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command &&
            event.charactersIgnoringModifiers?.lowercased() == "s"
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if attachedSheet == nil {
            if event.keyCode == 53 { cancelOperation(nil); return true }
            if isSaveShortcut(event) {
                save()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        guard !writing, attachedSheet == nil else { return }
        sheetParent?.endSheet(self, returnCode: .cancel)
    }

    @objc private func choose() {
        guard !writing, attachedSheet == nil else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.allowsMultipleSelection = false
        picker.directoryURL = folder
        picker.beginSheetModal(for: self) { [weak self] response in
            guard let self, response == .OK, let url = picker.url else { return }
            self.folder = url
            self.updateLocation()
            self.status.stringValue = ""
        }
    }

    static func pngName(_ input: String) -> String? {
        var name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains(":"),
              name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        if !name.lowercased().hasSuffix(".png") { name += ".png" }
        return name.utf8.count <= 255 ? name : nil
    }

    @objc private func save() {
        guard !writing, attachedSheet == nil, sheetParent != nil else { return }
        guard let name = Self.pngName(nameField.stringValue) else {
            status.stringValue = L10n.tr("Choose a valid PNG file name.")
            makeFirstResponder(nameField)
            return
        }
        nameField.stringValue = name
        write(to: folder.appendingPathComponent(name, isDirectory: false), replacing: false)
    }

    enum Result { case saved, exists, failed }

    nonisolated static func store(_ data: Data, at file: URL, replacing: Bool) -> Result {
        let fm = FileManager.default
        func regular() -> Bool {
            let attributes = try? fm.attributesOfItem(atPath: file.path)
            return attributes?[.type] as? FileAttributeType == .typeRegular
        }
        do {
            if replacing {
                guard regular() else { return .failed }
                try data.write(to: file, options: .atomic)
            } else {
                try data.write(to: file, options: .withoutOverwriting)
            }
            return .saved
        } catch { return !replacing && regular() ? .exists : .failed }
    }

    private func setWriting(_ value: Bool) {
        writing = value
        nameField.isEnabled = !value
        for button in [saveButton, cancelButton, chooseButton] { button.isEnabled = !value }
    }

    private func write(to file: URL, replacing: Bool) {
        setWriting(true)
        let data = imageData
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Self.store(data, at: file, replacing: replacing)
            }.value
            guard let self, let parent = self.sheetParent else { return }
            self.setWriting(false)
            switch result {
            case .saved:
                if let owner = self.ownerWindow { Self.folders.setObject(self.folder as NSURL, forKey: owner) }
                parent.endSheet(self, returnCode: .OK)
            case .exists:
                let alert = NSAlert()
                alert.messageText = L10n.tr("Replace the existing file?")
                alert.informativeText = file.path
                alert.addButton(withTitle: L10n.tr("Cancel"))
                alert.addButton(withTitle: L10n.tr("Replace"))
                alert.beginSheetModal(for: self) { [weak self] response in
                    guard let self, self.sheetParent != nil, response == .alertSecondButtonReturn else { return }
                    self.write(to: file, replacing: true)
                }
            case .failed:
                self.status.stringValue = L10n.tr("Failed to Save Capture")
            }
        }
    }
}

/// Save Page As's Format pop-up (Chrome's "Web Page, Single File" and "Web Page, HTML Only");
/// switching it swaps the name's extension.
@MainActor
private final class SavePageFormat: NSObject {
    let view: NSView
    private let popup = NSPopUpButton(frame: .zero, pullsDown: false)
    private weak var panel: NSSavePanel?
    var selected: PageExportFormat { popup.indexOfSelectedItem == 0 ? .singleFile : .htmlOnly }

    static func choose(title: String, over window: NSWindow, completion: @escaping (PageExportFormat, URL?) -> Void) {
        // A scenario supplies the sheet's answer inside its own data folder.
        let env = ProcessInfo.processInfo.environment
        if env["CRA_TEST_SAVE_PAGE_HTML"] == "1", env["CRA_DATA_DIR"]?.isEmpty == false {
            completion(.htmlOnly, AppPaths.file("saved-page.html"))
            return
        }
        let panel = NSSavePanel()
        let format = SavePageFormat(panel: panel)
        panel.accessoryView = format.view
        let base = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = (base.isEmpty ? L10n.tr("Page") : base) + ".mhtml"
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { response in
            completion(format.selected, response == .OK ? panel.url : nil)
        }
    }

    init(panel: NSSavePanel) {
        self.panel = panel
        let label = NSTextField(labelWithString: L10n.tr("Format:"))
        popup.addItems(withTitles: [L10n.tr("Web Page, Single File"), L10n.tr("Web Page, HTML Only")])
        let row = NSStackView(views: [label, popup])
        row.edgeInsets = NSEdgeInsets(top: 10, left: 20, bottom: 10, right: 20)
        view = row
        super.init()
        popup.target = self
        popup.action = #selector(changed)
    }

    @objc private func changed() {
        guard let panel else { return }
        let name = (panel.nameFieldStringValue as NSString).deletingPathExtension
        panel.nameFieldStringValue = name + (selected == .singleFile ? ".mhtml" : ".html")
    }
}

extension MainWindowController: PageCommandHost {
    var commandBrowser: CraBrowser? { currentBrowser }
    var commandFocusRevision: UInt { browsers.askOnPageFocusRevision }
    var commandPage: (url: String, title: String)? {
        guard let item = selectedTabID.flatMap({ store.item($0) }), let tab = item.tab else { return nil }
        return (tab.url, item.displayTitle)
    }
    var commandWindow: NSWindow? { window }
    var commandPageScreenRect: NSRect? { browsers.visibleRuntime.flatMap(pageScreenRect) }
    var commandPageColor: String? { browsers.visibleRuntime?.themeColor }
    func showCommandToast(_ text: String, action: ShinyToast.Action?) { showToast(text, action: action) }
}

extension LittleWindowController: PageCommandHost {
    var commandBrowser: CraBrowser? { browser }
    var commandFocusRevision: UInt { 0 }
    var commandPage: (url: String, title: String)? {
        hasPage ? (currentURL, browser?.currentTitle ?? state.title) : nil
    }
    var commandWindow: NSWindow? { window }
    var commandPageScreenRect: NSRect? {
        guard let view = browser?.containerView, let w = view.window, w === window, !view.isHiddenOrHasHiddenAncestor else { return nil }
        return w.convertToScreen(view.convert(view.bounds, to: nil))
    }
    var commandPageColor: String? { state.themeColor }
    func showCommandToast(_ text: String, action: ShinyToast.Action?) { showToast(text, action: action) }
}

/// Messages' compose window for a capture (#2154): shown over the capture's window, and `done` once it has gone, sent or
/// not, so the capture it came from takes the keys back.
@MainActor
final class CaptureShare: NSObject, NSSharingServiceDelegate {
    private static var live: Set<CaptureShare> = []
    private let window: NSWindow?
    private let done: () -> Void

    private init(window: NSWindow?, done: @escaping () -> Void) {
        self.window = window
        self.done = done
    }

    static func perform(_ service: NSSharingService, items: [Any], from window: NSWindow?, done: @escaping () -> Void) {
        let share = CaptureShare(window: window, done: done)
        live.insert(share)
        service.delegate = share
        service.perform(withItems: items)
    }

    private func end() {
        guard Self.live.remove(self) != nil else { return }
        done()
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, sourceWindowForShareItems items: [Any],
                                    sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? {
        MainActor.assumeIsolated { window }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        MainActor.assumeIsolated { end() }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        MainActor.assumeIsolated { end() }
    }
}
