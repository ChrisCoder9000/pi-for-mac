import AppKit
import CraCore

/// A local gallery made entirely from the chosen Easels. External pages are never loaded.
@MainActor
enum EaselArchive {
    typealias Archive = PiDocumentArchive
    typealias Board = Archive.Board

    /// One local undo slot. Never put this in the sync folder or export it.
    private static var lastDeletion: Board?
    private static var deletedSources: [UUID: EaselCardSource] = [:]

    static var deletedTitle: String? {
        guard let lastDeletion, EaselFiles.deleted.contains(lastDeletion.easel.id) else { return nil }
        return lastDeletion.easel.title
    }

    static func rememberDeletion(_ id: UUID) throws {
        let snapshot = try Board.read(EaselFiles.current(id), folder: EaselFiles.folder)
        _ = try snapshot.prepared()
        deletedSources = EaselCardSource.read(id)
        lastDeletion = snapshot
    }

    static func undoDeletion() throws {
        guard let snapshot = lastDeletion, deletedTitle != nil else { throw Archive.Failure.missing }
        try PiDocumentRecovery.saveBoard(snapshot, keepingIdentity: true)
        if !deletedSources.isEmpty { EaselCardSource.save(deletedSources, board: snapshot.easel.id) }
        deletedSources = [:]
        EaselFiles.synced()
        lastDeletion = nil
    }

    static func rename(_ id: UUID, to value: String) throws {
        guard !EaselFiles.deleted.contains(id) else { throw Archive.Failure.missing }
        let title = value.trimmingCharacters(in: .whitespacesAndNewlines)
        var board = EaselFiles.current(id)
        board.title = title.isEmpty ? L10n.tr("Untitled Easel") : title
        guard EaselFiles.store(id).saveNow(board) else { throw Archive.Failure.save }
        for canvas in EaselFiles.canvases(for: id) { canvas.sheetView.renameFromLibrary(board.title) }
        EaselFiles.listChanged()
    }

    static func chooseName(_ id: UUID, in window: NSWindow?) {
        guard let window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = L10n.tr("Rename Easel")
        let name = NSTextField(string: EaselFiles.current(id).title)
        name.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        alert.accessoryView = name
        alert.addButton(withTitle: L10n.tr("Rename"))
        alert.addButton(withTitle: L10n.tr("Cancel"))
        alert.window.initialFirstResponder = name
        alert.beginSheetModal(for: window) { answer in
            guard answer == .alertFirstButtonReturn else { return }
            do { try rename(id, to: name.stringValue) }
            catch { NSAlert(error: error).beginSheetModal(for: window, completionHandler: nil) }
        }
    }

    static func matches(_ title: String, query: String) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = title.isEmpty ? L10n.tr("Untitled Easel") : title
        return text.isEmpty || shown.localizedStandardContains(text)
    }

    static func duplicate(_ id: UUID, in window: NSWindow?) {
        guard let window else { return }
        do {
            var copy = try Board.read(EaselFiles.current(id), folder: EaselFiles.folder)
            copy.easel.title += " Copy"
            try PiDocumentRecovery.saveBoard(copy)
        } catch { NSAlert(error: error).beginSheetModal(for: window, completionHandler: nil) }
    }

    static func choose(_ id: UUID?, in window: NSWindow?) {
        guard let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Export"
        panel.title = id == nil ? "Export All Easels" : "Export Easel"
        panel.message = "Choose a destination for a new folder with offline pages and PNG images. Pages may contain private text and images. Live cards use their saved screenshots."
        let edit = NSButton(checkboxWithTitle: "Include editable backups with original URLs and image metadata", target: nil, action: nil)
        edit.state = .off
        edit.sizeToFit()
        panel.accessoryView = edit
        panel.isAccessoryViewDisclosed = true
        panel.beginSheetModal(for: window) { answer in
            guard answer == .OK, let folder = panel.url else { return }
            let ids = id.map { [$0] } ?? EaselFiles.all().map(\.id)
            let editable = edit.state == .on
            Task { @MainActor in
                do {
                    let result = try await export(ids: ids, folder: folder, source: EaselFiles.folder, editable: editable) { key in
                        guard !EaselFiles.deleted.contains(key) else { throw Archive.Failure.unreadable }
                        if let canvas = EaselFiles.canvas(for: key) { return canvas.document }
                        return try JSONDecoder().decode(Easel.self, from: Archive.bytes(EaselFiles.store(key).url))
                    }
                    NSWorkspace.shared.activateFileViewerSelecting([result.url.appendingPathComponent("index.html")])
                    if result.warnings > 0 {
                        let alert = NSAlert()
                        alert.messageText = "Some Easels need attention"
                        alert.informativeText = "See index.html for \(result.warnings) warnings about unavailable pictures, documents or editable copies."
                        alert.beginSheetModal(for: window, completionHandler: nil)
                    }
                } catch { NSAlert(error: error).beginSheetModal(for: window, completionHandler: nil) }
            }
        }
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func page(_ title: String, _ body: String) -> Data {
        Data("""
        <!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self' file:; style-src 'unsafe-inline'; base-uri 'none'">
        <title>\(escape(title)) · Pi</title>
        <style>
        body{max-width:1024px;margin:auto;padding:5vw;background:#f4f4f8;color:#232638;font:17px/1.5 system-ui}
        a{color:#384caa}h1{line-height:1.15}h1,h2,li{overflow-wrap:anywhere}section{margin:18px 0;padding:16px 24px;border-radius:16px;background:white}
        section img{max-height:300px;object-fit:contain;object-position:left}img{display:block;width:100%;margin:16px 0;border-radius:8px}
        strong{color:#943609}li{white-space:pre-wrap}summary{cursor:pointer}
        </style><main><p>π &nbsp; Pi &nbsp; / &nbsp; Offline copy</p><h1 dir="auto">\(escape(title))</h1>\(body)</main></html>
        """.utf8)
    }

    /// Assemble in a private staging directory. A failed write cannot leave a half-finished gallery.
    static func export(ids: [UUID], folder: URL, source: URL, editable: Bool,
                       load: (UUID) throws -> Easel) async throws -> (url: URL, warnings: Int) {
        guard !ids.isEmpty else { throw Archive.Failure.unreadable }
        let fm = FileManager.default
        let stamp = UUID().uuidString
        let stage = folder.appendingPathComponent(".pi-export-\(stamp)", isDirectory: true)
        let final = folder.appendingPathComponent("Pi Easels \(stamp.prefix(8))", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var published = false
        defer { if !published { try? fm.removeItem(at: stage) } }
        var index = "", warnings = 0
        for (i, id) in ids.enumerated() {
            try Task.checkCancellation()
            await Task.yield()
            guard let easel = try? load(id), easel.id == id else {
                warnings += 1
                index += "<section><strong>Easel \(i + 1) is unavailable.</strong></section>"
                continue
            }
            let entry = try autoreleasepool {
                try write(easel, number: i + 1, source: source, folder: stage, editable: editable)
            }
            warnings += entry.warnings
            index += entry.html
        }
        try page("Easels", index).write(to: stage.appendingPathComponent("index.html"), options: .withoutOverwriting)
        try fm.moveItem(at: stage, to: final)
        published = true
        return (final, warnings)
    }

    private static func write(_ easel: Easel, number: Int, source: URL, folder: URL, editable: Bool) throws -> (html: String, warnings: Int) {
        let slug = "easel-\(number)"
        var warnings = [String]()
        let assets = source.appendingPathComponent(easel.id.uuidString, isDirectory: true)
        let trusted = [source, assets].allSatisfy { url in
            guard let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
            return info.isDirectory == true && info.isSymbolicLink != true
        }
        var pictures: [String: Data] = [:]
        var left = Archive.maxBytes, unavailable = 0
        for name in Set(easel.items.flatMap(Easel.files)).sorted() {
            guard trusted, Easel.isPlainFileName(name),
                  let data = try? Archive.bytes(assets.appendingPathComponent(name), limit: left),
                  (try? Board.image(data)) != nil else { unavailable += 1; continue }
            pictures[name] = data
            left -= data.count
        }
        if unavailable > 0 { warnings.append("Unavailable or oversized pictures: \(unavailable).") }
        let board = Board(easel: easel, pictures: pictures)
        if editable {
            if unavailable == 0, (try? board.prepared()) != nil,
               let json = try? Archive(easels: [board]).encoded() {
                try json.write(to: folder.appendingPathComponent(slug + ".json"), options: .withoutOverwriting)
            } else { warnings.append("Editable backup omitted because this board could not be restored in full.") }
        }
        let image = try png(board)
        try image.write(to: folder.appendingPathComponent(slug + ".png"), options: .withoutOverwriting)
        let warning = warnings.map { "<p><strong>\(escape($0))</strong></p>" }.joined()
        let descriptions = easel.items.map { item -> String in
            switch item.kind {
            case .text(let text, _): return text
            case .image: return item.altText ?? "Picture"
            case .capture(let card): return card.title ?? "Saved screenshot"
            case .link(let link): return link.title ?? "Link card"
            case .rectangle: return "Rectangle"
            case .ellipse: return "Ellipse"
            case .arrow: return "Arrow"
            case .freehand: return "Freehand drawing"
            }
        }.map { "<li dir=\"auto\">\(escape($0))</li>" }.joined()
        let title = escape(easel.title)
        let img = "<img loading=\"lazy\" src=\"\(slug).png\" alt=\"\(title)\">"
        let content = "<a href=\"index.html\">All Easels</a> · <a href=\"\(slug).png\" download>Save PNG</a>\(warning)\(img)<details><summary>Board contents</summary><ol>\(descriptions)</ol></details>"
        try page(easel.title, content).write(to: folder.appendingPathComponent(slug + ".html"), options: .withoutOverwriting)
        return ("<section><a href=\"\(slug).html\"><h2 dir=\"auto\">\(number). \(title)</h2>\(img)</a>\(warning)</section>", warnings.count)
    }

    /// Use the canvas paths and card painters, including arrows and rich text faces. No views, scripts or web content.
    static func png(_ board: Board) throws -> Data {
        let easel = board.easel
        guard easel.items.count <= 20_000, easel.items.allSatisfy({
            abs($0.frame.x) < 1_000_000 && abs($0.frame.y) < 1_000_000 &&
                (0...100_000).contains($0.frame.width) && (0...100_000).contains($0.frame.height)
        }) else { throw Archive.Failure.geometry }
        let box = Easel.bounds(of: easel.items.map(\.frame)) ?? .init(x: 0, y: 0, width: 640, height: 320)
        let w = max(320, box.width + 80), h = max(150, box.height + 144)
        let scale = min(2, 4096 / max(w, h))
        let px = Int(ceil(w * scale)), py = Int(ceil(h * scale))
        guard let context = CGContext(data: nil, width: px, height: py, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Archive.Failure.image }
        context.translateBy(x: 0, y: CGFloat(py))
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        let title = NSMutableParagraphStyle()
        title.lineBreakMode = .byTruncatingTail
        (easel.title as NSString).draw(in: NSRect(x: 40, y: 24, width: w - 80, height: 60),
            withAttributes: [.font: EaselSheetView.font(easel.titleStyle, size: min(42, max(8, easel.titleSize ?? 34)), title: true),
                             .foregroundColor: NSColor.black, .paragraphStyle: title])
        context.translateBy(x: 40 - box.x, y: 104 - box.y)
        func image(_ name: String) -> NSImage? { board.pictures[name].flatMap { NSImage(data: $0) } }
        for item in easel.items {
            autoreleasepool {
                let r = NSRect(x: item.frame.x, y: item.frame.y, width: item.frame.width, height: item.frame.height)
                let shade = item.shade ?? (item.color == nil ? Easel.defaultShade(item.kind) : nil)
                let color = shade.map { EaselSheetView.color($0, palette: easel.palette, dark: false) }
                    ?? item.color.flatMap { NSColor(hexString: $0) } ?? .black
                switch item.kind {
                case .text(let text, let size):
                    (text as NSString).draw(in: r, withAttributes: [.font: EaselSheetView.font(item.style, size: min(400, max(4, size)), title: false), .foregroundColor: color])
                case .link(let link):
                    EaselCards.drawLink(link, in: r, picture: link.image.flatMap(image), favicon: link.icon.flatMap(image))
                case .capture(let capture):
                    EaselCards.drawCapture(capture, in: r, picture: image(capture.image), live: false, hovered: false, favicon: nil)
                case .image(let name):
                    if let picture = image(name) {
                        picture.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                    } else {
                        NSColor(white: 0.94, alpha: 1).setFill()
                        r.fill()
                        ("Missing picture" as NSString).draw(in: r, withAttributes: [.foregroundColor: NSColor.darkGray])
                    }
                default:
                    guard let path = EaselSheetView.shapePath(item) else { return }
                    if (item.kind == .rectangle || item.kind == .ellipse) && item.outlined != true {
                        color.withAlphaComponent(Easel.shapeFillOpacity).setFill()
                        path.fill()
                    }
                    path.lineWidth = Easel.shapeStroke
                    color.setStroke()
                    path.stroke()
                }
            }
        }
        guard let cg = context.makeImage(), let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { throw Archive.Failure.image }
        return data
    }
}
