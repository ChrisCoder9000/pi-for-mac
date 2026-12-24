import Foundation

// The controller and save action come straight from PiQuote.swift.
// Substitute inert windows and a selection callback, never system services.
enum Mask { case titled }
enum Backing { case buffered }
struct PiQuoteView {
    let quote: PiQuote
    let close: () -> Void
}
struct NSHostingView { let rootView: PiQuoteView }
final class NSPanel {
    init(contentRect: NSRect, styleMask: [Mask], backing: Backing, defer: Bool) {}
    var title = ""
    var contentView: NSHostingView?
}
final class TestWindow {
    var attachedSheet: NSPanel?
    func beginSheet(_ sheet: NSPanel) { precondition(attachedSheet == nil); attachedSheet = sheet }
    func endSheet(_ sheet: NSPanel) { precondition(sheet === attachedSheet); attachedSheet = nil }
}
@MainActor final class MainWindowController {
    struct Page { let url: String }
    var commandPage: Page?
    var window: TestWindow? = TestWindow()
    var read: ((String?) -> Void)?
    var rejected = 0
    func readPageSelection(_ done: @escaping (String?) -> Void) { precondition(read == nil); read = done }
    func supply(_ text: String?) { let done = read!; read = nil; done(text) }
    func showCommandToast(_ message: String, action: (() -> Void)?) { rejected += 1 }
}

@main @MainActor enum OfflineQuoteChecks {
    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let source = "https://example.test/a?lang=ja&utm_source=test&n=2#second"
        let selection = try String(contentsOf: directory.appendingPathComponent("selection.txt"), encoding: .utf8)
        let path = directory.appendingPathComponent("snapshot.html")
        let browser = MainWindowController()
        let window = browser.window!
        browser.commandPage = .init(url: source)
        browser.presentPiQuote()
        browser.commandPage = .init(url: "https://other.test/")
        browser.supply(selection)
        precondition(window.attachedSheet == nil, "navigation discarded the selection")
        browser.commandPage = .init(url: source)
        browser.presentPiQuote()
        browser.supply(nil)
        precondition(window.attachedSheet == nil)
        browser.presentPiQuote()
        browser.supply(" ")
        precondition(browser.rejected == 1 && window.attachedSheet == nil)
        for attempt in 1...2 {
            browser.presentPiQuote()
            browser.supply(selection)
            let preview = window.attachedSheet!.contentView!.rootView
            precondition(preview.quote.text.utf8.elementsEqual(selection.utf8) && preview.quote.page == source)
            browser.presentPiQuote()
            precondition(browser.read == nil, "one sheet at a time")
            if attempt == 1 {
                preview.close()
                precondition(!FileManager.default.fileExists(atPath: path.path))
            } else {
                precondition(preview.quote.plain == "“" + selection + "”\n" + preview.quote.jump + "\n" + source)
                try saveHTML(preview.quote, to: path, close: preview.close)
            }
            precondition(window.attachedSheet == nil)
        }
        print("PASS B33 — stale selection, missing or blank text, one preview, cancel, retry and explicit local save")
    }
}
