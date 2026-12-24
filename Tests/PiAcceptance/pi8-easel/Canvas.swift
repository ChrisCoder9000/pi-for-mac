import AppKit
import CraCore
import CraEngine
import WebKit

@main @MainActor enum CheckCardRouting {
    static let source = UUID(uuidString: "A0000000-0000-0000-0000-000000000001")!
    static let profile = UUID(uuidString: "A0000000-0000-0000-0000-000000000002")!
    static let id = UUID(uuidString: "A0000000-0000-0000-0000-000000000003")!
    static let local = AppPaths.supportDir.appendingPathComponent("Local Easel Sources")
    static let page = "https://example.invalid/card?session=synthetic"
    static let fallback = "https://example.invalid/pasted"

    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        defer { canvasTestBoard.releaseGlobally() }
        EaselHooks.routeFolder = local
        EaselHooks.sourceProfile = { $0 == source ? profile : nil }
        EaselHooks.sourceAvailable = { $0 == source }
        EaselHooks.fetchLink = { _, callback in callback(nil, nil, nil) }
        switch CommandLine.arguments[1] {
        case "save": try initial()
        case "reopen": try reopened()
        case "player": try await playback()
        case "profiles": try await profileHistory()
        default: fatalError("Unknown test")
        }
    }

    static func initial() throws {
        let board = EaselSheetView(document: Easel(id: id))
        let drag = PiCardDrag()
        drag.board = canvasTestBoard
        canvasTestBoard.clearContents()
        canvasTestBoard.setData(Data("row".utf8), forType: .easelSidebarRow)
        canvasTestBoard.setString(page, forType: .string)
        EaselHooks.sidebarLink = { _ in nil }
        precondition(!board.performDragOperation(drag) && board.document.items.isEmpty)
        EaselHooks.sidebarLink = { _ in (page, "Saved page") }
        EaselHooks.sourceSpace = { _ in nil }
        precondition(!board.performDragOperation(drag) && board.document.items.isEmpty)
        EaselHooks.sourceSpace = { _ in source }
        precondition(board.performDragOperation(drag))
        board.duplicateSelected()
        board.copy(nil)
        board.undo(nil)
        precondition(board.document.items.count == 1)
        board.redo(nil)
        precondition(board.document.items.count == 2)
        let clip = String(decoding: canvasTestBoard.data(forType: .craEaselItems)!, as: UTF8.self)
        precondition(!clip.contains(source.uuidString) && !clip.contains(profile.uuidString))
        board.paste(nil)
        canvasTestBoard.clearContents()
        canvasTestBoard.setString(fallback, forType: .string)
        board.paste(nil)
        canvasTestBoard.clearContents()
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        canvasTestBoard.setData(png, forType: .png)
        board.paste(nil)
        precondition(board.document.items.count == 5)
        guard case .image = board.document.items.last!.kind else { fatalError("Pasted picture missing") }
        precondition(EaselFiles.store(id).saveNow(board.document))
        let data = try String(contentsOf: EaselFiles.store(id).url, encoding: .utf8)
        precondition(!data.contains(source.uuidString) && !data.contains(profile.uuidString))
        let file = local.appendingPathComponent(id.uuidString + ".json")
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        precondition(attributes[.posixPermissions] as? Int == 0o600)
        let routes = try String(contentsOf: file, encoding: .utf8)
        precondition(!routes.contains("example.invalid") && !routes.contains("synthetic"))
        print("PASS C16 • Sidebar drop, rejected private/stale drop with secondary URL, duplicate/undo/redo, copied card, URL and PNG paste on a private pasteboard. No Space or profile ID in board or clipboard. Source map mode 0600, no cleartext page addresses.")
    }

    static func press(_ menu: NSMenu, _ name: String) {
        guard let row = menu.item(withTitle: name), row.isEnabled, let action = row.action, let target = row.target else {
            fatalError("Missing action \(name)")
        }
        _ = target.perform(action, with: row)
    }

    static func reopened() throws {
        let document = EaselFiles.load(id)
        let sheet = EaselSheetView(document: document)
        var opened = [String](), normal = [String]()
        EaselHooks.openInSpace = { url, target in
            precondition(target == source)
            opened.append(url)
        }
        EaselHooks.openURL = { normal.append($0) }
        for item in document.items.prefix(3) { press(sheet.objectMenu(for: item), "Open Link") }
        precondition(opened == [page, page, page] && normal.isEmpty)
        press(sheet.objectMenu(for: document.items[3]), "Open Link")
        precondition(normal == [fallback])
        let first = document.items[0]
        let beforeChange = sheet.objectMenu(for: first)
        EaselHooks.sourceProfile = { _ in nil }
        press(beforeChange, "Open Link")
        let menu = sheet.objectMenu(for: first)
        precondition(menu.item(withTitle: "Original Space Unavailable")?.isEnabled == false)
        precondition(menu.item(withTitle: "Open Link") == nil && normal == [fallback] && opened.count == 3)
        press(menu, "Open in Current Space")
        precondition(normal == [fallback, page])
        EaselHooks.sourceProfile = { _ in profile }
        EaselHooks.sourceAvailable = { _ in false }
        sheet.openLink(first.id, url: page)
        precondition(normal.count == 2 && opened.count == 3)
        EaselHooks.sourceAvailable = { $0 == source }
        var modified = document
        guard case .link(var replacement) = first.kind else { fatalError() }
        replacement.url = "https://different.invalid/"
        modified.items[0].kind = .link(replacement)
        let changed = EaselSheetView(document: modified)
        changed.openLink(first.id, url: replacement.url)
        changed.openLink(first.id, url: page)
        precondition(opened.count == 3 && normal.count == 2)
        let route = local.appendingPathComponent(id.uuidString + ".json")
        let original = try Data(contentsOf: route)
        try Data([0,1,2]).write(to: route)
        sheet.openLink(first.id, url: page)
        precondition(opened.count == 3 && normal.count == 2)
        try original.write(to: route)
        try EaselArchive.rememberDeletion(id)
        EaselFiles.delete(id)
        precondition(!FileManager.default.fileExists(atPath: route.path))
        try EaselArchive.undoDeletion()
        let restored = EaselSheetView(document: EaselFiles.load(id))
        press(restored.objectMenu(for: restored.document.items[0]), "Open Link")
        precondition(opened.count == 4 && normal.count == 2)
        print("PASS C16 • Fresh process restored three Space-bound cards and a plain URL. Reassignment to Default, missing Space, stale menu, changed URL and corrupt routing map never switched profiles. Explicit fallback and deletion undo passed.")
    }

    static func assertJS(_ js: String, on view: WKWebView) async throws {
        for _ in 0..<90 {
            if (try? await view.evaluateJavaScript(js) as? Bool) == true { return }
            try await Task.sleep(nanoseconds: 80_000_000)
        }
        fatalError("Unmet WebKit condition: \(js)")
    }

    /// Two actual WebKit session stores stand in for the normal window targets.
    /// Their cookies are local markers. No account or real authorization is used.
    static func profileHistory() async throws {
        let local = CommandLine.arguments[2]
        let extra = UUID()
        let otherProfile = UUID()
        let document = Easel(id: UUID())
        let sheet = EaselSheetView(document: document)
        let url = local + "/jump"
        let destinations = [source: profile, extra: otherProfile]
        var sessions: [UUID: WKWebView] = [:]
        for (owner, marker) in [(profile, "red"), (otherProfile, "blue")] {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let view = WKWebView(frame: .init(x: 0, y: 0, width: 640, height: 360), configuration: config)
            sessions[owner] = view
            view.load(URLRequest(url: URL(string: local + "/home/" + marker)!))
            try await assertJS("document.cookie === 'testProfile=\(marker)' && document.readyState === 'complete'", on: view)
        }
        EaselHooks.sourceProfile = { destinations[$0] }
        EaselHooks.sourceAvailable = { destinations[$0] != nil }
        EaselHooks.openURL = { _ in fatalError("Unexpected fallback") }
        var deliveries = [UUID]()
        EaselHooks.openInSpace = { next, space in
            let owner = destinations[space]!
            deliveries.append(owner)
            sessions[owner]!.load(URLRequest(url: URL(string: next)!))
        }
        for space in [source, extra] { sheet.addLink(url, title: "Same URL", at: nil, space: space) }
        precondition(EaselFiles.store(document.id).saveNow(sheet.document))
        let restored = EaselSheetView(document: EaselFiles.load(document.id))
        for (index, owner, marker) in [(0, profile, "red"), (1, otherProfile, "blue")] {
            let chosen = sessions[owner]!
            press(restored.objectMenu(for: restored.document.items[index]), "Open Link")
            try await assertJS("document.title === 'session-\(marker)' && location.pathname === '/arrive' && document.readyState === 'complete'", on: chosen)
            precondition(chosen.canGoBack && !chosen.canGoForward)
            chosen.goBack()
            try await assertJS("location.pathname === '/home/\(marker)' && document.readyState === 'complete'", on: chosen)
            precondition(chosen.canGoForward)
            chosen.goForward()
            try await assertJS("document.title === 'session-\(marker)' && location.pathname === '/arrive' && document.readyState === 'complete'", on: chosen)
        }
        precondition(deliveries == [profile, otherProfile])
        let preview = EaselLinkFetcher.session(configuration: .ephemeral)
        defer { preview.invalidateAndCancel() }
        let response = await EaselLinkFetcher.read(URL(string: url)!, using: preview, image: false)
        precondition(response == nil)
        print("PASS C16 • Two temporary WebKit destinations for the same card URL received their own loopback session through a redirect. Each tab navigated back and forward independently. The anonymous metadata client was refused.")
    }

    static func playback() async throws {
        let server = CommandLine.arguments[2]
        let other = CommandLine.arguments[3]
        let sheet = EaselSheetView(document: Easel())
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 900, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = sheet
        var opened: [EaselVideoView] = []
        EaselHooks.video = { url in
            precondition(url.absoluteString == "https://player.vimeo.com/video/1234")
            let view = EaselVideoView(player: URL(string: server + "/player")!)
            opened.append(view)
            return view
        }
        sheet.addLink("https://vimeo.com/1234?omitted=1", title: "Video", at: nil)
        let card = sheet.document.items[0]
        precondition(opened.isEmpty)
        press(sheet.objectMenu(for: card), "Show Video")
        let view = opened[0]
        precondition(!view.configuration.websiteDataStore.isPersistent)
        try await assertJS("document.querySelector('video')?.readyState >= 1", on: view)
        try await assertJS("document.querySelector('video').paused", on: view)
        _ = try await view.evaluateJavaScript("document.cookie='fixture=private';document.querySelector('video').play();'requested'")
        try await assertJS("document.cookie.includes('fixture=private') && !document.querySelector('video').paused && document.querySelector('video').currentTime > 0.04", on: view)
        press(sheet.objectMenu(for: card), "Hide Video")
        precondition(view.superview == nil)
        try await assertJS("document.querySelector('video').paused", on: view)
        press(sheet.objectMenu(for: card), "Show Video")
        let fresh = opened[1]
        try await assertJS("document.querySelector('video') != null && !document.cookie.includes('fixture=private')", on: fresh)
        _ = try await fresh.evaluateJavaScript("location.href='\(other)/blocked';'requested'")
        try await Task.sleep(nanoseconds: 350_000_000)
        precondition(fresh.url?.absoluteString == server + "/player")
        sheet.closeLives()
        precondition(fresh.superview == nil)
        print("PASS C16 • A real ephemeral WKWebView played the local silent movie on request. Hide paused playback. A new player received no prior cookie, and an off-origin top-level navigation was canceled.")
    }
}
