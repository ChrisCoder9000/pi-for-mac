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
    func sendDevToolsMethod(_ method: String, params: String, completion: @escaping Reply) {
        pending.append((method, completion))
    }
    func take(_ method: String = "Runtime.evaluate") -> Reply {
        let next = pending.removeFirst()
        precondition(next.0 == method)
        return next.1
    }
}

@MainActor enum SavePageFormat {
    static var title = ""
    static var count = 0
    static var answer: ((PageExportFormat, URL?) -> Void)!
    static func choose(title: String, over window: NSWindow, completion: @escaping (PageExportFormat, URL?) -> Void) {
        count += 1
        self.title = title
        answer = completion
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
        precondition(SavePageFormat.count == 0)
        PageCommands.savePageAs(host)
        host.commandBrowser = left
        host.commandBrowser = right
        right.take()(pdf, nil)
        precondition(right.pending.isEmpty && SavePageFormat.count == 0)
        PageCommands.savePageAs(host)
        right.navigationStarts += 1
        right.take()(pdf, nil)
        precondition(right.pending.isEmpty)
        print("PASS stale HTML, PDF, same-URL reload, switch away and back, repeated shortcut")

        func choose() {
            PageCommands.savePageAs(host)
            let probe = right.take()
            let count = SavePageFormat.count
            probe(html, nil)
            probe(html, nil)
            precondition(SavePageFormat.title == "Right" && SavePageFormat.count == count + 1)
        }
        choose()
        SavePageFormat.answer(.htmlOnly, nil)
        SavePageFormat.answer(.htmlOnly, file)
        precondition(right.pending.isEmpty && host.messages.isEmpty)
        choose()
        host.commandBrowser = left
        SavePageFormat.answer(.htmlOnly, file)
        precondition(right.pending.isEmpty && left.pending.isEmpty)
        host.commandBrowser = right
        choose()
        SavePageFormat.answer(.htmlOnly, file)
        right.navigationStarts += 1
        right.take()(snapshot, nil)
        precondition(!FileManager.default.fileExists(atPath: file.path))
        choose()
        SavePageFormat.answer(.htmlOnly, file)
        SavePageFormat.answer(.htmlOnly, file)
        let write = right.take()
        write(snapshot, nil)
        write(html, nil)
        let saved = try String(contentsOf: file, encoding: .utf8)
        precondition(saved == "<p>Right</p>" && right.pending.isEmpty && host.messages.count == 1)
        print("PASS cancel, retry, stale sheet and export, duplicate callback suppression, exact HTML bytes")

        choose()
        SavePageFormat.answer(.htmlOnly, file.appendingPathComponent("missing"))
        right.take()(snapshot, nil)
        precondition(host.messages.count == 2 && host.messages[1] != host.messages[0])
        choose()
        SavePageFormat.answer(.singleFile, file)
        right.take("Page.captureSnapshot")(nil, "not available")
        let original = try String(contentsOf: file, encoding: .utf8)
        precondition(original == saved && host.messages[2] == host.messages[1])
        choose()
        SavePageFormat.answer(.singleFile, file)
        right.take("Page.captureSnapshot")(#"{"data":"MIME-Version: 1.0"}"#, nil)
        let archive = try String(contentsOf: file, encoding: .utf8)
        precondition(archive == "MIME-Version: 1.0")
        PageCommands.savePageAs(host)
        right.take()(pdf, nil)
        precondition(right.pending.count == 1)
        right.take()(nil, nil)
        print("PASS destination failure, failed export preserves old bytes, MHTML, PDF dispatch")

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
