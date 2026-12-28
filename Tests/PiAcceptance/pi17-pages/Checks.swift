import AppKit

enum CraLog { static func note(_ text: String) {} }
enum ShinyToast { enum Action {} }
@MainActor enum AppDelegate {
    static let pasteboard = NSPasteboard.withUniqueName()
}

@MainActor final class CraBrowser: NSObject {
    var currentURL = ""
    var navigationStarts = 0
    var isClosed = false
    typealias Reply = (String?, String?) -> Void
    var pending = [(String, Reply)]()
    var documentDownloads = 0
    func sendDevToolsMethod(_ method: String, params: String, completion: @escaping Reply) {
        if method == SavePageAs.download.method && params == SavePageAs.download.params {
            documentDownloads += 1
        }
        pending.append((method, completion))
    }
    func take(_ method: String = "Runtime.evaluate") -> Reply {
        let next = pending.removeFirst()
        precondition(next.0 == method)
        return next.1
    }
}

enum AppPaths {
    static func file(_ path: String) -> URL { preconditionFailure("unexpected test override") }
}

// Keep the real format selector. Supply only the sheet's response.
@MainActor final class FixturePanel {
    var accessoryView: NSView?
    var canCreateDirectories = false
    var nameFieldStringValue = ""
    var url: URL?
    static var name = ""
    static var count = 0
    static var answer: ((PageExportFormat, URL?) -> Void)!
    func beginSheetModal(for window: NSWindow, completionHandler: @escaping (NSApplication.ModalResponse) -> Void) {
        Self.count += 1
        Self.name = nameFieldStringValue
        let popup = (accessoryView as! NSStackView).arrangedSubviews.last as! NSPopUpButton
        precondition(canCreateDirectories && popup.numberOfItems == 2 && popup.indexOfSelectedItem == 0)
        Self.answer = { [self] format, destination in
            popup.selectItem(at: format == .singleFile ? 0 : 1)
            precondition(popup.sendAction(popup.action!, to: popup.target))
            precondition(nameFieldStringValue.hasSuffix(format == .singleFile ? ".mhtml" : ".html"))
            url = destination
            completionHandler(destination == nil ? .cancel : .OK)
        }
    }
}

@MainActor final class Host: PageCommandHost {
    var commandBrowser: CraBrowser? {
        didSet { if commandBrowser !== oldValue { commandFocusRevision += 1 } }
    }
    var commandFocusRevision: UInt = 0
    var commandPage: (url: String, title: String)? {
        commandBrowser.map { ($0.currentURL, URL(string: $0.currentURL)!.lastPathComponent) }
    }
    var commandWindow: NSWindow? = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    var commandPageColor: String?
    var commandPageScreenRect: NSRect?
    var messages = [String]()
    func showCommandToast(_ text: String, action: ShinyToast.Action?) { messages.append(text) }
}

@main @MainActor enum Checks {
    static func main() throws {
        _ = NSApplication.shared
        let board = AppDelegate.pasteboard
        defer { board.releaseGlobally() }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let file = root.appendingPathComponent("document.html")
        let host = Host(), left = CraBrowser(), right = CraBrowser()
        left.currentURL = "https://example.test/Left"
        right.currentURL = "https://example.test/Right"
        let html = #"{"result":{"value":"text/html"}}"#
        let pdf = #"{"result":{"value":"application/pdf"}}"#
        let snapshot = #"{"result":{"value":"<p>Right</p>"}}"#
        host.commandBrowser = left
        PageCommands.savePageAs(host)
        PageCommands.savePageAs(host)
        precondition(left.pending.count == 1)
        host.commandBrowser = right
        left.take()(html, nil)
        precondition(FixturePanel.count == 0)
        PageCommands.savePageAs(host)
        host.commandBrowser = left
        host.commandBrowser = right
        right.take()(pdf, nil)
        precondition(right.pending.isEmpty && FixturePanel.count == 0)
        PageCommands.savePageAs(host)
        right.navigationStarts += 1
        right.take()(pdf, nil)
        precondition(right.pending.isEmpty)
        print("PASS stale HTML, PDF, same-URL reload, switch away and back, repeated shortcut")

        func choose() {
            PageCommands.savePageAs(host)
            let probe = right.take()
            let count = FixturePanel.count
            probe(html, nil)
            probe(html, nil)
            precondition(FixturePanel.name == "Right.mhtml" && FixturePanel.count == count + 1)
        }
        choose()
        FixturePanel.answer(.htmlOnly, nil)
        FixturePanel.answer(.htmlOnly, file)
        precondition(right.pending.isEmpty && host.messages.isEmpty)
        choose()
        host.commandBrowser = left
        FixturePanel.answer(.htmlOnly, file)
        precondition(right.pending.isEmpty && left.pending.isEmpty)
        host.commandBrowser = right
        choose()
        FixturePanel.answer(.htmlOnly, file)
        right.navigationStarts += 1
        right.take()(snapshot, nil)
        precondition(!FileManager.default.fileExists(atPath: file.path))
        choose()
        FixturePanel.answer(.htmlOnly, file)
        FixturePanel.answer(.htmlOnly, file)
        let write = right.take()
        write(snapshot, nil)
        write(html, nil)
        let saved = try String(contentsOf: file, encoding: .utf8)
        precondition(saved == "<p>Right</p>" && right.pending.isEmpty && host.messages.count == 1)
        print("PASS cancel, retry, stale sheet and export, duplicate callback suppression, exact HTML bytes")

        choose()
        FixturePanel.answer(.htmlOnly, file.appendingPathComponent("missing"))
        right.take()(snapshot, nil)
        precondition(host.messages.count == 2 && host.messages[1] != host.messages[0])
        choose()
        FixturePanel.answer(.singleFile, file)
        right.take("Page.captureSnapshot")(nil, "not available")
        let original = try String(contentsOf: file, encoding: .utf8)
        precondition(original == saved && host.messages[2] == host.messages[1])
        choose()
        FixturePanel.answer(.singleFile, file)
        right.take("Page.captureSnapshot")(#"{"data":"MIME-Version: 1.0"}"#, nil)
        let archive = try String(contentsOf: file, encoding: .utf8)
        precondition(archive == "MIME-Version: 1.0")
        let beforePDF = host.messages.count
        PageCommands.savePageAs(host)
        let firstProbe = right.take()
        firstProbe(pdf, nil)
        firstProbe(pdf, nil)
        PageCommands.savePageAs(host)
        precondition(right.pending.count == 1 && right.documentDownloads == 1)
        let firstSave = right.take()
        firstSave(nil, nil)
        firstSave(nil, "late failure")
        precondition(host.messages.count == beforePDF && right.pending.isEmpty)
        print("PASS destination failure, failed export preserves old bytes, MHTML, PDF dispatch")

        PageCommands.savePageAs(host)
        let retry = right.take()
        firstProbe(pdf, nil)
        firstSave(nil, "stale failure")
        precondition(right.pending.isEmpty && host.messages.count == beforePDF)
        retry(pdf, nil)
        retry(pdf, nil)
        precondition(right.pending.count == 1 && right.documentDownloads == 2)
        let retrySave = right.take()
        retrySave(nil, "fixture denial")
        retrySave(nil, "duplicate failure")
        precondition(right.pending.isEmpty && host.messages.count == beforePDF + 1)
        precondition(left.documentDownloads == 0)
        print("PASS one PDF download per explicit save, with repeated probes, stale completions and retry")

        if getuid() != 0 {
            let locked = root.appendingPathComponent("read-only")
            try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: false)
            precondition(chmod(locked.path, 0o500) == 0)
            defer { chmod(locked.path, 0o700) }
            choose()
            FixturePanel.answer(.htmlOnly, locked.appendingPathComponent("blocked.html"))
            right.take()(snapshot, nil)
            let files = try FileManager.default.contentsOfDirectory(atPath: locked.path)
            precondition(files.isEmpty && host.messages.last == host.messages[1])
            print("PASS permission denial leaves no output or partial file")
        }

        let selection = #"{"result":{"value":"selected text"}}"#
        board.clearContents()
        board.setString("original", forType: .string)
        PageCommands.copyURLAsQuote(host)
        host.commandBrowser = left
        right.take()(selection, nil)
        precondition(board.string(forType: .string) == "original")
        PageCommands.copyURLAsQuote(host)
        left.take()(selection, nil)
        let text = board.string(forType: .string)!
        precondition(text.contains("selected text") && text.contains(left.currentURL) && !text.contains("Right"))
        print("PASS named clipboard, selected text and URL belong to the same pane")
    }
}
