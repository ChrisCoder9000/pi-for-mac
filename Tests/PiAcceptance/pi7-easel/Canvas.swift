import AppKit
import CraCore

@main @MainActor enum CheckCanvas {
    static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    static let mainID = AppPaths.supportDir.appendingPathComponent("board.id")
    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let endpoint = CommandLine.arguments[1]
        if endpoint == "reopen" {
            let id = UUID(uuidString:try String(contentsOf:mainID,encoding:.utf8))!
            let item = EaselFiles.load(id)
            let board = try PiDocumentArchive.Board.read(item, folder:EaselFiles.folder)
            precondition(item.title == "Café π" && item.items.count == 1 && board.pictures.values.first == png)
            precondition(matches("cafe").count == 3 && EaselArchive.deletedTitle == nil)
            print("PASS C12 • Restored board and original picture reopened from disk. Two same-title boards and a separate duplicate still searchable.")
            return
        }
        try lifecycle()
        try reconnect()
        cards()
        try await redirects(endpoint)
    }

    static func matches(_ text:String) -> Set<UUID> {
        Set(EaselFiles.all().filter { EaselArchive.matches($0.title,query:text) }.map(\.id))
    }

    static func lifecycle() throws {
        let board = EaselFiles.create(withPicture:png)!
        let second = EaselFiles.create()
        let id = board.id
        let first = EaselCanvasView(document:board)
        let peek = EaselCanvasView(document:board)
        precondition(EaselFiles.canvases(for:id).count == 2)
        try EaselArchive.rename(id,to:" Café π ")
        try EaselArchive.rename(second.id,to:"Café π")
        precondition(first.document.title == "Café π" && peek.document.title == first.document.title)
        precondition(matches("  CAFE ") == [id,second.id] && matches("   ").count == 2 && matches("no-result").isEmpty)
        let panel = NSWindow(contentRect:.init(x:0,y:0,width:500,height:300),styleMask:[.borderless],backing:.buffered,defer:true)
        EaselArchive.duplicate(id,in:panel)
        guard let duplicate = matches("copy").first else { fatalError("Missing duplicate") }
        precondition(duplicate != id && duplicate != second.id)
        let copy = try PiDocumentArchive.Board.read(EaselFiles.load(duplicate),folder:EaselFiles.folder)
        precondition(copy.pictures.values.first == png)
        try EaselArchive.rememberDeletion(id)
        let other = SidebarStore()
        other.tabs = [SidebarItem(tab:.init(url:board.url)), SidebarItem(tab:.init(url:second.url)), SidebarItem(tab:.init(url:board.url))]
        var closed = [UUID]()
        var late: (@MainActor @Sendable ()->Void)?
        EaselFiles.afterDelete = { late = $0 }
        EaselFiles.closeTabs(of:id,in:other) { closed.append($0) }
        precondition(closed == [other.tabs[0].id,other.tabs[2].id])
        EaselFiles.closed(first)
        EaselFiles.closed(peek)
        EaselFiles.delete(id)
        first.saveNow()
        peek.saveNow()
        precondition(matches("Cafe") == [second.id,duplicate] && EaselArchive.deletedTitle == "Café π")
        try EaselArchive.undoDeletion()
        late?()
        precondition(matches("Cafe") == [id,second.id,duplicate] && EaselArchive.deletedTitle == nil && !EaselFiles.deleted.contains(id))
        do { try EaselArchive.undoDeletion(); fatalError("Repeated deletion undo") }
        catch PiDocumentArchive.Failure.missing {}
        try id.uuidString.write(to:mainID,atomically:true,encoding:.utf8)
        print("PASS C12 • Two offscreen canvases, dark appearance, rename, duplicate title, case and diacritic matching, zero results, independent copy, targeted closure, one-step undo and delayed deletion.")
    }

    static func reconnect() throws {
        let id = UUID(), store = SidebarStore(), fs = FileManager.default
        precondition(!EaselFiles.canReconnect(id,in:store))
        store.tabs = [SidebarItem(tab:.init(url:Easel(id:id).url))]
        let placeholder = EaselCanvasView(document:Easel(id:id))
        precondition(EaselFiles.canReconnect(id,in:store))
        let bak = EaselFiles.store(id).url.appendingPathExtension("bak")
        try Data([1]).write(to:bak)
        precondition(!EaselFiles.canReconnect(id,in:store))
        try fs.removeItem(at:bak)
        let folder = EaselFiles.pictures(id)
        precondition(!EaselFiles.canReconnect(id,in:store))
        try fs.removeItem(at:folder)
        precondition(EaselFiles.canReconnect(id,in:store))
        let recovered = Easel(id:id,title:"Recovered")
        try PiDocumentRecovery.saveBoard(.init(easel:recovered,pictures:[:]),keepingIdentity:true)
        EaselFiles.synced()
        let restored = EaselFiles.load(id)
        _ = EaselFiles.changeOpen(id) { _ in restored }
        precondition(placeholder.document.title == restored.title && placeholder.document.id == id)
        precondition(store.tabs.first?.tab?.url == restored.url && !EaselFiles.canReconnect(id,in:store))
        print("PASS M30 • An unedited, missing board reconnected in place. No tab, an existing backup, an orphan image directory and a previously saved board blocked reuse.")
    }

    static func press(_ menu:NSMenu,_ title:String) {
        guard let row = menu.items.first(where: { $0.title == title }), row.isEnabled,
              let action = row.action, let target = row.target else { fatalError("Missing action \(title)") }
        _ = target.perform(action,with:row)
    }

    static func cards() {
        let sheet = EaselSheetView(document:Easel())
        let window = NSWindow(contentRect:.init(x:0,y:0,width:800,height:450), styleMask:[.borderless],backing:.buffered,defer:true)
        window.contentView = sheet
        let space = UUID(), address = "https://example.invalid/card"
        var attempts = [String](), opened = [(String,UUID)](), videos = [URL]()
        var pending: [@MainActor (EaselLinkMetadata?,Data?,Data?)->Void] = []
        EaselHooks.fetchLink = { url,done in attempts.append(url); pending.append(done) }
        EaselHooks.video = { url in videos.append(url); return NSView() }
        EaselHooks.openInSpace = { url,id in opened.append((url,id)) }
        EaselHooks.openURL = { _ in fatalError("Used current Space instead of drag source") }
        sheet.addLink("javascript:alert(1)",title:nil,at:nil,space:space)
        precondition(attempts.isEmpty && sheet.document.items.isEmpty)
        sheet.addLink(address,title:"Offline fallback",at:nil,space:space)
        let card = sheet.document.items[0]
        precondition(attempts == [address] && videos.isEmpty)
        pending[0](nil,nil,nil)
        let menu = sheet.objectMenu(for:card)
        precondition(menu.item(withTitle:"Show Video") == nil && sheet.document.items[0] == card)
        press(menu,"Open Link")
        precondition(opened.count == 1 && opened[0].1 == space && opened[0].0 == address)
        press(menu,"Refresh Preview")
        precondition(attempts == [address,address])
        let preview = EaselLinkMetadata.parse(html:"<title>Recovered</title>",url:address)
        pending[1](preview,png,nil)
        guard case .link(let link) = sheet.document.items[0].kind else { fatalError("Not a link") }
        precondition(link.title == "Recovered" && link.image != nil)
        sheet.refreshLink(card.id)
        sheet.refreshLink(card.id)
        pending[3](.parse(html:"<title>Latest</title>",url:address),nil,nil)
        pending[2](.parse(html:"<title>Stale</title>",url:address),nil,nil)
        guard case .link(let fresh) = sheet.document.items[0].kind else { fatalError("Lost link") }
        precondition(fresh.title == "Latest")
        let sites = [
            ("https://youtu.be/abcdefghijk?tracker=1","https://www.youtube-nocookie.com/embed/abcdefghijk"),
            ("https://vimeo.com/125","https://player.vimeo.com/video/125"),
            ("https://www.dailymotion.com/video/aAbb22","https://www.dailymotion.com/embed/video/aAbb22")
        ]
        for (incoming,player) in sites { precondition(EaselCards.player(incoming)?.absoluteString == player) }
        for u in ["https://vimeo.com.invalid/123","http://x@vimeo.com/123","ftp://vimeo.com/123","https://youtu.be/too-short","https://vimeo.com:443/123"] {
            precondition(EaselCards.player(u) == nil)
        }
        sheet.addLink(sites[0].0,title:"Video",at:nil,space:space)
        let video = sheet.document.items.last!
        precondition(videos.isEmpty)
        press(sheet.objectMenu(for:video),"Show Video")
        precondition(videos.map(\.absoluteString) == [sites[0].1])
        press(sheet.objectMenu(for:video),"Hide Video")
        precondition(videos.count == 1)
        print("PASS C16 • Click routed to source Space, offline title retained, Refresh Preview restored title and picture, stale reply ignored, unsupported sites rejected, Show and Hide Video used an inert player after consent.")
    }

    static func redirects(_ endpoint:String) async throws {
        let start = URL(string:endpoint)!
        let session = EaselLinkFetcher.session(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        let c = session.configuration
        precondition(c.httpCookieStorage == nil && c.urlCredentialStorage == nil && c.urlCache == nil && !c.httpShouldSetCookies)
        let accepted = await EaselLinkFetcher.read(start.appendingPathComponent("same"), using:session,image:false)
        precondition(accepted?.1.lastPathComponent == "ok")
        let denied = await EaselLinkFetcher.read(start.appendingPathComponent("cross"),using:session,image:false)
        let offline = await EaselLinkFetcher.read(start.appendingPathComponent("offline"),using:session,image:false)
        let image = await EaselLinkFetcher.read(start.appendingPathComponent("ok"),using:session,image:true)
        precondition(denied == nil && offline == nil && image == nil)
    }
}
