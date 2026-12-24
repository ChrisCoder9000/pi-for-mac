import AppKit

@main
struct PiNotesTests {
    struct TestFailure: Error, CustomStringConvertible {
        let description: String
        init(_ text: String) { description = text }
    }

    static func check(_ actual: Bool, _ why: String) throws {
        if !actual { throw TestFailure(why) }
    }
    static func reject<T>(_ reason: String, _ operation: () throws -> T) throws {
        do { _ = try operation() } catch { return }
        throw TestFailure("Should reject " + reason)
    }

    @MainActor static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let store = PiNoteStore(root: root, profile: nil)
        let second = PiNoteStore(root: root, profile: UUID())
        let title = "π / Café, 資料"
        let text = "**Hello** [docs](https://sample.invalid/a?q=1)\n\n- 🌱\n- مرحبًا\n"
        let primary = try store.create(title: title, body: text)
        let duplicate = try store.create(title: title, body: "Same title, separate note")
        let privateSample = try second.create(title: title, body: "Second profile")
        try check(primary.id != duplicate.id, "stable distinct IDs")
        try check(try store.index().entries.count == 2, "duplicate titles")
        try check(try second.index().entries == [privateSample], "second profile isolation")
        try reject("other profile") { try store.load(privateSample.id) }
        try check(PiNote.id(at: primary.url) == primary.id, "local address")
        try check(PiNote.id(at: "pinote://../private") == nil, "invalid identifier")
        try check(PiNote.id(at: "https://sample.invalid/\(primary.id)") == nil, "web URL rejected")
        let edited = try store.save(primary, title: title, body: text + "\nFinal")
        try check(try PiNoteStore(root: root, profile: nil).load(primary.id).note == edited, "relaunch")
        try reject("concurrent stale save") { try store.save(primary, title: title, body: "overwrite") }
        let permissions = try FileManager.default.attributesOfItem(atPath: store.folder.path)
        try check((permissions[.posixPermissions] as? NSNumber)?.intValue == 0o700, "private directory")
        print("PASS  IDs, profile separation, local address parsing, relaunch, concurrent saves and permissions")

        let exports = try store.exportAll(store.index().entries, into: root)
        let copies = try FileManager.default.contentsOfDirectory(at: exports, includingPropertiesForKeys: nil)
        try check(copies.count == 2, "two distinct filenames")
        let reimported = try copies.map { try second.importText(from: $0) }
        try check(reimported.map(\.title) == [title, title], "titles survive Markdown export")
        try check(Set(reimported.map(\.body)) == [edited.body, duplicate.body], "Markdown bytes")
        let single = root.appendingPathComponent("single.md")
        try edited.markdown.write(to: single)
        let before = try second.index().entries
        let draft = try second.previewImport(from: single)
        try check(try second.index().entries == before, "preview made no changes")
        try check(draft.title == title && draft.body == edited.body, "preview text")
        try check(URL(string: edited.url)?.host?.isEmpty != false, "local note URL has no external host")
        let imported = try second.importText(from: single)
        try check(imported.title == edited.title && imported.body == edited.body, "single export round trip")
        let plain = root.appendingPathComponent("plain.txt")
        try Data("# heading\n\nText".utf8).write(to: plain)
        try check(try second.importText(from: plain).body == "# heading\n\nText", "plain text import")
        let invalid = root.appendingPathComponent("invalid.md")
        try Data([0xff, 0x80]).write(to: invalid)
        try reject("malformed text") { try second.importText(from: invalid) }
        let link = root.appendingPathComponent("alias.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: plain)
        try reject("linked import") { try second.importText(from: link) }
        try check(try store.load(primary.id).note == edited, "invalid input left original intact")
        let damaged = store.folder.appendingPathComponent(primary.id.uuidString + ".json")
        try Data("damaged".utf8).write(to: damaged)
        let restored = try store.load(primary.id)
        try check(restored.recovered && restored.note == primary, "previous revision")
        let repaired = try store.save(restored.note, title: title, body: text)
        try check(try store.load(repaired.id).note.body == text, "save recovered revision")
        print("PASS  Single and batch Markdown, side-effect-free preview, host privacy, Unicode/RTL, links, plain text, malformed input, recovery")

        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let markdown = PiNoteMarkdown.preview(text)
        try check(markdown.string.contains("Hello docs") && markdown.string.contains("•  🌱"), "inline preview")
        let range = (markdown.string as NSString).range(of: "docs")
        try check(markdown.attribute(.link, at: range.location, effectiveRange: nil) != nil, "link attribute")
        try check(PiNoteMarkdown.webLink("file:///private") == nil, "local URL not visitable from preview")
        try check(PiNoteMarkdown.webLink("javascript:alert(1)") == nil, "active URL rejected")
        let rich = NSAttributedString(string: "Link", attributes: [.font: NSFont.boldSystemFont(ofSize: 13),
                                                                   .link: URL(string: "https://sample.invalid")!])
        try check(PiNoteMarkdown.convertedPaste(rich) == "[**Link**](https://sample.invalid)", "rich paste")
        try check(PiNoteMarkdown.Tool.numbers.replacement(for: "a\nb").0 == "1. a\n2. b", "list formatting")
        print("PASS  Markdown preview, link policy, rich paste conversion and formatting")

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 650, height: 480),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let editor = PiNoteEditor(store: store, loaded: try store.load(duplicate.id))
        window.contentView = editor
        editor.layoutSubtreeIfNeeded()
        editor.focus()
        let body = editor.bodyView
        try check(body.frame.width > 100 && body.frame.height > 100, "editor geometry")
        try check(body.isEditable && body.allowsUndo && body.accessibilityLabel() == "Markdown note", "accessible editor")
        body.insertText("New text", replacementRange: NSRange(location: 0, length: body.string.utf16.count))
        body.breakUndoCoalescing()
        try check(body.string == "New text", "editing")
        body.undoManager?.undo()
        try check(body.string == duplicate.body, "native undo")
        body.undoManager?.redo()
        try check(body.string == "New text", "native redo")
        editor.flush()
        try check(try store.load(duplicate.id).note.body == "New text", "saved editor body")
        let saved = try store.load(duplicate.id).note
        _ = try store.save(saved, title: saved.title, body: "Newer window edit")
        body.insertText("Older window edit", replacementRange: NSRange(location: 0, length: body.string.utf16.count))
        editor.flush()
        try check(body.string == "Newer window edit", "concurrent change loaded")
        let copiesOfEdit = try store.index().entries.filter { $0.body == "Older window edit" }
        try check(copiesOfEdit.count == 1 && copiesOfEdit[0].id != saved.id, "concurrent edit recovered separately")
        window.setContentSize(NSSize(width: 280, height: 400))
        editor.layoutSubtreeIfNeeded()
        try check(body.frame.width > 100 && body.frame.width < 280, "narrow split geometry")
        let shelf = PiNoteLibrary(store: store, profile: "Fixture")
        window.contentView = shelf
        shelf.layoutSubtreeIfNeeded()
        shelf.focus()
        func descendants(_ view: NSView) -> [NSView] {
            [view] + view.subviews.flatMap(descendants)
        }
        let buttons = descendants(shelf).compactMap { $0 as? NSButton }
        for (scheme, dark) in [(NSAppearance.Name.darkAqua, true), (.aqua, false)] {
            shelf.appearance = NSAppearance(named: scheme)
            shelf.layoutSubtreeIfNeeded()
            guard let cg = shelf.layer?.backgroundColor, let color = NSColor(cgColor: cg)?.usingColorSpace(.sRGB) else {
                throw NSError(domain: "PiTests", code: 404)
            }
            try check(dark ? color.redComponent < 0.4 : color.redComponent > 0.8, "visible background tracks appearance")
            try check(buttons.filter { $0.toolTip != nil && !$0.isHiddenOrHasHiddenAncestor && $0.bounds.width > 0 }.count >= 3, "note actions remain visible")
        }
        window.close()
        print("PASS  Native editor, accessibility, undo, redo, split width, concurrent edits and Library initialization")
    }
}
