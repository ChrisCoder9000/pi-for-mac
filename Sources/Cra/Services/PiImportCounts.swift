import AppKit

/// No free-form field can cross this boundary. In particular neither an error
/// description nor a localized menu title can become part of a saved report.
struct PiImportCounts: Equatable {
    enum Tool: String, CaseIterable {
        case browser = "Browser import", sidebar = "Sidebar recovery", documents = "Document recovery"
        case windows = "Window workspace", files = "Local files", shortcuts = "Shortcuts and gestures"
    }
    enum Item: String, CaseIterable {
        case source = "Source files", profiles = "Profile mappings", spaces = "Spaces"
        case links = "Links and archive records", folders = "Folders", preferences = "Preferences"
        case search = "Search engines", rules = "Link routing rules", sites = "Site profiles"
        case picks = "Command Bar choices", typed = "Typed addresses", recent = "Recent pages"
        case timeline = "Individual visits in Pi"
        case scope = "History profile choices", history = "Browser history URL totals"
        case templates = "Custom search templates", packages = "Extension packages", assignments = "Extension profile assignments"
        case access = "Credential profile choices", passwords = "Passwords", cookies = "Sign-in cookies", notes = "Notes", easels = "Easels"
        case boosts = "Boosts", pictures = "Attachment references", objects = "Easel objects"
        case documents = "Other document records", downloads = "Downloads", captures = "Captures"
        case screenshots = "Screenshots", media = "Other media", files = "Other file records"
        case windows = "Window records", shortcuts = "Shortcuts", gestures = "Gestures"
    }
    enum Outcome: String, CaseIterable {
        case add = "Add", replace = "Replace", existing = "Existing", exclude = "Excluded"
        case shared = "Counted elsewhere", unresolved = "Unresolved", unsupported = "Unsupported"
        case overflow = "Over limit", pending = "Pending review", approval = "Needs confirmation"
        case unreadable = "Unreadable", failed = "Read failures (record count unknown)"
    }

    let tool: Tool
    private(set) var rows: [Item: [Outcome: Int]] = [:]
    init(_ tool: Tool) { self.tool = tool }
    mutating func record(_ item: Item, _ outcome: Outcome, _ count: Int = 1) {
        guard count > 0 else { return }
        rows[item, default: [:]][outcome, default: 0] += count
    }
    func count(_ item: Item, _ outcome: Outcome) -> Int { rows[item]?[outcome] ?? 0 }
    func total(_ item: Item) -> Int {
        Outcome.allCases.filter { $0 != .failed }.reduce(0) { $0 + count(item, $1) }
    }
    mutating func selection(_ item: Item, _ selected: Int, of available: Int, action: Outcome = .add) {
        record(item, action, selected)
        record(item, .exclude, available - selected)
    }
    /// Input rows include every occurrence of a shared Favorite. Its first
    /// eligible occurrence is counted as a link and later ones as references.
    mutating func links(available: Int, selected: Int, shared: Int, existing: Int, unsupported: Int, overflow: Int) {
        let over = min(overflow, max(0, selected - shared - existing - unsupported))
        record(.links, .add, selected - shared - existing - unsupported - over)
        record(.links, .exclude, available - selected)
        record(.links, .shared, shared)
        record(.links, .existing, existing)
        record(.links, .unsupported, unsupported)
        record(.links, .overflow, over)
    }
    var text: String {
        var lines = [tool.rawValue]
        if rows.isEmpty { lines.append("No records in this preview.") }
        for item in Item.allCases where rows[item] != nil {
            let fields = Outcome.allCases.compactMap { outcome -> String? in
                let value = count(item, outcome)
                return value > 0 ? "\(outcome.rawValue) \(value)" : nil
            }
            let known = total(item)
            let label = count(item, .failed) > 0 ? (known > 0 ? "\(known) known + unknown" : "unknown") : "\(known)"
            lines.append("\(item.rawValue) · \(label)\n  " + fields.joined(separator: "  ·  "))
        }
        if rows[.packages] != nil { lines.append("Extension activation is unverified until a restart.") }
        if rows[.history] != nil { lines.append("History totals count URLs, not individual visits.") }
        if rows[.access] != nil { lines.append("Unopened profiles have unknown password and cookie counts.") }
        if rows[.pictures] != nil { lines.append("Each attachment is counted within its document.") }
        return lines.joined(separator: "\n")
    }

    /// Keep a frozen summary only at the user's request. A later preview from
    /// the same tool replaces that tool's slot, never silently doubles it.
    struct Session {
        private var previews = [Tool: PiImportCounts]()
        mutating func keep(_ counts: PiImportCounts) { previews[counts.tool] = counts }
        mutating func clear() { previews.removeAll() }
        var isEmpty: Bool { previews.isEmpty }
        func others(than tool: Tool) -> [Tool] {
            Tool.allCases.filter { $0 != tool && previews[$0] != nil }
        }
        func summary(current: PiImportCounts, combined: Bool) -> String {
            var sections = ["Pi import preview · counts only", "Each section describes the choices at review time. Categories use different units. No changes are applied by saving this report."]
            sections.append(current.text)
            if combined {
                for tool in others(than: current.tool) {
                    if let preview = previews[tool] { sections.append("Earlier preview · " + preview.text) }
                }
            }
            return sections.joined(separator: "\n\n") + "\n"
        }
        /// Ask for the destination only after review. Cancelling leaves the
        /// session unchanged and never opens a file.
        func save(current: PiImportCounts, combined: Bool, destination: () -> URL?) throws {
            guard let url = destination() else { return }
            guard url.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
            try summary(current: current, combined: combined).write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

@MainActor
enum PiImportCountReview {
    private static var session = PiImportCounts.Session()

    static func show(_ current: PiImportCounts) {
        var combined = false
        while true {
            let alert = NSAlert()
            alert.messageText = combined ? "Combined preview" : "Review counts"
            let others = session.others(than: current.tool)
            alert.informativeText = "No names, addresses, paths, prompts or file contents. Keep counts in memory until Pi quits to combine previews. Keeping replaces this tool’s earlier counts."
            let scroll = NSTextView.scrollableTextView()
            scroll.frame = NSRect(x: 0, y: 0, width: 440, height: 218)
            if let text = scroll.documentView as? NSTextView {
                text.isEditable = false
                text.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
                text.textContainerInset = NSSize(width: 8, height: 8)
                text.string = session.summary(current: current, combined: combined)
                text.setAccessibilityLabel("Import counts")
            }
            alert.accessoryView = scroll
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Save counts…")
            alert.addButton(withTitle: "Keep this preview")
            if !others.isEmpty {
                let label = others.count == 1 ? "Include earlier preview" : "Include \(others.count) earlier previews"
                alert.addButton(withTitle: combined ? "Current preview only" : label)
            }
            if !session.isEmpty { alert.addButton(withTitle: "Clear kept counts") }
            let action = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            switch action {
            case 1:
                do {
                    try session.save(current: current, combined: combined) {
                        let panel = NSSavePanel()
                        panel.nameFieldStringValue = "Pi Import Preview.txt"
                        panel.message = "Only the reviewed counts will be saved."
                        return panel.runModal() == .OK ? panel.url : nil
                    }
                } catch { NSAlert(error: error).runModal() }
                return
            case 2: session.keep(current); return
            case 3 where !others.isEmpty: combined.toggle()
            case 3, 4: session.clear(); combined = false
            default: return
            }
        }
    }
}
