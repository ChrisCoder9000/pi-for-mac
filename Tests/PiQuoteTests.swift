import AppKit
import Foundation

// Compile the entire production file, including its sheet, without instantiating
// the application, opening a page, or touching the system clipboard.
@MainActor final class MainWindowController {
    struct Page { let url: String }
    var commandPage: Page? { nil }
    var window: NSWindow? { nil }
    func readPageSelection(_ done: @escaping (String?) -> Void) { fatalError("no live browser in formatter tests") }
    func showCommandToast(_ message: String, action: (() -> Void)?) { fatalError("no live window in formatter tests") }
}

@main private enum PiQuoteTests {
    private static var checks = 0

    static func check(_ ok: Bool, _ why: String, line: Int = #line) {
        guard ok else {
            FileHandle.standardError.write(Data("FAIL at line \(line) — \(why)\n".utf8))
            exit(1)
        }
        checks += 1
    }

    static func main() throws {
        let page = "https://example.test/article?id=9&utm_source=fixture&lang=en#section"
        let sensitive = PiQuote("Anonymous quote", url: "https://example.test/a%2Fb?secret=hidden#privatePart")!
        let cleaned = sensitive.reviewed(includeDetails: false)!
        check(sensitive.hasDetails && !cleaned.hasDetails && cleaned.page == "https://example.test/a%2Fb", "only query and fragment removed")
        check(!cleaned.html.contains("hidden") && !cleaned.plain.contains("privatePart") && !cleaned.jump.contains("secret"), "removed from all output")
        check(sensitive.reviewed(includeDetails: true)?.page == sensitive.page, "can opt into original link")
        let short = PiQuote("Hello, world!", url: page)
        let jump = "https://example.test/article?id=9&lang=en#:~:text=Hello%2C%20world%21"
        check(short?.jump == jump, "the jump replaces an old fragment and removes tracking parameters")
        check(short?.page == page, "the unmodified page is available as a fallback")
        check(short?.plain == "“Hello, world!”\n" + jump + "\n" + page, "the plain formatter emits both links in order")
        guard let html = short?.html else { fatalError("no HTML") }
        let sourceEscaped = "https://example.test/article?id=9&amp;utm_source=fixture&amp;lang=en#section"
        check(html.contains("<a rel=\"noreferrer\" href=\"\(sourceEscaped)\">\(sourceEscaped)</a>"), "the fallback link and visible address are escaped")
        check(html.contains("href=\"https://example.test/article?id=9&amp;lang=en#:~:text=Hello%2C%20world%21\""), "the HTML jump escapes ampersands")
        check(html.components(separatedBy: "<a rel=\"noreferrer\"").count == 3, "both links suppress referrer disclosure")
        check(html.contains("default-src 'none'") && html.contains("base-uri 'none'") && !html.contains("<script") && !html.contains("<img"),
              "a self-contained snapshot neither loads remote resources nor honors a base URL")
        let path = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("quote.html")
        try Data(html.utf8).write(to: path, options: .atomic)
        let saved = try String(contentsOf: path, encoding: .utf8)
        check(saved == html && html.contains("<meta charset=\"utf-8\">"), "UTF-8 HTML round-trip")

        let mixed = "  Café\tπ\r\n東京\n\n😀  e\u{301}  "
        let unicode = PiQuote(mixed, url: "http://example.test/")
        check(unicode?.text.utf8.elementsEqual(mixed.utf8) == true, "retain combining marks and line breaks byte for byte")
        check(unicode?.plain.hasPrefix("“" + mixed + "”\n") == true, "plain selection preserves whitespace")
        check(unicode?.html.contains("<blockquote>" + mixed + "</blockquote>") == true &&
              unicode?.html.contains("white-space:pre-wrap") == true, "HTML preserves selected lines")
        let encoded = unicode?.jump.components(separatedBy: "#:~:text=").last
        check(encoded?.removingPercentEncoding == "Café π 東京 😀 e\u{301}", "only the highlight directive collapses whitespace")
        check(encoded?.contains("%F0%9F%98%80") == true && encoded?.contains("%0A") == false, "UTF-8 fragments encode emoji without newline characters")

        let escaped = PiQuote("</blockquote><b>A & \"B\"</b>", url: "https://example.test/")
        check(escaped?.html.contains("<blockquote>&lt;/blockquote&gt;&lt;b&gt;A &amp; &quot;B&quot;&lt;/b&gt;</blockquote>") == true,
              "markup, angle brackets, ampersands and quotes in a selection are inert")
        check(escaped?.html.contains("<b>") == false, "selected text never becomes an HTML element")
        check(escaped?.plain.hasPrefix("“</blockquote><b>A & \"B\"</b>”") == true, "plain output is not HTML-encoded")
        let syntax = PiQuote("a-b,c&d #e", url: "https://example.test/path#:~:text=previous")
        check(syntax?.jump == "https://example.test/path#:~:text=a%2Db%2Cc%26d%20%23e", "directive punctuation cannot split the fragment")
        let ten = "one two three four five six seven eight nine ten"
        check(PiQuote(ten, url: page)?.jump.hasSuffix("one%20two%20three%20four%20five%20six%20seven%20eight%20nine%20ten") == true,
              "ten words still use one exact text fragment")
        let eleven = ten + " eleven"
        let long = PiQuote(eleven, url: page)
        check(long?.jump.hasSuffix("one%20two%20three%20four%20five,seven%20eight%20nine%20ten%20eleven") == true,
              "eleven words use first and last five words")
        check(long?.plain.contains(eleven) == true && long?.html.contains(eleven) == true,
              "abbreviating the highlight never abbreviates the displayed quotation")
        let boundary = String(repeating: "😀", count: 25_000)
        check(PiQuote(boundary, url: page)?.text == boundary, "100,000 UTF-8 bytes are accepted")
        check(PiQuote(boundary + "a", url: page) == nil, "one extra byte exceeds the limit")
        check(PiQuote(String(repeating: "a", count: 100_001), url: page) == nil, "oversize ASCII text is rejected")
        for empty in ["", "  ", "\n\r\t", "\u{00a0}\u{2003}"] {
            check(PiQuote(empty, url: page) == nil, "blank selections are rejected")
        }
        for bad in ["", "relative/path", "example.test", "file:///tmp/page", "data:text/plain,abc", "about:blank",
                    "mailto:example@example.test", "https:///page", "https://user@example.test/", "http://test:value@example.test/",
                    "https://invalid host.test/"] {
            check(PiQuote("Excerpt", url: bad) == nil, "invalid, internal or user-info-bearing URL was accepted")
        }
        print("PASS — \(checks) production PiQuote formatter checks")
    }
}
