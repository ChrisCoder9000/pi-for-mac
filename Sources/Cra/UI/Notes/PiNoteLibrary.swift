import AppKit
import UniformTypeIdentifiers

@MainActor
final class PiNoteLibrary: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let store: PiNoteStore
    private let profile: String
    private let list = NSTableView()
    private let field = NSSearchField()
    private let status = PiNoteControls.info("")
    private var entries = PiNoteStore.Index()
    private var filtered: [PiNote] = []
    var open: ((PiNote) -> Void)?
    var makeNote: (() -> Void)?

    init(store: PiNoteStore, profile: String) {
        self.store = store
        self.profile = profile
        super.init(frame: NSRect(x: 0, y: 0, width: 660, height: 480))
        wantsLayer = true
        updateSurface()
        let title = NSTextField(labelWithString: "Notes")
        title.font = .systemFont(ofSize: 24, weight: .semibold)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let top = NSStackView(views: [
            title, NSView(),
            PiNoteControls.button("New Note", "square.and.pencil", self, #selector(createNote)),
            PiNoteControls.button("Import Markdown or text", "square.and.arrow.down", self, #selector(importNotes)),
            PiNoteControls.button("Export all Notes as Markdown", "square.and.arrow.up", self, #selector(exportNotes))
        ])
        top.spacing = 4
        field.placeholderString = "Search Notes"
        field.delegate = self
        field.setAccessibilityLabel("Search Notes in " + profile)
        field.target = self
        field.action = #selector(openFirst)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Notes"))
        column.resizingMask = .autoresizingMask
        list.addTableColumn(column)
        list.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        list.headerView = nil
        list.rowHeight = 58
        list.style = .inset
        list.delegate = self
        list.dataSource = self
        list.target = self
        list.doubleAction = #selector(openSelected)
        list.setAccessibilityLabel("Local Notes")
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = list
        let button = NSButton(title: "Open", target: self, action: #selector(openSelected))
        button.bezelStyle = .rounded
        let bottom = NSStackView(views: [status, button])
        let description = PiNoteControls.info(profile + "  ·  On this Mac")
        PiNoteControls.place(NSStackView(views: [top, description, field, scroll, bottom]), in: self)
        refresh()
    }

    required init?(coder: NSCoder) { nil }

    // A native page sits above the browser's opaque white backing surface.
    // Resolve the dynamic color in this view's own appearance on every change.
    private func updateSurface() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateSurface()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSurface()
    }

    func focus() {
        refresh()
        if window?.firstResponder !== list { window?.makeFirstResponder(field) }
    }

    func refresh() {
        do {
            entries = try store.index()
            filter()
        } catch { message("Cannot read Notes. " + error.localizedDescription) }
    }

    private func message(_ text: String) {
        status.stringValue = text
        status.toolTip = text
    }

    private func filter() {
        let term = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = filtered.indices.contains(list.selectedRow) ? filtered[list.selectedRow].id : nil
        filtered = entries.entries.filter {
            term.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(term) || $0.body.localizedCaseInsensitiveContains(term)
                || $0.originFolder?.localizedStandardContains(term) == true
        }
        list.reloadData()
        if let selected, let row = filtered.firstIndex(where: { $0.id == selected }) {
            list.selectRowIndexes([row], byExtendingSelection: false)
        } else if !filtered.isEmpty { list.selectRowIndexes([0], byExtendingSelection: false) }
        var summary = filtered.isEmpty ? (term.isEmpty ? "Create or import a note." : "No results") : (filtered.count == 1 ? "1 note" : "\(filtered.count) notes")
        if entries.damaged > 0 { summary += " · \(entries.damaged) unreadable" }
        if entries.recovered > 0 { summary += " · \(entries.recovered) recovered from backup" }
        message(summary)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { filtered.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filtered.indices.contains(row) else { return nil }
        let item = filtered[row]
        let label = NSTextField(labelWithString: item.displayTitle)
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.lineBreakMode = .byTruncatingTail
        let date = item.changed.formatted(date: .abbreviated, time: .shortened)
        let snippet = item.body.prefix(160).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let description = [item.originFolder, date, snippet.isEmpty ? nil : snippet].compactMap { $0 }.joined(separator: "  ·  ")
        let summary = PiNoteControls.info(description)
        summary.toolTip = description
        let cell = NSTableCellView()
        cell.textField = label
        for line in [label, summary] {
            line.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(line)
            line.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6).isActive = true
            line.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6).isActive = true
        }
        label.topAnchor.constraint(equalTo: cell.topAnchor, constant: 7).isActive = true
        summary.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 4).isActive = true
        cell.setAccessibilityLabel(item.displayTitle + ", " + date)
        return cell
    }

    func controlTextDidChange(_ obj: Notification) { filter() }
    @objc private func createNote() { makeNote?() }
    @objc private func openFirst() { if let item = filtered.first { open?(item) } }
    @objc private func openSelected() {
        if filtered.indices.contains(list.selectedRow) { open?(filtered[list.selectedRow]) }
        else { openFirst() }
    }

    @objc private func importNotes() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md") ?? .plainText]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.resolvesAliases = false
        panel.prompt = "Import"
        panel.message = "Copy Markdown or UTF-8 text into this profile. Links stay as text. Linked files are not copied."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK else { return }
            var drafts = [PiNoteStore.Draft](), failures = [String]()
            for file in panel.urls {
                do { drafts.append(try self.store.previewImport(from: file)) }
                catch { failures.append(file.lastPathComponent + " — " + error.localizedDescription) }
            }
            self.previewImport(drafts, skipped: failures, window: window)
        }
    }

    private func previewImport(_ drafts: [PiNoteStore.Draft], skipped: [String], window: NSWindow) {
        let alert = NSAlert()
        let countText = drafts.count == 1 ? "1 note" : "\(drafts.count) notes"
        alert.messageText = drafts.isEmpty ? "No readable notes" : "Import \(countText) into \(profile)?"
        alert.informativeText = "Existing notes are preserved. Each file becomes a new note. Linked files stay in place."
        let samples = drafts.prefix(10).map { String($0.title.prefix(160)) + "\n" + $0.body.prefix(400) }
        let warnings = skipped.prefix(12).map { "Skipped " + $0 }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 190))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let text = NSTextView(frame: scroll.contentView.bounds)
        text.isEditable = false
        text.isRichText = false
        text.font = .systemFont(ofSize: 13)
        text.isVerticallyResizable = true
        text.autoresizingMask = .width
        text.textContainerInset = NSSize(width: 8, height: 8)
        text.string = (warnings + samples).joined(separator: "\n\n")
        text.setAccessibilityLabel("Import preview")
        scroll.documentView = text
        alert.accessoryView = scroll
        if !drafts.isEmpty { alert.addButton(withTitle: "Import") }
        alert.addButton(withTitle: drafts.isEmpty ? "Close" : "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn, !drafts.isEmpty else { return }
            var count = 0, failed = 0
            for draft in drafts {
                do { _ = try self.store.create(title: draft.title, body: draft.body); count += 1 }
                catch { failed += 1 }
            }
            self.field.stringValue = ""
            self.refresh()
            self.message("Imported \(count). Skipped \(skipped.count). Save failures \(failed).")
        }
    }

    @objc private func exportNotes() {
        guard let window else { return }
        refresh()
        guard !entries.entries.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Export"
        panel.message = "Export all readable Notes in this profile to a new folder. Linked files stay in place."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                let snapshot = try self.store.index()
                let result = try self.store.exportAll(snapshot.entries, into: url)
                self.message("Exported \(snapshot.entries.count) · \(snapshot.damaged) skipped · \(result.lastPathComponent)")
            } catch { self.message("Export failed. " + error.localizedDescription) }
        }
    }
}
