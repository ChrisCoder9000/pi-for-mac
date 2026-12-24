import AppKit
import CraEngine
import CraCore

@main @MainActor enum Check {
    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        if CommandLine.arguments.last == "reopen" {
            for palette in [Easel.Palette.vibrant, .chill] {
                let restored = try JSONDecoder().decode(Easel.self, from: Data(contentsOf: root.appendingPathComponent(palette.rawValue + ".json")))
                precondition(restored.palette == palette && restored.items.count == 2)
                let again = EaselSheetView(document: restored)
                again.selectAll(nil)
                precondition(again.objectMenu(for: restored.items[0]).item(withTitle: "Outline")?.state == .on)
                for (i,item) in restored.items.enumerated() {
                    precondition(item.outlined == true && item.shade == .pink)
                    precondition(item.frame == (i == 0 ? Easel.Rect(x: 120,y: 150,width: 46,height: 60) : Easel.Rect(x: 230,y: 245,width: 30,height: 40)))
                    precondition(Easel.handles(for: item.kind).count == 4)
                    precondition(Easel.hex(.pink, palette: restored.palette, dark: false) == (palette == .chill ? "#F2C2AC" : "#FF994E"))
                }
            }
            print("PASS C13 • Second process retained actual shape frames, handles, outlines, palette and swatch colors.")
            return
        }
        try spacing()
        try shapeStyle()
        navigation()
        try await export(root)
    }

    static func press(_ menu: NSMenu, _ title: String) {
        guard let row = menu.items.first(where: { $0.title == title }), row.isEnabled,
              let action = row.action, let target = row.target else { fatalError("Missing action \(title)") }
        _ = target.perform(action, with: row)
    }

    static func spacing() throws {
        let left = Easel.Item(kind: .rectangle, frame: .init(x: 100, y: 200, width: 40, height: 20))
        let right = Easel.Item(kind: .ellipse, frame: .init(x: 650, y: 510, width: 45, height: 60))
        let middle = Easel.Item(kind: .text("Pi", size: 18), frame: .init(x: 120, y: 203, width: 70, height: 32))
        let stroke = Easel.freehand([.init(180, 236), .init(200, 246)])!
        let arrow = Easel.Item.drawn(.arrow, from: .init(220, 275), to: .init(270, 290))!
        let doc = Easel(items: [right, middle, left, arrow, stroke])
        let sheet = EaselSheetView(document: doc)
        sheet.selectAll(nil)
        let selection = sheet.picked
        let spatial = [2,1,4,3,0]
        precondition(selection == doc.items.map(\.id))
        let before = sheet.document
        var notifications = 0
        sheet.onChange = { _ in notifications += 1 }
        func verify(_ current: Easel, horizontal: Bool) {
            let f = spatial.map { current.items[$0].frame }
            let gaps = zip(f, f.dropFirst()).map { a, b in
                horizontal ? b.x - a.x - a.width : b.y - a.y - a.height
            }
            precondition(gaps.count == 4 && gaps[0] > 0 && gaps.allSatisfy { abs($0 - gaps[0]) < 0.00001 }, "Horizontal = \(horizontal). Gaps = \(gaps). Frames = \(f)")
            precondition(current.items[2] == left && current.items[0] == right)
            precondition(current.items.map(\.id) == selection && selection == sheet.picked)
            for i in [3,4] {
                let old = before.items[i], new = current.items[i]
                precondition(old.moved(by: .init(new.frame.x - old.frame.x, new.frame.y - old.frame.y)) == new)
            }
        }
        let menu = sheet.objectMenu(for: middle)
        precondition(menu.items.allSatisfy { $0.title != "Filled" && $0.title != "Outline" })
        press(menu, "Distribute Horizontally")
        let horizontal = sheet.document
        verify(horizontal, horizontal: true)
        precondition(sheet.history.undos.count == 1 && notifications == 1)
        let field = sheet.subviews.compactMap { $0 as? NSTextField }.first { $0.identifier?.rawValue == middle.id.uuidString }
        precondition(field?.frame.minX == CGFloat(horizontal.items[1].frame.x))
        press(menu, "Distribute Horizontally")
        precondition(sheet.history.undos.count == 1 && notifications == 1)
        press(menu, "Distribute Vertically")
        let both = sheet.document
        verify(both, horizontal: true)
        verify(both, horizontal: false)
        precondition(sheet.history.undos.count == 2 && notifications == 2)
        for _ in 0..<4 {
            sheet.undo(nil)
            precondition(sheet.document == horizontal && sheet.picked == selection)
            sheet.undo(nil)
            precondition(sheet.document == before && sheet.picked == selection)
            sheet.redo(nil)
            sheet.redo(nil)
            precondition(sheet.document == both && sheet.picked == selection)
        }
        sheet.deleteSelected()
        precondition(sheet.document.items.isEmpty && sheet.picked.isEmpty)
        sheet.undo(nil)
        precondition(sheet.document == both && sheet.picked == selection)
        print("PASS C14 • Equal gaps on both axes with text, shapes, a freehand stroke and an arrow. Four complete undo cycles, original stacking, exact pick order and delete recovery.")
        let overlap = Easel(items: [left,.init(kind: .ellipse, frame: middle.frame),.init(kind: .rectangle, frame: middle.frame),right])
        let other = EaselSheetView(document: overlap)
        let ids = overlap.items.prefix(3).map(\.id)
        other.distribute(ids, horizontal: true)
        precondition(other.document.items.map(\.frame.x) == [100,140,210,650])
        other.distribute([ids[0], ids[0], ids[1], UUID()], horizontal: false)
        precondition(other.history.undos.count == 1)
        other.undo(nil)
        precondition(other.document == overlap)
        print("PASS C14 • Overlapping shapes pack edge to edge, an unselected item stays fixed and fewer than three unique live picks do nothing.")
    }

    static func shapeStyle() throws {
        var doc = Easel(items: [.init(kind: .rectangle, frame: .init(x: 120, y: 150, width: 46, height: 60)),
                               .init(kind: .ellipse, frame: .init(x: 230, y: 245, width: 30, height: 40))])
        doc.items[1].outlined = true
        for palette in [Easel.Palette.chill, .vibrant] {
            doc.palette = palette
            let sheet = EaselSheetView(document: doc)
            sheet.selectAll(nil)
            let menu = sheet.objectMenu(for: doc.items[0])
            precondition(menu.items.allSatisfy { !$0.title.hasPrefix("Distribute") })
            press(menu, "Outline")
            sheet.setShade(.pink)
            let data = try JSONEncoder().encode(sheet.document)
            try data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(palette.rawValue + ".json"))
            let restored = try JSONDecoder().decode(Easel.self, from: data)
            precondition(restored.items.allSatisfy { $0.outlined == true } && restored.palette == palette)
            let opened = EaselSheetView(document: restored)
            opened.selectAll(nil)
            let again = opened.objectMenu(for: restored.items[1])
            precondition(again.item(withTitle: "Outline")?.state == .on)
            press(again, "Filled")
            precondition(opened.document.items.allSatisfy { $0.outlined == nil })
            opened.undo(nil)
            precondition(opened.document == restored)
            sheet.undo(nil)
            sheet.undo(nil)
            precondition(sheet.document == doc)
        }
        print("PASS C13 • Filled and Outline commands support mixed initial styles, both palettes, JSON reopen, checked menu state and undo.")
    }

    static func navigation() {
        let board = Easel(items: [.init(kind: .ellipse, frame: .init(x: 300, y: 2720, width: 20, height: 80))])
        precondition(EaselFiles.store(board.id).saveNow(board))
        let browser = EaselBrowser(frame: NSRect(x:0,y:0,width:850,height:540),url:board.url,delegate:nil)
        let view = browser.canvasView
        let win = NSWindow(contentRect: NSRect(x: -10000,y: -10000,width: 850,height: 540), styleMask: [.titled], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.contentView = browser.containerView
        view.layoutSubtreeIfNeeded()
        let sheet = view.sheetView
        guard let scroll = sheet.enclosingScrollView else { fatalError() }
        precondition(win.makeFirstResponder(sheet))
        func key(_ n: UInt16) {
            let chars = n == 115 ? "\u{F729}" : "\u{F72B}"
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0,
                                         windowNumber: win.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: n)!
            sheet.keyDown(with: event)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        }
        let edge = NSPoint(x:310,y:2760)
        key(119)
        precondition(scroll.documentVisibleRect.contains(edge))
        browser.setZoomLevel(1.0)
        win.setContentSize(NSSize(width:590,height:410))
        view.layoutSubtreeIfNeeded()
        key(119)
        let saved = scroll.documentVisibleRect
        precondition(saved.contains(edge) && win.firstResponder === sheet)
        browser.setFocused(false)
        win.contentView = NSView(frame: view.bounds)
        win.contentView = browser.containerView
        browser.setFocused(true)
        view.layoutSubtreeIfNeeded()
        precondition(sheet.document == board && win.firstResponder === sheet)
        let visible = scroll.documentVisibleRect
        let error = max(abs(saved.minX-visible.minX),abs(saved.maxX-visible.maxX),
                        abs(saved.minY-visible.minY),abs(saved.maxY-visible.maxY))
        let errorPixels = error * scroll.magnification * win.backingScaleFactor
        precondition(visible.contains(edge) && errorPixels < 1)
        print("C15 • Maximum viewport edge change in physical pixels", errorPixels)
        key(115)
        precondition(abs(scroll.documentVisibleRect.minY) < 1 && win.firstResponder === sheet)
        precondition(!sheet.history.canUndo && sheet.document == board)
        browser.close()
        precondition(EaselFiles.current(board.id) == board)
        print("PASS C15 • Offscreen native browser navigated to the last item, zoomed, resized, detached and returned with the same edge object and keyboard focus within one pixel. Home restored the top. Saved geometry remained unchanged.")
    }

    static func export(_ root: URL) async throws {
        let source = root.appendingPathComponent("local")
        let fm = FileManager.default
        let name = "Pi π <script>alert('no')</script> & \u{05E9}\u{05DC}\u{05D5}\u{05DD}"
        var doc = Easel(title: name, items: [
            .init(kind: .rectangle, frame: .init(x: 40, y: 60, width: 80, height: 40)),
            .init(kind: .text("A & B <i>Text</i>", size: 18), frame: .init(x: 22, y: 150, width: 220, height: 40)),
            .init(kind: .image(file: "asset.png"), frame: .init(x: 100, y: 200, width: 200, height: 100)),
            .init(kind: .capture(.init(url: "https://example.test/?secret=reserved", title: "Test", image: "asset.png", live: true)), frame: .init(x: 100, y: 400, width: 200, height: 100)),
            .init(kind: .link(.init(url: "https://example.test/?private", title: "Example", image: "asset.png")), frame: .init(x: 380, y: 120, width: 320, height: 250))
        ])
        doc.items[2].altText = "Image description <a href='x'>"
        let assets = source.appendingPathComponent(doc.id.uuidString)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        let original = try EaselArchive.png(.init(easel: Easel(title: "Shape", items: [doc.items[0]]), pictures: [:]))
        try original.write(to: assets.appendingPathComponent("asset.png"))
        var broken = doc
        broken.id = UUID()
        let originals = [doc, broken]
        func load(_ id: UUID) throws -> Easel {
            guard let match = originals.first(where: { $0.id == id }) else { throw PiDocumentArchive.Failure.unreadable }
            return match
        }
        let all = try await EaselArchive.export(ids: originals.map(\.id), folder: root, source: source, editable: true, load: load)
        guard all.warnings == 2 else { fatalError("Expected missing image and omission. Got \(all.warnings)") }
        func text(_ file: String) throws -> String { try String(contentsOf: all.url.appendingPathComponent(file), encoding: .utf8) }
        let index = try text("index.html")
        let page = try text("easel-1.html")
        precondition(index.contains("easel-1.html") && index.contains("easel-2.html"))
        precondition(index.contains("Unavailable or oversized pictures: 1.") && index.contains("Editable backup omitted"))
        precondition(!page.contains("<script>") && !index.contains("<script>") && !page.contains("https://") && page.contains("&lt;i&gt;") && page.contains("Image description &lt;a"))
        precondition(!fm.fileExists(atPath: all.url.appendingPathComponent("easel-2.json").path))
        for i in 1...2 {
            let file = all.url.appendingPathComponent("easel-\(i).png")
            let data = try Data(contentsOf: file)
            guard let rep = NSBitmapImageRep(data: data), rep.pixelsWide > 100 && rep.pixelsHigh > 100 else { fatalError("PNG") }
        }
        let copy = try JSONDecoder().decode(PiDocumentArchive.self, from: Data(contentsOf: all.url.appendingPathComponent("easel-1.json")))
        precondition(copy.easels.count == 1 && copy.easels[0].easel == doc && copy.easels[0].pictures["asset.png"] == original)
        try PiDocumentRecovery.saveBoard(copy.easels[0])
        let sourceID = EaselFiles.all().first(where: { $0.title == doc.title })!.id
        let actual = EaselFiles.current(sourceID)
        precondition(actual.items.map(\.frame) == doc.items.map(\.frame))
        let window = NSWindow(contentRect: NSRect(x:-10000,y:-10000,width:650,height:410), styleMask: [.titled], backing: .buffered, defer: false)
        EaselArchive.duplicate(sourceID, in: window)
        let dupeID = EaselFiles.all().first(where: { $0.title == doc.title + " Copy" })!.id
        let dupe = EaselFiles.current(dupeID)
        precondition(actual.items.map(\.frame) == dupe.items.map(\.frame) && dupe.id != sourceID)
        let edited = dupe.moving([dupe.items[0].id],by:.init(90,120),snap:false).easel
        precondition(EaselFiles.store(dupeID).saveNow(edited))
        precondition(EaselFiles.current(dupeID).items[0].frame.x == 130 && EaselFiles.current(sourceID) == actual)
        print("PASS C12 and C17 • Restored through the production save handler. Library duplication produced a new ID and preserved the original board when the copy was moved and reloaded.")
        let editable = try copy.easels[0].prepared()
        precondition(editable.easel.id != doc.id && editable.easel.items.map(\.frame) == doc.items.map(\.frame))
        guard case .capture(let capture) = editable.easel.items[3].kind, capture.live == false else { fatalError() }
        let moved = editable.easel.moving([editable.easel.items[0].id], by: .init(90, 120), snap: false).easel
        precondition(moved.items[0].frame.x == 130 && doc.items[0].frame.x == 40)
        let one = try await EaselArchive.export(ids: [doc.id], folder: root, source: source, editable: false, load: load)
        let files = try fm.contentsOfDirectory(atPath: one.url.path).sorted()
        precondition(files == ["easel-1.html","easel-1.png","index.html"] && one.warnings == 0)
        print("PASS C17 • Same-title boards have separate offline pages and PNGs, a missing-asset warning and an exact optional JSON backup. A single view-only export omits the private backup.")
        print("PASS C17 • Escaped labels, hidden query strings, alt text, original image bytes, frozen captures and independent movement after restore.")
        if let location = ProcessInfo.processInfo.environment["PI_EASEL_FIXTURE"] {
            try fm.copyItem(at: all.url, to: URL(fileURLWithPath: location))
        }
    }
}
