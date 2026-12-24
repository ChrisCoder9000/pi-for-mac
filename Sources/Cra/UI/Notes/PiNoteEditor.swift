import AppKit
import UniformTypeIdentifiers

@MainActor
enum PiNoteControls {
    static func button(_ title: String, _ symbol: String, _ target: AnyObject, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            button.image = image
            button.imagePosition = .imageOnly
        }
        button.bezelStyle = .accessoryBarAction
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.widthAnchor.constraint(equalToConstant: 23).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return button
    }

    static func place(_ content: NSStackView, in view: NSView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 10
        view.addSubview(content)
        let inset = content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14)
        inset.priority = .defaultHigh
        NSLayoutConstraint.activate([content.topAnchor.constraint(equalTo: view.topAnchor, constant: 18),
                                     content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
                                     content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14), inset])
        for item in content.arrangedSubviews {
            item.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        }
    }

    static func info(_ label: String) -> NSTextField {
        let field = NSTextField(labelWithString: label)
        field.font = .systemFont(ofSize: 11)
        field.textColor = .secondaryLabelColor
        field.lineBreakMode = .byTruncatingTail
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
}

@MainActor
final class PiNoteEditor: NSView, NSTextViewDelegate, NSTextFieldDelegate {
    private let store: PiNoteStore
    private(set) var note: PiNote
    private let title = NSTextField()
    let bodyView = PiNoteTextView()
    private let preview = NSTextView()
    private let sourceScroll = NSScrollView()
    private let previewScroll = NSScrollView()
    private let status = PiNoteControls.info("Saved on this Mac")
    private let edits = UndoManager()
    private var saveTimer: Timer?
    private var failed = false
    private var dirty = false
    private var recovered: Bool
    var reportTitle: ((String) -> Void)?
    var goToLibrary: (() -> Void)?
    var visit: ((String) -> Void)?

    init(store: PiNoteStore, loaded: PiNoteStore.Load) {
        self.store = store
        note = loaded.note
        recovered = loaded.recovered
        super.init(frame: NSRect(x: 0, y: 0, width: 660, height: 480))
        wantsLayer = true
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        title.stringValue = note.title
        title.placeholderString = "Untitled Note"
        title.font = .systemFont(ofSize: 24, weight: .semibold)
        title.isBordered = false
        title.drawsBackground = false
        title.usesSingleLineMode = true
        title.cell?.isScrollable = true
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.setAccessibilityLabel("Note title")
        title.delegate = self
        title.target = self
        title.action = #selector(editBody)

        let top = NSStackView(views: [
            PiNoteControls.button("All Notes", "square.grid.2x2", self, #selector(library)),
            title,
            PiNoteControls.button("Preview Markdown", "eye", self, #selector(togglePreview(_:))),
            PiNoteControls.button("Export Markdown", "square.and.arrow.up", self, #selector(export))
        ])
        top.spacing = 6
        let formats = NSStackView()
        formats.spacing = 3
        for (index, item) in PiNoteMarkdown.Tool.allCases.enumerated() {
            let button = PiNoteControls.button(item.rawValue, item.symbol, self, #selector(format(_:)))
            button.tag = index
            formats.addArrangedSubview(button)
        }
        formats.addArrangedSubview(NSView())
        let divider = NSBox()
        divider.boxType = .separator
        for (scroll, text) in [(sourceScroll, bodyView as NSTextView), (previewScroll, preview)] {
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.drawsBackground = false
            scroll.borderType = .noBorder
            text.frame = CGRect(x: 0, y: 0, width: 628, height: 240)
            text.isVerticallyResizable = true
            text.isHorizontallyResizable = false
            text.autoresizingMask = [.width]
            text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            text.textContainer?.containerSize = NSSize(width: 628, height: CGFloat.greatestFiniteMagnitude)
            text.textContainer?.widthTracksTextView = true
            text.textContainerInset = NSSize(width: 2, height: 6)
            text.drawsBackground = false
            text.isEditable = text === bodyView
            text.isRichText = text === preview
            text.importsGraphics = false
            text.allowsUndo = text === bodyView
            text.isAutomaticQuoteSubstitutionEnabled = false
            text.isAutomaticDashSubstitutionEnabled = false
            text.isAutomaticTextReplacementEnabled = false
            text.isAutomaticLinkDetectionEnabled = false
            text.isAutomaticDataDetectionEnabled = false
            text.usesFindBar = true
            text.delegate = self
            text.setAccessibilityLabel(text === bodyView ? "Markdown note" : "Note preview")
            scroll.documentView = text
        }
        bodyView.font = .systemFont(ofSize: 15)
        bodyView.textColor = .labelColor
        bodyView.string = note.body
        bodyView.pasteNotice = { [weak self] in self?.message($0) }
        let pages = NSView()
        pages.addSubview(sourceScroll)
        pages.addSubview(previewScroll)
        for scroll in [sourceScroll, previewScroll] {
            scroll.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([scroll.topAnchor.constraint(equalTo: pages.topAnchor),
                                         scroll.bottomAnchor.constraint(equalTo: pages.bottomAnchor),
                                         scroll.leadingAnchor.constraint(equalTo: pages.leadingAnchor),
                                         scroll.trailingAnchor.constraint(equalTo: pages.trailingAnchor)])
        }
        previewScroll.isHidden = true
        let bottom = NSStackView(views: [
            status,
            PiNoteControls.button("Undo", "arrow.uturn.backward", self, #selector(undoEdit)),
            PiNoteControls.button("Redo", "arrow.uturn.forward", self, #selector(redoEdit)),
            PiNoteControls.button("Save now", "checkmark.circle", self, #selector(flush))
        ])
        bottom.spacing = 3
        let stack = NSStackView(views: [top, formats, divider, pages, bottom])
        PiNoteControls.place(stack, in: self)
        if recovered { message("Recovered a local backup. Save to restore it.", warning: true) }
        NotificationCenter.default.addObserver(self, selector: #selector(willTerminate(_:)),
                                               name: NSApplication.willTerminateNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }
    }

    private func message(_ text: String, warning: Bool = false) {
        status.stringValue = text
        status.toolTip = text
        status.textColor = warning ? .systemOrange : .secondaryLabelColor
    }

    func undoManager(for view: NSTextView) -> UndoManager? { edits }

    private func reloadIfChanged() {
        guard !dirty, let current = try? store.load(note.id), current.note != note else { return }
        note = current.note
        title.stringValue = note.title
        bodyView.string = note.body
        edits.removeAllActions()
        if !previewScroll.isHidden { render() }
        reportTitle?(note.displayTitle)
        recovered = current.recovered
    }

    func focus() {
        guard let window else { return }
        if window.firstResponder === title.currentEditor(), title.currentEditor() != nil { return }
        reloadIfChanged()
        window.makeFirstResponder(previewScroll.isHidden ? bodyView : preview)
    }

    @objc private func editBody() { showSource() }
    @objc private func library() { flush(); goToLibrary?() }

    private func showSource() {
        previewScroll.isHidden = true
        sourceScroll.isHidden = false
        window?.makeFirstResponder(bodyView)
    }

    private func render() { preview.textStorage?.setAttributedString(PiNoteMarkdown.preview(bodyView.string)) }

    @objc private func togglePreview(_ button: NSButton) {
        if previewScroll.isHidden {
            flush()
            render()
            sourceScroll.isHidden = true
            previewScroll.isHidden = false
            window?.makeFirstResponder(preview)
        } else { showSource() }
        button.toolTip = previewScroll.isHidden ? "Preview Markdown" : "Edit Markdown"
        button.setAccessibilityLabel(button.toolTip)
    }

    @objc private func undoEdit() { showSource(); bodyView.undoManager?.undo() }
    @objc private func redoEdit() { showSource(); bodyView.undoManager?.redo() }

    @objc private func format(_ sender: NSButton) {
        showSource()
        let range = bodyView.selectedRange()
        let selected = (bodyView.string as NSString).substring(with: range)
        let (replacement, next) = PiNoteMarkdown.Tool.allCases[sender.tag].replacement(for: selected)
        bodyView.breakUndoCoalescing()
        bodyView.insertText(replacement, replacementRange: range)
        bodyView.setSelectedRange(NSRange(location: range.location + next.location, length: next.length))
        bodyView.breakUndoCoalescing()
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        if let url = PiNoteMarkdown.webLink(link) { visit?(url.absoluteString) }
        return true
    }

    func controlTextDidChange(_ obj: Notification) { changed() }
    func controlTextDidEndEditing(_ obj: Notification) { flush() }
    func textDidChange(_ notification: Notification) {
        if (notification.object as? NSTextView) === bodyView { changed() }
    }
    func textDidEndEditing(_ notification: Notification) { flush() }

    private func changed() {
        dirty = true
        if !failed { message("Saving…") }
        guard saveTimer == nil else { return }
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    @objc private func willTerminate(_ notification: Notification) { flush() }

    @objc func flush() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard dirty || recovered else { return }
        do {
            note = try store.save(note, title: title.stringValue, body: bodyView.string)
            dirty = false
            failed = false
            recovered = false
            reportTitle?(note.displayTitle)
            message("Saved on this Mac")
        } catch PiNoteStore.Failure.conflict {
            do {
                _ = try store.create(title: title.stringValue + " (recovered)", body: bodyView.string, originFolder: note.originFolder, pictures: note.pictures)
                dirty = false
                failed = false
                recovered = false
                reloadIfChanged()
                message("Reloaded the newer edit. Your copy is in All Notes.", warning: true)
            } catch { saveFailed(error) }
        } catch { saveFailed(error) }
    }

    private func saveFailed(_ error: Error) {
        failed = true
        message("Save failed. Export before closing. " + error.localizedDescription, warning: true)
    }

    @objc private func export() {
        guard let window else { return }
        flush()
        var draft = note
        draft.title = title.stringValue
        draft.body = bodyView.string
        if let assets = draft.pictures, !assets.isEmpty {
            let folder = NSOpenPanel()
            folder.canChooseDirectories = true
            folder.canChooseFiles = false
            folder.canCreateDirectories = true
            folder.prompt = "Export"
            folder.message = "Save this Markdown note and its \(assets.count) attached pictures together in a new folder."
            folder.beginSheetModal(for: window) { [weak self] response in
                guard let self, response == .OK, let url = folder.url else { return }
                do {
                    let result = try self.store.exportAll([draft], into: url)
                    self.message("Saved note and pictures in " + result.lastPathComponent)
                } catch { self.message(error.localizedDescription, warning: true) }
            }
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = draft.suggestedName
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try draft.markdown.write(to: url, options: .atomic)
                self?.message("Exported Markdown. Links are preserved, linked files stay in place.")
            } catch { self?.message(error.localizedDescription, warning: true) }
        }
    }
}
