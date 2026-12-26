import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A snapshot contains only the selection and links. Loading it needs no network.
struct PiQuote {
    let text: String
    let page: String
    let jump: String

    init?(_ text: String, url: String) {
        guard let source = URLComponents(string: url), ["https", "http"].contains(source.scheme?.lowercased() ?? ""),
              source.host?.isEmpty == false, source.user == nil, source.password == nil, text.utf8.count <= 100_000,
              let quote = CleanURL.quote(text, url: url), let link = quote.split(separator: "\n").last else { return nil }
        self.text = text
        self.page = url
        self.jump = String(link)
    }
    var hasDetails: Bool {
        guard let url = URLComponents(string: page) else { return true }
        return url.percentEncodedQuery != nil || url.percentEncodedFragment != nil
    }
    /// Recompute both addresses. A highlight link can contain the same query as its source.
    func reviewed(includeDetails: Bool) -> Self? {
        guard !includeDetails, hasDetails else { return self }
        guard var url = URLComponents(string: page) else { return nil }
        url.percentEncodedQuery = nil
        url.percentEncodedFragment = nil
        guard let clean = url.string else { return nil }
        return Self(text, url: clean)
    }
    var plain: String { "“\(text)”\n\(jump)\n\(page)" }
    var html: String {
        func escape(_ value: String) -> String {
            value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        return """
        <!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'">
        <title>Pi • Quote</title><style>body{color-scheme:light dark;margin:10vh auto;max-width:42rem;padding:2rem;
        font:16px system-ui;overflow-wrap:anywhere}blockquote{margin:2rem 0;font:1.75rem/1.48 Georgia,serif;white-space:pre-wrap}
        small{font:bold 2rem Georgia}a{display:block;color:inherit;margin-top:1rem}</style>
        <small>π</small><blockquote>\(escape(text))</blockquote>
        <a rel="noreferrer" href="\(escape(jump))">Find the quote on the page</a>
        <a rel="noreferrer" href="\(escape(page))">\(escape(page))</a></html>
        """
    }
}

@MainActor
extension MainWindowController {
    func presentPiQuote() {
        guard let page = commandPage, let window, window.attachedSheet == nil else { return }
        readPageSelection { [weak self, weak window] text in
            guard let self, let text, let window, self.commandPage?.url == page.url, window.attachedSheet == nil else { return }
            guard let quote = PiQuote(text, url: page.url) else {
                self.showCommandToast("Select a shorter passage on a web page to share.", action: nil)
                return
            }
            let sheet = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 540, height: 470),
                                styleMask: [.titled], backing: .buffered, defer: false)
            sheet.title = "Share Selected Quote"
            sheet.contentView = NSHostingView(rootView: PiQuoteView(quote: quote) { [weak window, weak sheet] in
                if let sheet { window?.endSheet(sheet) }
            })
            window.beginSheet(sheet)
        }
    }
}

private struct PiQuoteView: View {
    let quote: PiQuote
    let close: () -> Void
    @State var failed = false
    @State private var includeDetails = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView {
                Text(quote.text).font(.system(size: 19, design: .serif)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }.background(.background, in: RoundedRectangle(cornerRadius: 12))
            if quote.hasDetails {
                Toggle("Include the original query and fragment", isOn: $includeDetails)
                Text("These can reveal search terms or private access links. Removing them may change the destination.")
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary).font(.caption)
            }
            let reviewed = quote.reviewed(includeDetails: includeDetails)
            ScrollView {
                if let reviewed {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: reviewed.page)
                        Text(verbatim: reviewed.jump)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("Pi could not prepare these links.")
                }
            }.font(.callout).textSelection(.enabled).frame(height: 76)
            Text("Anyone with a copy can read this quote and both links. Review the text and addresses before sharing.")
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary).font(.caption)
            HStack {
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Spacer()
                if let quote = reviewed {
                    Button("Save HTML…") {
                        let panel = NSSavePanel()
                        panel.allowedContentTypes = [.html]
                        panel.nameFieldStringValue = "Pi Quote.html"
                        guard panel.runModal() == .OK, let url = panel.url else { return }
                        do { try Data(quote.html.utf8).write(to: url, options: .atomic); close() }
                        catch { failed = true }
                    }
                    PiReviewedShareButton(title: "Share…", item: .text(quote.plain))
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(quote.plain, forType: .string)
                        close()
                    }.keyboardShortcut(.defaultAction)
                }
            }
        }.padding(24).frame(width: 540, height: 470)
        .alert("Pi couldn’t save this quote.", isPresented: $failed) { Button("OK") {} }
    }
}
