import AppKit
import SwiftUI
import CraCore
import UniformTypeIdentifiers

@MainActor
final class PiSharedDocuments: NSObject, NSWindowDelegate {
    private static var current: PiSharedDocuments?
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 666),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    private let model: PiDocumentPanel

    private init(profile: UUID?) {
        model = PiDocumentPanel(profile: profile)
        super.init()
        window.title = "Shared Documents"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: PiDocumentsView(model: model))
        window.contentMinSize = NSSize(width: 825, height: 580)
        window.setContentSize(NSSize(width: 940, height: 666))
        window.center()
    }

    static func present() {
        guard let app = NSApp.delegate as? AppDelegate, let main = app.main else { return }
        guard !main.isIncognito else { main.showToast("Use a regular window to manage shared copies"); return }
        let profile = app.store.profileID(space: main.focusedSpaceID)
        if let current, current.model.profile != profile {
            guard current.windowShouldClose(current.window) else { return }
            current.window.close()
        }
        let panel = current ?? PiSharedDocuments(profile: profile)
        current = panel
        panel.model.reload()
        panel.window.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !model.busy && model.mayDiscard() }
    func windowDidMiniaturize(_ notification: Notification) { model.stopActivity() }
    func windowWillClose(_ notification: Notification) {
        model.stopActivity()
        window.contentView = nil
        Self.current = nil
    }
}

@MainActor private final class PiDocumentPanel: ObservableObject {
    let profile: UUID?
    let library: PiShareLibrary
    let viewer: PiViewer
    @Published private(set) var viewerStatus = PiViewer.Status.offline
    var notes: PiNoteStore { PiNoteStore(root: AppPaths.supportDir, profile: profile) }
    @Published var books: [PiShareBook] = []
    @Published var selected: UUID?
    @Published var version: UUID?
    @Published var title = ""
    @Published var text = ""
    @Published var message = ""
    @Published private(set) var people: [String] = []
    @Published private(set) var activitySession: UUID?
    @Published private(set) var activePeople: [String]?
    private var activityTask: Task<Void, Never>?
    private var activityExpiry: Task<Void, Never>?
    private let activityInterval: Duration
    private let activityNow: () -> Date
    private let accessLifetime: Duration
    private var accessExpiry: Task<Void, Never>?
    @Published var busy = false
    var book: PiShareBook? { books.first { $0.id == selected } }
    var revision: PiShareRevision? { book?.history.first { $0.id == version } }
    var dirty: Bool {
        guard let content = revision?.content else { return false }
        return title != content.title || (content.lines != nil && text != content.body)
    }

    init(profile: UUID?, accessLifetime: Duration = .seconds(60),
         activityInterval: Duration = .seconds(20), activityNow: @escaping () -> Date = Date.init) {
        self.activityInterval = activityInterval
        self.activityNow = activityNow
        self.profile = profile
        self.accessLifetime = accessLifetime
        viewer = PiViewer(directory: AppPaths.supportDir.appendingPathComponent("ViewerLinks-" + (profile?.uuidString ?? "Default"), isDirectory: true))
        library = PiShareLibrary(folder: AppPaths.supportDir.appendingPathComponent("SharedCopies-" + (profile?.uuidString ?? "Default")))
    }

    /// Viewing or refreshing a revision is not consent to publish activity.
    /// Opt-in belongs to this selection, never to the saved book or profile.
    func startActivity() {
        guard PiSharedCloud.supported, !busy, activitySession == nil,
              let item = book, item.remote != nil, let address = item.address, item.role != .revoked else { return }
        let announce = item.role.writes
        let detail = announce
            ? "While this copy is open, Pi checks iCloud every 20 seconds and shares an activity timestamp with the invited participants. The last timestamp can remain in iCloud. It disappears from the active list after one minute. No edits are sent."
            : "Pi checks this document’s activity in iCloud every 20 seconds. As a viewer, you won’t publish an activity timestamp or send edits."
        guard confirm(announce ? "Share activity in “\(item.current.content.title)”?" : "Check activity for this document?",
                      detail, announce ? "Share Activity" : "Check Activity"),
              book?.id == item.id, book?.role == item.role, book?.address == address, !busy else { return }
        let document = item.id
        let session = UUID()
        activitySession = session
        activityTask = Task { [weak self] in
            guard self?.activitySession == session, !Task.isCancelled else { return }
            do {
                let service = try await PiSharedCloud.connect()
                while !Task.isCancelled, self?.activitySession == session {
                    let result = try await service.activity(document, address: address, announce: announce)
                    guard self?.activitySession == session, !Task.isCancelled else { return }
                    guard result.document == document else { throw PiShareIssue.invalid }
                    self?.showAccess(result.members, for: document)
                    self?.setActivity(result, session: session)
                    try await Task.sleep(for: self?.activityInterval ?? .seconds(20))
                }
            } catch {
                guard let self, self.activitySession == session else { return }
                self.stopActivity()
                self.message = "Activity stopped. Refresh access to try again. Local edits are unchanged."
            }
        }
    }

    /// Keep a separate expiry timer. An offline peer, a stalled request or a
    /// canceled poll must never keep another person's indicator alive.
    private func setActivity(_ snapshot: PiDocumentActivity, session: UUID) {
        guard session == activitySession, selected == snapshot.document else { return }
        activityExpiry?.cancel()
        let now = activityNow()
        let recent = snapshot.recent(at: now)
        activePeople = recent.map(\.name)
        guard let oldest = recent.last else { activityExpiry = nil; return }
        let delay = PiDocumentActivity.lifetime - now.timeIntervalSince(oldest.date)
        activityExpiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.setActivity(snapshot, session: session)
        }
    }

    func stopActivity() {
        guard activitySession != nil else { return }
        activitySession = nil
        activityTask?.cancel()
        activityTask = nil
        activityExpiry?.cancel()
        activityExpiry = nil
        activePeople = nil
        clearAccess()
    }

    // These are access snapshots, never a claim that someone is online.
    // Expiry only hides names. It cannot change permissions or start a request.
    private func clearAccess() {
        accessExpiry?.cancel()
        accessExpiry = nil
        people = []
    }

    private func showAccess(_ members: [String], for id: UUID) {
        guard selected == id, let book, book.role != .revoked else { return }
        clearAccess()
        guard !members.isEmpty else { return }
        people = members
        let lifetime = accessLifetime
        accessExpiry = Task { [weak self] in
            do { try await Task.sleep(for: lifetime) } catch { return }
            guard !Task.isCancelled, let self, self.selected == id else { return }
            self.people = []
            self.accessExpiry = nil
        }
    }

    func reload() {
        stopActivity()
        clearAccess()
        perform {
            books = try library.list()
            if selected == nil, let first = books.first { select(first) }
            refreshViewer()
        }
    }

    func perform(_ action: () throws -> Void) {
        do { try action() } catch { message = error.localizedDescription }
    }

    func confirm(_ headline: String, _ detail: String, _ action: String, review: String? = nil,
                 original: NSScrollView? = nil) -> Bool {
        let alert = NSAlert()
        alert.messageText = headline
        alert.informativeText = detail
        if let original {
            alert.accessoryView = original
        } else if let review {
            let scroll = NSTextView.scrollableTextView()
            scroll.frame = NSRect(x: 0, y: 0, width: 410, height: 154)
            guard let text = scroll.documentView as? NSTextView else { return false }
            text.isEditable = false
            text.isRichText = false
            text.isAutomaticLinkDetectionEnabled = false
            text.textContainerInset = NSSize(width: 6, height: 6)
            text.font = .systemFont(ofSize: 13)
            text.string = review
            text.setAccessibilityLabel("Review text and link parameters")
            alert.accessoryView = scroll
        }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: action)
        return alert.runModal() == .alertSecondButtonReturn
    }

    func mayDiscard() -> Bool { !dirty || confirm("Discard unsaved edits?", "Saved revisions stay on this Mac.", "Discard Edits") }

    func select(_ item: PiShareBook, revision: PiShareRevision? = nil) {
        let row = revision ?? item.current
        if selected != item.id || item.role == .revoked {
            stopActivity()
            clearAccess()
        }
        selected = item.id
        version = row.id
        refreshViewer()
        title = row.content.title
        text = row.content.body
        message = ""
    }

    func put(_ item: PiShareBook, _ status: String, keepSelection: Bool = false) throws {
        try library.save(item)
        books.removeAll { $0.id == item.id }
        books.insert(item, at: 0)
        // A delayed reply can update the original library entry, never
        // change which document the reader is viewing or overwrite a draft.
        if keepSelection && (selected != item.id || dirty) { return }
        select(item)
        message = status
    }

    func pick(easel: Bool, replacing: Bool = false, noteSnapshot: Bool = false) {
        perform {
            let options: [(UUID, String)]
            if easel { options = EaselFiles.all().map { ($0.id, $0.title) } }
            else { options = try notes.index().entries.map { ($0.id, $0.displayTitle) } }
            guard !options.isEmpty else { message = easel ? "No saved Easels." : "No Notes in this profile."; return }
            let alert = NSAlert()
            alert.messageText = noteSnapshot ? "Review a saved Note" : (easel ? "Copy a saved Easel" : "Copy a saved Note")
            alert.informativeText = noteSnapshot
                ? "Review the text and choose pictures for an independent snapshot. Nothing goes into shared history."
                : "This creates a separate local copy. Changes to the original stay separate."
            let picker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 360, height: 29), pullsDown: false)
            for (index, option) in options.enumerated() { picker.addItem(withTitle: "\(index + 1). \(option.1)") }
            alert.accessoryView = picker
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: noteSnapshot ? "Review" : "Copy Locally")
            guard alert.runModal() == .alertSecondButtonReturn, options.indices.contains(picker.indexOfSelectedItem) else { return }
            let id = options[picker.indexOfSelectedItem].0
            let content: PiShareContent
            if easel {
                var copy = try PiDocumentArchive.Board.read(EaselFiles.current(id), folder: EaselFiles.folder).prepared()
                if copy.easel.title.isEmpty { copy.easel.title = "Untitled Easel" }
                if replacing, let original = book?.current.content.easel { copy.easel.id = original.id }
                content = PiShareContent(title: copy.easel.title, easel: copy.easel, pictures: copy.pictures)
            } else {
                let note = try notes.load(id).note
                content = .note(note.displayTitle, note.body)
                if noteSnapshot {
                    reviewSnapshot(content, notePictures: note.pictures ?? [:])
                    return
                }
                if let pictures = note.pictures, !pictures.isEmpty {
                    guard confirm("Copy text only?", "Shared Note revisions omit all \(pictures.count) pictures. To include pictures in a file, cancel and choose Review Note Snapshot.", "Copy Text Only") else { return }
                }
            }
            if replacing, var item = book {
                try item.record(content)
                try put(item, "A new local version is saved. The previous version is in history.")
            } else { try put(PiShareBook(content), "Saved on this Mac. Nothing was sent.") }
        }
    }

    func update(_ change: (inout PiShareBook) throws -> Void, status: String) {
        guard var item = book else { return }
        perform { try change(&item); try put(item, status) }
    }

    func save() {
        update({ item in
            let content = try item.current.content.editing(title: title, body: text)
            try item.record(content)
        }, status: "Revision saved on this Mac.")
    }

    func reviewSnapshot(_ content: PiShareContent, notePictures: [String: Data] = [:]) {
        perform {
            let draft = try content.snapshotDraft(notePictures: notePictures)
            reviewSnapshot(draft.excerpt, pictures: draft.pictures)
        }
    }

    /// The review is a throwaway copy. Only a final text-link confirmation
    /// touches the clipboard. Selected images always go to a local HTML file.
    func reviewSnapshot(_ original: PiSnapshot, importing: Bool = false, pictures: [PiSnapshot.Picture] = []) {
        let prompt = NSAlert()
        prompt.messageText = importing ? "Review this \(original.kind) excerpt" : "Review a fixed snapshot"
        let guidance = importing
            ? "Anyone can create or change a link. Check the text before saving an independent Note. Images and layout are omitted."
            : "Anyone with the copy can read it. You can’t revoke it. Remove private text and link parameters. Layout and drawings are omitted. " +
                (pictures.isEmpty ? "A link includes only the title and text." :
                    "Choose pictures for an HTML file with still PNGs up to 420 px. Leave all unchecked for a text link.")
        prompt.informativeText = guidance
        let imageHeight: CGFloat = pictures.isEmpty ? 0 : (pictures.count == 1 ? 76 : 146)
        let textHeight: CGFloat = pictures.isEmpty ? 200 : 134
        let form = NSView(frame: NSRect(x: 0, y: 0, width: 410, height: imageHeight + textHeight + 36))
        let name = NSTextField(frame: NSRect(x: 0, y: imageHeight + textHeight + 8, width: 410, height: 26))
        name.stringValue = original.title
        name.setAccessibilityLabel("Snapshot title")
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: imageHeight, width: 410, height: textHeight)
        guard let excerpt = scroll.documentView as? NSTextView else { return }
        excerpt.isRichText = false
        excerpt.isAutomaticLinkDetectionEnabled = false
        excerpt.isAutomaticTextReplacementEnabled = false
        excerpt.isAutomaticQuoteSubstitutionEnabled = false
        excerpt.isAutomaticDashSubstitutionEnabled = false
        excerpt.font = .systemFont(ofSize: 13)
        excerpt.textContainerInset = NSSize(width: 4, height: 6)
        excerpt.string = original.text
        excerpt.setAccessibilityLabel("Snapshot text")
        form.addSubview(name)
        form.addSubview(scroll)
        let options = PictureList(pictures, height: imageHeight)
        if !pictures.isEmpty { form.addSubview(options.scroll) }
        prompt.accessoryView = form
        prompt.addButton(withTitle: "Cancel")
        prompt.addButton(withTitle: importing ? "Save Local Note" : "Continue")
        while prompt.runModal() == .alertSecondButtonReturn {
            let item = PiSnapshot(kind: original.kind, title: name.stringValue, text: excerpt.string)
            do {
                let selected = options.selection
                if !selected.isEmpty {
                    try saveSnapshot(item, pictures: selected, omitted: pictures.count - selected.count)
                    return
                }
                let link = try item.link()
                let note = PiShareContent.note(item.title, item.text)
                if importing {
                    try put(PiShareBook(note), "Saved a separate local Note.")
                } else {
                    let warning = item.hasSensitiveText ? "The excerpt may contain a private link, address or token. " : ""
                    let omission = pictures.isEmpty ? "" : "All \(pictures.count) pictures and their descriptions are omitted. "
                    guard confirm("Copy a public link?", warning + omission + "Anyone with the link can read it, including in browser history. You can’t revoke it.", "Copy Link") else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link, forType: .string)
                    message = "Text link copied. Anyone with the link can read it."
                }
                return
            } catch PiSnapshot.Issue.large where !importing {
                if confirm("Too long for a link", "Save the edited text without pictures as an HTML file, or cancel to shorten it.", "Save Text File…") {
                    perform { try saveSnapshot(item, pictures: [], omitted: pictures.count) }
                    return
                }
            } catch {
                prompt.informativeText = error.localizedDescription + " " + guidance
            }
        }
    }

    /// The controls hold only the reviewed, re-rendered pixels and alt text.
    /// The saved HTML uses precisely these bytes, even if the source changes.
    @MainActor private struct PictureList {
        private var rows: [(NSButton, NSTextField, PiSnapshot.Picture)] = []
        let scroll = NSScrollView()

        init(_ pictures: [PiSnapshot.Picture], height: CGFloat) {
            guard !pictures.isEmpty else { return }
            scroll.frame = NSRect(x: 0, y: 0, width: 410, height: height - 6)
            scroll.hasVerticalScroller = true
            scroll.borderType = .bezelBorder
            let list = NSView(frame: NSRect(x: 0, y: 0, width: 388, height: CGFloat(pictures.count) * 68))
            for (index, photo) in pictures.enumerated() {
                let top = CGFloat(pictures.count - index - 1) * 68
                let preview = NSImageView(frame: NSRect(x: 6, y: top + 6, width: 62, height: 56))
                preview.image = NSImage(data: photo.png)
                preview.imageScaling = .scaleProportionallyUpOrDown
                preview.setAccessibilityLabel(photo.alt)
                let size = ByteCountFormatter.string(fromByteCount: Int64(photo.png.count), countStyle: .file)
                let include = NSButton(checkboxWithTitle: "Picture \(index + 1) · \(photo.width) × \(photo.height) · \(size) PNG",
                                       target: nil, action: nil)
                include.frame = NSRect(x: 76, y: top + 35, width: 310, height: 24)
                include.state = .off
                let alt = NSTextField(frame: NSRect(x: 78, y: top + 6, width: 302, height: 24))
                alt.stringValue = photo.alt
                alt.placeholderString = "Alt text"
                alt.setAccessibilityLabel("Alt text for picture \(index + 1)")
                for view in [preview, include, alt] as [NSView] { list.addSubview(view) }
                rows.append((include, alt, photo))
            }
            scroll.documentView = list
            list.scroll(NSPoint(x: 0, y: max(0, list.frame.height - scroll.contentSize.height)))
        }

        var selection: [PiSnapshot.Picture] {
            rows.compactMap { button, description, photo in
                guard button.state == .on else { return nil }
                var selected = photo
                selected.alt = description.stringValue
                return selected
            }
        }
    }

    private func saveSnapshot(_ item: PiSnapshot, pictures: [PiSnapshot.Picture], omitted: Int) throws {
        let data = try item.file(pictures: pictures)
        let sensitiveAlt = pictures.contains { PiSnapshot(kind: item.kind, title: item.title, text: $0.alt).hasSensitiveText }
        let warning = item.hasSensitiveText || sensitiveAlt ? "Check private links, addresses and tokens. " : ""
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Pi " + item.kind + ".html"
        let size = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
        panel.message = warning + "Anyone with this file can read it. Pictures included \(pictures.count) · omitted \(omitted). \(size) total. Pi won’t upload it or change the clipboard."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try data.write(to: url, options: .atomic)
        message = "Snapshot exported."
    }

    func importSnapshot() {
        guard let link = field("Open a Pi text link", "Paste a Pi snapshot link to review its contents on this Mac.", "Review") else { return }
        perform { reviewSnapshot(try PiSnapshot.read(link), importing: true) }
    }

    /// Full exports and private revisions cannot omit individual parts. Review
    /// the exact text and originals before opening a file or cloud connection.
    @MainActor struct OriginalReview {
        let view: NSScrollView
        let warning: String

        init(_ content: PiShareContent, html: Bool) throws {
            try content.validate()
            var fields = [content.summary]
            // HTML embeds the pictures, but omits their filenames and capture titles.
            let names = content.pictures.keys.sorted()
            if !html {
                for card in content.easel?.items ?? [] {
                    if case .capture(let capture) = card.kind, let title = capture.title { fields.append(title) }
                }
            }
            let reviewed = fields.joined(separator: "\n")
            let checked = html ? reviewed : ([reviewed] + names).joined(separator: "\n")
            let excerpt = PiSnapshot(kind: content.kind, title: content.title, text: checked)
            try excerpt.validate()
            warning = excerpt.hasSensitiveText ? "Check link parameters, addresses and tokens below. " : ""
            view = NSTextView.scrollableTextView()
            view.frame = NSRect(x: 0, y: 0, width: 410, height: 164)
            guard let text = view.documentView as? NSTextView, let storage = text.textStorage else { throw PiShareIssue.invalid }
            text.isEditable = false
            text.isAutomaticLinkDetectionEnabled = false
            text.textContainerInset = NSSize(width: 6, height: 6)
            text.setAccessibilityLabel("Review title, text, links and pictures")
            let font = NSFont.systemFont(ofSize: 13)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.textColor]
            storage.setAttributedString(NSAttributedString(string: content.title + "\n\n" + reviewed, attributes: attrs))
            for (index, name) in names.enumerated() {
                guard let data = content.pictures[name] else { throw PiShareIssue.invalid }
                let raster = try PiDocumentArchive.Board.image(data).preview
                let size = NSSize(width: raster.width, height: raster.height)
                let scale = min(1, 200 / size.width, 120 / size.height)
                let preview = NSImage(cgImage: raster, size: NSSize(width: size.width * scale, height: size.height * scale))
                let label = "Picture \(index + 1)" + (html ? "" : " · " + name)
                preview.accessibilityDescription = label
                let attachment = NSTextAttachment()
                attachment.image = preview
                storage.append(NSAttributedString(string: "\n\n" + label + "\n", attributes: attrs))
                storage.append(NSAttributedString(attachment: attachment))
            }
        }
    }

    func export(_ content: PiShareContent, html: Bool) {
        perform {
            let review = try OriginalReview(content, html: html)
            let data: Data
            let ext: String
            if html {
                data = try content.html()
                ext = "html"
            } else if let board = content.easel {
                data = try PiDocumentArchive(easels: [.init(easel: board, pictures: content.pictures)]).encoded()
                ext = "json"
            } else {
                data = Data(("# " + content.title + "\n\n" + content.body).utf8)
                ext = "md"
            }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Pi " + content.kind + "." + ext
            let disclosure = ext == "md" ? "Picture data is omitted. Markdown references remain." :
                "Includes \(content.pictures.count) original pictures with their metadata."
            let layout = ext == "json" ? " Includes drawings, layout and capture dates." : ""
            panel.message = review.warning + "This snapshot cannot be updated or revoked. Anyone with the file can read it. " +
                disclosure + layout + " Cancel and choose Review Snapshot to remove content."
            panel.accessoryView = review.view
            if panel.runModal() == .OK, let url = panel.url {
                try data.write(to: url, options: .atomic)
                message = "Snapshot exported."
            }
        }
    }

    func field(_ heading: String, _ body: String, _ action: String) -> String? {
        let alert = NSAlert()
        alert.messageText = heading
        alert.informativeText = body
        let box = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 27))
        alert.accessoryView = box
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: action)
        alert.window.initialFirstResponder = box
        guard alert.runModal() == .alertSecondButtonReturn else { return nil }
        let value = box.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    func cloud(_ action: @escaping @MainActor (PiSharedCloud) async throws -> Void) {
        guard !busy, PiSharedCloud.supported else { return }
        let requested = selected
        stopActivity()
        clearAccess()
        busy = true
        message = "Checking the Apple Account…"
        Task {
            defer { busy = false }
            do {
                let service = try await PiSharedCloud.connect()
                guard selected == requested else { return }
                try await action(service)
            } catch {
                guard selected == requested else { return }
                clearAccess()
                message = ((error as? PiShareIssue) ?? .offline).localizedDescription
            }
        }
    }

    func exchange(send: Bool) {
        guard !busy, !dirty, var item = book else { return }
        if send {
            let data = item.current.content
            guard item.pending == item.head else { return }
            let review: OriginalReview
            do { review = try OriginalReview(data, html: false) }
            catch { message = error.localizedDescription; return }
            let layout = data.easel == nil ? "" : "Includes drawings, layout and capture dates. "
            guard confirm("Send “\(data.title)” to iCloud?",
                review.warning + layout + "This sends all text, links and \(data.pictures.count) images with their names and metadata. " +
                    "Only invited people can read the latest shared copy. Changes cannot recall prior exports. Cancel to edit first.",
                "Send This Revision", original: review.view) else { return }
        }
        cloud { [self] service in
            if item.address == nil {
                guard send else { throw PiShareIssue.invalid }
                item.address = service.myAddress
                try library.save(item)
            }
            let members: [String]
            do { members = try await item.exchange(service, send: send) }
            catch { try put(item, "", keepSelection: true); throw error }
            let status = item.conflict != nil ? "Both edits were kept. Review the shared version in history." :
                item.head == item.remote ? "Shared version is current." : "Local changes need review before sending."
            try put(item, status, keepSelection: true)
            showAccess(members, for: item.id)
        }
    }

    func copy(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        message = "Private link copied. Only invited Apple Accounts can open it in Pi."
    }

    func refreshViewer() {
        let next = selected.map(viewer.status) ?? .offline
        if viewerStatus != next { viewerStatus = next }
    }

    var viewerLabel: String {
        if viewerStatus.damaged { return "Check viewer file" }
        if let pub = viewerStatus.publication {
            if !viewerStatus.active { return "Viewer offline · link retained" }
            return pub.revision == book?.head ? "Live on this Mac" : "Earlier version live"
        }
        return viewerStatus.port == nil ? "Local export only" : "Viewer ready"
    }

    func viewerSetup() {
        guard confirm("Optional local viewer",
            "From the Pi source folder, run python3 -I scripts/pi-viewer.py with the quoted folder path below. Only browsers on this Mac can use a link. Stopping the viewer pauses access. Restarting on the same port restores it. Revoke a link to end future access.",
            "Copy Folder Path", review: viewer.directory.path) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(viewer.directory.path, forType: .string)
        message = "Copied the private viewer folder path. Keep it outside shared or synced folders."
    }

    func publishViewer() {
        guard !busy, !dirty, let item = book, version == item.head else { return }
        defer { refreshViewer() }
        perform {
            let state = viewer.status(item.id)
            guard !state.damaged else { throw PiViewer.Issue.damaged }
            guard state.port != nil else { throw PiViewer.Issue.unavailable }
            guard state.publication == nil || state.active else { throw PiViewer.Issue.changed }
            let excerpt = try viewer.excerpt(item)
            let warning = excerpt.hasSensitiveText ? "Review link parameters, addresses and tokens carefully. " : ""
            let action = state.active ? "Update Viewer" : "Publish on This Mac"
            guard confirm(state.active ? "Replace the published text?" : "Create a viewer link?",
                warning + "Anyone with the link on this Mac can read and save the title and text below, including links. Pictures, drawings and layout are omitted. The viewer must be running. This link changes only when you update it. Revocation can’t remove saved copies.",
                action, review: excerpt.title + "\n\n" + excerpt.text) else { return }
            guard selected == item.id, version == item.head, book?.head == item.head, !dirty else { throw PiViewer.Issue.changed }
            try viewer.publish(item, expected: state, reviewed: excerpt)
            message = state.active ? "Viewer updated. Open the same link again to see the new version." :
                "Published locally. Use Viewer Link to copy the address. Anyone with the link on this Mac can read it."
        }
    }

    func copyViewer() {
        guard !busy, let item = book, item.role == .owner else { return }
        defer { refreshViewer() }
        perform {
            let state = viewer.status(item.id)
            guard state.active, let excerpt = state.publication?.content else { throw PiViewer.Issue.unavailable }
            guard confirm("Copy the published version’s link?",
                "Anyone with this link on this Mac can read the published text and future updates. The link can appear in the clipboard and browser history. The viewer must be running.",
                "Copy Viewer Link", review: excerpt.title + "\n\n" + excerpt.text) else { return }
            guard selected == item.id else { return }
            let link = try viewer.link(item.id, expected: state)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(link.absoluteString, forType: .string)
            message = "Viewer link copied. Only browsers on this Mac can use it while the viewer runs."
        }
    }

    func revokeViewer() {
        guard !busy, let item = book else { return }
        defer { refreshViewer() }
        perform {
            let state = viewer.status(item.id)
            guard let excerpt = state.publication?.content else { throw PiViewer.Issue.changed }
            guard confirm("Revoke this viewer link?",
                "The old link will stop serving text, even after the viewer restarts. Already open pages and saved copies may still show it. Local history and private invitations stay intact.",
                "Revoke Link", review: excerpt.title + "\n\n" + excerpt.text) else { return }
            guard selected == item.id else { return }
            try viewer.revoke(item.id, expected: state)
            message = "Link revoked. Publishing again creates a different link."
        }
    }

    func manage(_ item: PiShareBook, role: PiShareRole?) {
        let action = role.map { "Invite as " + $0.rawValue } ?? "Revoke Access"
        guard let email = field(action, "Apple Account email for “\(item.current.content.title)”. This sends the address to Apple. Saved exports remain available after revocation.", action) else { return }
        cloud { [self] service in
            if let role {
                let link = try await service.invite(email, role: role, book: item)
                guard selected == item.id else { return }
                copy(link)
            } else {
                try await service.revoke(email, book: item)
                guard selected == item.id else { return }
                message = "Access removed."
            }
            let copy = try await service.fetch(item.id, address: service.myAddress)
            showAccess(copy.members, for: item.id)
        }
    }

    func accept() {
        guard let link = field("Review a Pi invitation", "Enter a private iCloud sharing link. Pi will ask Apple to verify this invitation before you accept.", "Review"),
              let url = URL(string: link) else { return }
        cloud { [self] service in
            let invite = try await service.inspect(url)
            guard !books.contains(where: { $0.id == invite.id }) else { throw PiShareIssue.duplicate }
            guard confirm("Join “\(invite.title)”?", "\(invite.owner) invited you as a \(invite.role.rawValue). Accepting shares your Apple Account identity with the participants.", "Accept") else {
                message = "Invitation not accepted."
                return
            }
            try put(try await service.accept(invite), "Invitation accepted.")
        }
    }
}

@MainActor private struct PiDocumentsView: View {
    @ObservedObject var model: PiDocumentPanel
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar.frame(width: 223)
                Divider()
                if let book = model.book, let row = model.revision { detail(book, row) }
                else {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.on.doc").font(.system(size: 36)).foregroundStyle(.secondary)
                        Text("Start with a local copy").font(.title2.bold())
                        Text("Pick a Note or Easel. Keep revisions here and export a snapshot whenever you like.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 350)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.disabled(model.busy)
            Divider()
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Text(model.message.isEmpty ? "Edits stay on this Mac until you approve and send a revision." : model.message)
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
            }.padding(14)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            model.stopActivity()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshViewer()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Shared copies", systemImage: "doc.on.doc").font(.headline)
            Menu("New Copy…") {
                Button("From a Note…") { model.pick(easel: false) }
                Button("From an Easel…") { model.pick(easel: true) }
                Button("From a Pi Link…") { model.importSnapshot() }
                Button("Blank Note") { model.perform { try model.put(PiShareBook(.note("Untitled Note", "")), "New local Note.") } }
            }.disabled(model.dirty)
            Button("Review Note Snapshot…") { model.pick(easel: false, noteSnapshot: true) }
                .help("Choose text and pictures from a saved Note without adding them to shared history.")
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(model.books) { book in
                        Button {
                            if model.mayDiscard() { model.select(book) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: book.current.content.title).fontWeight(.medium).lineLimit(2)
                                Text(label(book)).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(9)
                                .background(book.id == model.selected ? Color.accentColor.opacity(0.14) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 9))
                        }.buttonStyle(.plain)
                    }
                }
            }
            Divider()
            if PiSharedCloud.supported {
                Text("Private iCloud links are limited to invited Apple Accounts with Pi.").font(.callout)
                Button("Review Invitation…") { model.accept() }.disabled(model.dirty)
            } else {
                Label("iCloud unavailable", systemImage: "icloud.slash").font(.headline)
                Text("Private iCloud sharing is unavailable. You can save revisions, copy public text links and export snapshots.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(16).background(.quaternary.opacity(0.45))
    }

    private func label(_ book: PiShareBook) -> String {
        if book.conflict != nil { return "Review both versions" }
        if book.pending != nil { return "Queued on this Mac" }
        if book.remote == nil { return "Local " + book.current.content.kind }
        return book.role.rawValue + (book.head == book.remote ? " · Shared" : " · Local edits")
    }

    private func detail(_ book: PiShareBook, _ row: PiShareRevision) -> some View {
        let editable = book.canEdit && book.head == row.id
        return VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(row.content.kind + "   ·   " + (model.dirty ? "Unsaved edits" : label(book))).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Menu("History (\(book.history.count))") {
                    ForEach(Array(book.history.reversed())) { r in
                        Button(historyLabel(r, book)) { if model.mayDiscard() { model.select(book, revision: r) } }
                    }
                }.fixedSize()
                Menu("Export") {
                    Button("Review Snapshot…") { model.reviewSnapshot(row.content) }
                    Divider()
                    Button(row.content.pictures.isEmpty ? "Read-only HTML…" : "Original HTML with All Pictures…") { model.export(row.content, html: true) }
                    Button(row.content.lines != nil ? "Markdown…" : "Editable Pi archive…") { model.export(row.content, html: false) }
                }.fixedSize().disabled(model.dirty)
            }
            TextField("Title", text: $model.title).font(.title2.bold()).textFieldStyle(.plain).disabled(!editable)
            if row.content.lines != nil {
                TextEditor(text: $model.text).font(.body).disabled(!editable)
                    .padding(9).background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(verbatim: row.content.summary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(row.content.pictures.keys.sorted(), id: \.self) { key in
                            if let data = row.content.pictures[key], let image = NSImage(data: data) {
                                Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 182)
                            }
                        }
                    }
                }
                Text("\(row.content.pictures.count) attached images. Captures are static.").foregroundStyle(.secondary)
            }
            if book.role == .owner || model.viewerStatus.blocksRemoval {
                HStack {
                    Label(model.viewerLabel, systemImage: model.viewerStatus.active ? "link" : "desktopcomputer")
                        .font(.callout).lineLimit(1)
                    if model.viewerStatus.active {
                        Text("Anyone with the link on this Mac").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Menu("Viewer Link") {
                        if model.viewerStatus.port != nil && !model.viewerStatus.damaged {
                            if !model.viewerStatus.blocksRemoval || model.viewerStatus.active {
                                Button(model.viewerStatus.active ? "Review Update…" : "Review & Publish…") { model.publishViewer() }
                                    .disabled(!editable || model.dirty || book.role != .owner)
                            }
                            if model.viewerStatus.active && book.role == .owner {
                                Button("Copy Viewer Link…") { model.copyViewer() }
                            }
                        }
                        if model.viewerStatus.publication != nil {
                            Button("Revoke Link…", role: .destructive) { model.revokeViewer() }
                        }
                        Divider()
                        Button("Check Viewer Status") { model.refreshViewer() }
                        Button("Set Up Local Viewer…") { model.viewerSetup() }
                    }.fixedSize()
                }
            }
            if PiSharedCloud.supported && book.remote != nil && book.role != .revoked {
                participants(book)
            }
            Divider()
            editActions(book, row)
            if PiSharedCloud.supported && row.id == book.head {
                if book.role != .revoked {
                    sharing(book).disabled(model.dirty)
                } else if book.address?.participant == true && book.remote != nil {
                    // A permission change may have removed write access only.
                    // Retry a read explicitly, without requeuing a denied edit.
                    Button("Check Access Again") { model.exchange(send: false) }
                        .help("Refresh access and edits without sending any local changes.")
                        .disabled(model.dirty)
                }
            }
        }.padding(21)
    }

    private func participants(_ book: PiShareBook) -> some View {
        HStack(spacing: 10) {
            if !model.people.isEmpty {
                Menu {
                    Section("Last checked access") {
                        ForEach(Array(model.people.enumerated()), id: \.offset) { _, member in Text(verbatim: member) }
                    }
                    if let active = model.activePeople, !active.isEmpty {
                        Section("Active in the last minute") {
                            ForEach(Array(active.enumerated()), id: \.offset) { _, member in Text(verbatim: member) }
                        }
                    }
                } label: {
                    Label("People (\(model.people.count))", systemImage: "person.2")
                }.fixedSize()
            }
            if let active = model.activePeople {
                Text(active.isEmpty ? "No recent activity from others" : "Active in the last minute · " + active.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            } else if model.activitySession != nil {
                Text("Checking activity…").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if model.activitySession != nil {
                Button("Stop Activity") { model.stopActivity() }
            } else {
                Button(book.role.writes ? "Share Activity…" : "Check Activity…") { model.startActivity() }
            }
        }
    }

    private func historyLabel(_ row: PiShareRevision, _ book: PiShareBook) -> String {
        let prefix = row.id == book.head ? "Current · " : row.id == book.remote ? "Shared · " : ""
        return prefix + (book.authors[row.id] ?? "Saved") + " · " + row.date.formatted() + " · " + String(row.id.uuidString.prefix(5))
    }

    @ViewBuilder private func editActions(_ book: PiShareBook, _ row: PiShareRevision) -> some View {
        HStack {
            if book.conflict != nil && book.role.writes {
                Button("Review Shared") {
                    if let other = book.history.first(where: { $0.id == book.conflict }) { model.select(book, revision: other) }
                }
                Button("Keep Mine") { model.update({ try $0.resolve(useRemote: false) }, status: "Local edit kept as a new revision. Review before sending.") }
                Button("Use Shared") { model.update({ try $0.resolve(useRemote: true) }, status: "Local edit kept in history.") }
            } else if row.id != book.head {
                Button("Current Version") { model.select(book) }
                Button("Restore as New Revision") {
                    model.update({ try $0.record(row.content, label: "Restored") }, status: "Restored. The earlier revisions remain available.")
                }.disabled(!book.canEdit)
            } else if book.pending != nil {
                Button("Cancel Queue") { model.update({ $0.pending = nil }, status: "Saved locally. No upload is scheduled.") }
                Text("Sending always requires another click.").font(.caption)
            } else if book.canEdit {
                Button("Save Revision") { model.save() }.disabled(!model.dirty).buttonStyle(.borderedProminent)
                if model.dirty { Button("Discard") { if model.mayDiscard() { model.select(book) } } }
                if row.content.easel != nil {
                    Button("Replace from Easel…") { model.pick(easel: true, replacing: true) }.disabled(model.dirty)
                }
            }
            Spacer()
            Menu("More") {
                Button("Duplicate Locally") { model.perform { try model.put(PiShareBook(row.content), "Saved an independent local copy.") } }
                Button("Remove Local Copy…") {
                    guard model.confirm("Remove local history?", "This removes the local copy, all local revisions and any queued edits. A shared document stays available to participants.", "Remove Local Copy") else { return }
                    model.perform {
                        guard !model.viewer.status(book.id).blocksRemoval else { throw PiViewer.Issue.changed }
                        try model.library.remove(book.id)
                        model.selected = nil
                        model.reload()
                    }
                }.disabled((book.role == .owner && book.remote != nil) || model.viewerStatus.blocksRemoval)
                    .help("Revoke any viewer link before removing this local copy.")
            }.fixedSize().disabled(model.dirty)
        }
    }

    private func sharing(_ book: PiShareBook) -> some View {
        HStack {
            if book.remote != nil { Button("Refresh Access & Edits") { model.exchange(send: false) } }
            if book.pending != nil { Button("Send Now…") { model.exchange(send: true) } }
            else if book.canEdit && book.head != book.remote {
                Button("Queue Revision…") {
                    let content = book.current.content
                    if model.confirm("Queue “\(content.title)”?", "Review all text, links and \(content.pictures.count) pictures first. This saves one pending revision locally. Sending requires a separate action.", "Queue Locally") {
                        model.update({ try $0.queue() }, status: "Queued on this Mac. Send when connected.")
                    }
                }
            }
            Spacer()
            if book.role == .owner && book.remote != nil {
                Menu("Private Link") {
                    Button("Invite Viewer…") { model.manage(book, role: .viewer) }
                    Button("Invite Editor…") { model.manage(book, role: .editor) }
                    Button("Copy Invite-Only Link") {
                        model.cloud { service in
                            let link = try await service.link(book)
                            guard model.selected == book.id else { return }
                            model.copy(link)
                        }
                    }
                    Button("Remove Participant…") { model.manage(book, role: nil) }
                    Button("Stop Sharing…") {
                        guard model.confirm("Revoke the invitation link?", "Participants will lose live access. Existing copies and exports cannot be recalled.", "Stop Sharing") else { return }
                        model.cloud { service in
                            try await service.stop(book)
                            var stopped = book
                            stopped.role = .revoked
                            stopped.pending = nil
                            try model.put(stopped, "Sharing stopped. Duplicate this copy to edit again.", keepSelection: true)
                        }
                    }
                }.fixedSize()
            }
        }
    }
}
