import Foundation
import CoreGraphics
import ImageIO

@main @MainActor enum CreativeChecks {
    static let sourceURL = "https://fixture.invalid/article?part=4#row-42"
    static let selector = ".fixture-sponsored"
    static let localCSS = "p { color: #355a77; }"
    static let marker = "/* local optional script fixture */"
    static let boostURL = "https://fixture.invalid/entry"
    static let archive = AppPaths.file("private-docs.json")
    static let shared = AppPaths.file("style.txt")

    // A small graphic of 42 is the selected region. Never invoke a window or the pasteboard.
    static func numberedRegion() -> Data {
        let c = CGContext(data:nil, width:160, height:96, bitsPerComponent:8, bytesPerRow:0,
                          space:CGColorSpaceCreateDeviceRGB(), bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(red:1,green:1,blue:1,alpha:1)
        c.fill(CGRect(x:0,y:0,width:160,height:96))
        c.setFillColor(red:0,green:0,blue:0,alpha:1)
        for (row,bits) in ["101 111","101 001","111 111","001 100","001 111"].enumerated() {
            for (column,bit) in bits.enumerated() where bit == "1" {
                c.fill(CGRect(x:24+column*16, y:72-row*16,width:16,height:16))
            }
        }
        let bytes = NSMutableData()
        let dest = CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest,c.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(dest))
        return bytes as Data
    }

    static func create() async throws {
        targetPane()
        try palettes(true)
        let data = numberedRegion()
        var browser: CraBrowser? = CraBrowser()
        final class WeakBrowser { weak var value: CraBrowser? }
        let ref = WeakBrowser()
        ref.value = browser
        let source: Easel.Capture? = await withCheckedContinuation { wait in
            CaptureController().captureSource(browser!, rect:.init(x:6,y:9,width:80,height:48),page:.init(width:800,height:600)) {
                wait.resume(returning:$0)
            }
        }
        guard let source else { fatalError("no metadata") }
        precondition(source.area == .init(x:9,y:13.5,width:120,height:72))
        precondition(source.url == sourceURL && source.scroll == .init(13,410))
        var first = EaselFiles.create(withPicture:data,source:source)!
        var second = EaselFiles.create()
        first.title = "Fixture"
        second.title = first.title
        second.items = [.init(kind:.rectangle,frame:.init(x:30,y:50,width:190,height:120))]
        precondition(EaselFiles.store(first.id).saveNow(first))
        precondition(EaselFiles.store(second.id).saveNow(second))
        precondition(EaselFiles.add(picture:data,to:second.id,source:source))
        precondition(!EaselFiles.add(picture:Data(),to:second.id,source:source))
        browser = nil
        precondition(ref.value == nil, "source still alive")
        // Persistence uses ISO8601 with second precision. Compare both boards
        // after that boundary and explicitly bound lost sub-second precision.
        let persisted = EaselFiles.load(first.id)
        guard case .capture(let saved) = persisted.items[0].kind else { fatalError() }
        precondition(abs(saved.captured!.timeIntervalSince(source.captured!)) < 1)
        let boards = try [persisted, EaselFiles.load(second.id)].map { try PiDocumentArchive.Board.read($0, folder:EaselFiles.folder) }
        var style = Boost(host:"fixture.invalid",name:"Local")
        style.js = marker
        style.css = localCSS
        style.zapped = [selector]
        style.hue = 0.42
        style.strength = 0.8
        style.brightness = 32
        style.enabled = false
        let store = BoostStore.shared
        store.add(style)
        let preview = Boost.onPage(at:boostURL,from:store.boosts,previewing:style.id,engineTints:false)
        precondition(preview?.css.contains(localCSS) == true && preview?.js.isEmpty == true)
        precondition(Boost.applying(to:boostURL,from:store.boosts).isEmpty)
        let ui = SharedBoost(style)
        precondition(ui.problems.isEmpty && ui.link != nil)
        let shareData = try JSONEncoder().encode(ui)
        precondition(!String(decoding:shareData,as:UTF8.self).contains(marker))
        try sharedWithoutScript(style).write(to:shared,atomically:true,encoding:.utf8)
        let local = PiDocumentArchive(easels:boards,boosts:[style])
        try local.encoded().write(to:archive,options:.atomic)
        // Let the real app's deferred disk writes finish before process exit.
        try await Task.sleep(nanoseconds:750_000_000)
        waitForPersistenceWrites()
        print("PASS C11/C12 — saved a numbered region to a new and a chosen Easel with the same title, rejected empty data and released the page")
        print("PASS C21/C23 — disabled preview skipped the script, exported a local archive and a share link without JavaScript")
    }

    static func reopen() async throws {
        try palettes(false)
        let local = try JSONDecoder().decode(PiDocumentArchive.self,from:Data(contentsOf:archive))
        let all = EaselFiles.all()
        precondition(all.count == 2 && Set(all.map(\.id)).count == 2 && all.allSatisfy{$0.title == "Fixture"})
        for (i,saved) in local.easels.enumerated() {
            let board = EaselFiles.load(saved.easel.id)
            precondition(board == saved.easel && board.items.count == i+1)
            let item = board.items.last!
            guard case .capture(let capture) = item.kind else { fatalError("lost capture") }
            precondition(capture.live != true && capture.url == sourceURL && capture.title == "Numbered article — 42")
            precondition(capture.area == .init(x:9,y:13.5,width:120,height:72) && capture.scroll == .init(13,410))
            precondition(capture.viewport == .init(1200,900) && item.frame == .init(x:120,y:i == 0 ? 160:210,width:120,height:72))
            let data = try Data(contentsOf:EaselFiles.pictures(board.id).appendingPathComponent(capture.image))
            precondition(saved.pictures[capture.image] == data && data == numberedRegion())
            let decoded = try PiDocumentArchive.Board.image(data)
            precondition(decoded.preview.width == 160 && decoded.preview.height == 96)
            let button = Easel.captureBarButtonRects(capture,card:item.frame).first{$0.0 == .open}!.1
            let hit = Easel.captureBarButton(at:.init(button.x+button.width/2,button.y+button.height/2),capture,card:item.frame)
            precondition(hit == .open)
            var urls:[String] = []
            EaselHooks.openURL = { urls.append($0) }
            Sheet(board).pressCaptureButton(hit!,on:item.id,capture:capture)
            precondition(urls == [sourceURL])
            let editable = try saved.prepared()
            precondition(editable.easel.id != board.id && editable.easel.items.last?.frame == item.frame)
            let moved = editable.easel.moving([item.id],by:.init(12,9),snap:false).easel
            precondition(moved.items.last?.frame.x == item.frame.x + 12 && EaselFiles.load(board.id) == board)
        }
        print("PASS C11/C17 — offline restart, decoded both images, original crop and title, source actions, restored independent copies with editable geometry")
        let first = local.easels[0].easel
        let last = local.easels[1].easel
        let a = EaselCanvasView(first), b = EaselCanvasView(first)
        EaselFiles.opened(a)
        EaselFiles.opened(b)
        precondition(EaselFiles.changeOpen(first.id) { board in var edited = board; edited.title = "Renamed"; return edited })
        precondition(a.document == b.document && EaselFiles.all().first(where:{$0.id == first.id})?.title == "Renamed")
        let tabs = SidebarStore()
        tabs.rows = [first,first,last].map{.init(id:UUID(),tab:.init(url:$0.url))}
        var closed:[UUID] = []
        EaselFiles.closeTabs(of:first.id,in:tabs) { closed.append($0) }
        precondition(closed == Array(tabs.rows.prefix(2).map(\.id)))
        EaselFiles.closed(a)
        EaselFiles.closed(b)
        EaselFiles.afterDelete = { $0() }
        EaselFiles.delete(first.id)
        precondition(EaselFiles.all().map(\.id) == [last.id])
        precondition(!FileManager.default.fileExists(atPath:EaselFiles.folder.appendingPathComponent(first.id.uuidString).path))
        precondition(EaselFiles.load(last.id) == last)
        print("PASS C12 — two open views agree on a rename, deletion closed only matching tabs and preserved the other same-name board")
        try layers()
        try await boosts(local.boosts[0])
    }

    static func layers() throws {
        let items = [Easel.Item.Kind.rectangle,.ellipse,.rectangle].enumerated().map { idx,kind in
            Easel.Item(kind:kind,frame:.init(x:Double(idx*10),y:Double(idx*10),width:100,height:100))
        }
        let board = Easel(items:items)
        let sheet = Sheet(board)
        let ids = items.map(\.id)
        precondition(board.touching(.init(x:40,y:40,width:5,height:5)) == ids)
        let group = Easel.picked(Easel.picked([],click:ids[1],extend:false), click:ids[0], extend:true)
        sheet.picked = group
        sheet.perform("Move") { $0 = $0.moving(group,by:.init(5,9),snap:false).easel }
        let moved = sheet.document
        precondition(moved.items[0].frame.x == 5 && moved.items[1].frame.y == 19 && moved.items[2] == items[2])
        sheet.perform("Bring to Front") { $0.bringToFront(group) }
        let front = sheet.document
        precondition(front.items.map(\.id) == [ids[2],ids[0],ids[1]])
        for _ in 0..<2 {
            sheet.undo(nil); precondition(sheet.document == moved && sheet.picked == group)
            sheet.undo(nil); precondition(sheet.document == board && sheet.picked == group && !sheet.history.canUndo)
            sheet.redo(nil); precondition(sheet.document == moved && sheet.picked == group)
            sheet.redo(nil); precondition(sheet.document == front && sheet.picked == group && !sheet.history.canRedo)
        }
        sheet.deleteSelected()
        precondition(sheet.document.items == [items[2]])
        sheet.undo(nil)
        precondition(sheet.document == front)
        print("PASS C14 — three overlapping objects, group move, layer order, exact selection across two undo and redo cycles, delete and item restoration")
        let remaining = sheet.document.items.first { !group.contains($0.id) }!
        precondition(sheet.picked == group)
        for _ in 0..<4 {
            sheet.redo(nil)
            precondition(sheet.picked.isEmpty && sheet.document.items == [remaining])
            sheet.picked = [remaining.id]
            sheet.undo(nil)
            precondition(sheet.document == front && sheet.picked == group)
        }
        print("PASS C14 — deletion undo preserves pick order even after changing the selection")
        // Start fresh to check independent deletion histories and trimming.
        sheet.replace(with: board)
        let reversedPair = [ids[2],ids[0]]
        sheet.picked = reversedPair
        sheet.deleteSelected()
        sheet.undo(nil)
        precondition(sheet.picked == reversedPair)
        try deletionBranches(sheet, board: board, group: reversedPair)
    }

    static func deletionBranches(_ sheet: Sheet, board: Easel, group: [UUID]) throws {
        let items = board.items
        let ids = items.map(\.id)
        sheet.picked = [ids[1]]
        sheet.deleteSelected()
        precondition(!sheet.history.canRedo && sheet.picked.isEmpty)
        sheet.picked = group
        sheet.deleteSelected()
        precondition(sheet.document.items.isEmpty && sheet.history.undos.count == 2)
        sheet.undo(nil)
        precondition(sheet.picked == group && sheet.document.items.map(\.id) == [ids[0],ids[2]])
        sheet.undo(nil)
        precondition(sheet.picked == [ids[1]] && sheet.document == board)
        print("PASS C14 — branched history drops obsolete redo, consecutive deletions restore their own distinct selections")
        sheet.picked = group
        sheet.perform("Move") { $0 = $0.moving(group,by:.init(8,3),snap:false).easel }
        let movedAgain = sheet.document
        sheet.perform("Reorder") { $0.bringToFront(group) }
        let frontAgain = sheet.document
        sheet.deleteSelected()
        for _ in 0..<3 {
            sheet.undo(nil); precondition(sheet.document == frontAgain && sheet.picked == group)
            sheet.undo(nil); precondition(sheet.document == movedAgain && sheet.picked == group)
            sheet.undo(nil); precondition(sheet.document == board && sheet.picked == group)
            sheet.redo(nil); precondition(sheet.document == movedAgain && sheet.picked == group)
            sheet.redo(nil); precondition(sheet.document == frontAgain && sheet.picked == group)
            sheet.redo(nil); precondition(sheet.document.items == [items[1]] && sheet.picked.isEmpty)
        }
        print("PASS C14 — three complete cycles of group move, layer order, delete, undo and redo with exact board and selection")
        sheet.replace(with:board)
        precondition(!sheet.history.canUndo && !sheet.history.canRedo)
        sheet.picked = [UUID(),ids[0]]
        sheet.deleteSelected()
        sheet.undo(nil)
        precondition(sheet.picked == [ids[0]])
        sheet.picked = group
        sheet.deleteSelected()
        for i in 0..<(EaselHistory.limit+2) { sheet.perform("Rename") { $0.title = String(i) } }
        precondition(sheet.history.undos.count == EaselHistory.limit)
        for _ in 0..<EaselHistory.limit { sheet.undo(nil) }
        precondition(sheet.picked.isEmpty && !sheet.history.canUndo)
        print("PASS C14 — replacing a board resets history, missing IDs are filtered, trimmed steps cannot restore stale selections")
    }

    static func boosts(_ style: Boost) async throws {
        let store = BoostStore.shared
        precondition(store.boost(style.id) == style && style.css == localCSS && style.js == marker && style.zapped == [selector])
        let loaded = SharedBoost.from(link:try String(contentsOf:shared,encoding:.utf8))!
        let restored = loaded.boost()
        precondition(restored.host == style.host && restored.name == style.name && restored.zapped == style.zapped)
        precondition(restored.css == style.css && restored.js.isEmpty && restored.hue == style.hue && restored.strength == style.strength)
        store.delete(style.id)
        precondition(store.boost(style.id) == nil)
        let installed = offerAndInstall(restored)
        let shown = Boost.onPage(at:boostURL,from:store.boosts,previewing:installed.id,engineTints:false)
        precondition(shown?.css.contains(selector) == true && shown?.js.isEmpty == true)
        store.delete(installed.id)
        try store.recoverAppearance(style)
        let disabled = BuiltInBoosts.saved(store.boosts)
        precondition(disabled.count == 1 && disabled[0].enabled == false && disabled[0].js.isEmpty && disabled[0].css.isEmpty)
        precondition(Boost.applying(to:boostURL,from:store.boosts).isEmpty)
        let hostile = Data(#"{"v":1,"name":"Fixture","host":"fixture.invalid","js":"marker","css":"p{color:red}"}"#.utf8)
        precondition(SharedBoost.from(json:hostile)?.boost().js.isEmpty == true)
        var invalid = loaded
        invalid.zapped = ["{}"]
        precondition(!invalid.problems.isEmpty && invalid.link == nil)
        print("PASS C21/C23 — exact private source after restart, local style share and reinstall retained color, CSS and selectors, blocked invalid selector and ignored script fields")
        let held = disabled[0].pendingSource
        precondition(held?.css == style.css && held?.js == style.js && held?.zapped == style.zapped)
        print("PASS C21 — CSS, JS and Zap rules remain in locked editor fields without live changes")
    }

    static func main() async throws {
        if CommandLine.arguments.last == "create" { try await create() }
        else { try await reopen() }
    }
}

extension CreativeChecks {
    static func targetPane() {
        let control = FakeToolbar()
        for mode in [ToolMode.normal,.developer] {
            control.model = ToolState(kind:mode)
            control.paneTabID = UUID()
            control.actions.focus = UUID()
            control.addressMenu()!.items.first{ $0.shortcut == "capturePage" }!.run()
            precondition(control.actions.routed.last!.0 == "capturePage")
            precondition(control.actions.routed.last!.1 == control.paneTabID)
        }
        control.model = ToolState(kind:.hidden)
        precondition(control.addressMenu() == nil)
        print("PASS C11 — both normal and developer toolbar Capture commands focus the intended tab before dispatch")
    }

    static func fingerprint(_ e: Easel) -> [String] {
        let geometry = e.items.map { i in
            let f = i.frame
            let handles = Easel.handles(for:i.kind)
            for corner in handles {
                let x = corner == .topLeft || corner == .bottomLeft ? f.x : f.x+f.width
                let y = corner == .topLeft || corner == .topRight ? f.y : f.y+f.height
                precondition(Easel.corner(of:f,at:.init(x,y),kind:i.kind) == corner)
            }
            return "\(f.x) \(f.y) \(f.width) \(f.height) \(handles.count) \(i.shade?.rawValue ?? "-") \(i.outlined == true)"
        }
        return geometry + [false,true].flatMap { dark in
            Easel.Shade.allCases.map { Easel.hex($0,palette:e.palette,dark:dark) }
        }
    }

    static func palettes(_ write: Bool) throws {
        for tool in Easel.Tool.allCases {
            let item = EaselToolbarLayout.Item.tool(tool)
            let r = EaselToolbarLayout.rect(of:item)
            precondition(EaselToolbarLayout.item(at:.init(x:r.midX,y:r.midY)) == item)
            precondition(Easel.Tool.picked(byKey:String(tool.key)) == tool)
            precondition(Easel.Tool.picked(byKey:String(tool.key),command:true) == nil)
        }
        for palette in Easel.Palette.menu {
            let path = AppPaths.file(palette.rawValue+".json")
            let reference = AppPaths.file(palette.rawValue+"-expected.json")
            if write {
                let first = Easel.Point(120,140)
                var box = Easel.shape(.rectangle,from:first,to:first)!
                var circle = Easel.shape(.ellipse,from:first,to:.init(240,260))!
                let arrow = Easel.shape(.arrow,from:.init(94,16),to:.init(224,150))!
                let stroke = Easel.freehand([.init(1,1),.init(28,57),.init(48,18)])!
                precondition(box.frame.width == 200 && circle.frame.width == 120)
                box.shade = .lightGreen
                circle.shade = .pink
                circle.outlined = true
                var text = Easel.Item(kind:.text("Pi",size:30),frame:.init(x:42,y:95,width:80,height:42))
                let adjusted = Easel.resizedText(text.frame,corner:.right,to:.init(222,0))!
                text.fixedWidth = true
                text.frame.width = adjusted.width
                text.shade = .lightBlue
                precondition(text.frame.width == 180)
                let picture = Easel.Item(kind:.image(file:"region.png"),frame:.init(x:22,y:24,width:160,height:96))
                var board = Easel(items:[box,circle,arrow,stroke,text,picture])
                board.palette = palette
                let store = JSONStore<Easel>(path.lastPathComponent)
                precondition(store.saveNow(board))
                try JSONEncoder().encode(fingerprint(board)).write(to:reference)
            } else {
                let board = JSONStore<Easel>(path.lastPathComponent).load { fatalError() }
                let expected = try JSONDecoder().decode([String].self,from:Data(contentsOf:reference))
                precondition(board.palette == palette && board.items.count == 6 && fingerprint(board) == expected)
                precondition(board.items[4].fixedWidth == true && board.items[4].frame.width == 180)
                precondition(board.items[0].outlined != true && board.items[1].outlined == true)
                precondition(Easel.shapeFillOpacity == 0.75 && Easel.shapeStroke == 2.5)
            }
        }
        if !write {
            precondition(Easel.offersFill(to:[.ellipse,.rectangle],editsImage:true))
            precondition(!Easel.offersFill(to:[.ellipse,.rectangle],editsImage:false))
            print("PASS C13 — seven tool buttons and shortcuts, click and drag geometry, text width, handles and all 44 palette color results survive restart")
            print("GAP C13 — the filled or outlined choice is available only in the image editor")
        }
    }
}
