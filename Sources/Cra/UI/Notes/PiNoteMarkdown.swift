import AppKit

/// The editable source and exported representation are the same Markdown.
/// Syntax outside this subset is retained in the source and never executed.
enum PiNoteMarkdown {
    enum Tool: String, CaseIterable {
        case heading = "Heading", bold = "Bold", italic = "Italic", code = "Code"
        case bullets = "Bulleted list", numbers = "Numbered list", link = "Link"
        var symbol: String {
            switch self {
            case .heading: return "textformat.size"
            case .bold: return "bold"
            case .italic: return "italic"
            case .code: return "chevron.left.forwardslash.chevron.right"
            case .bullets: return "list.bullet"
            case .numbers: return "list.number"
            case .link: return "link"
            }
        }
        func replacement(for source: String) -> (String, NSRange) {
            let placeholder = source.isEmpty ? "Text" : source
            if self == .numbers || self == .bullets {
                let text = placeholder.components(separatedBy: "\n").enumerated().map {
                    (self == .numbers ? "\($0.offset + 1). " : "- ") + $0.element
                }.joined(separator: "\n")
                return (text, NSRange(location: self == .numbers ? 3 : 2,
                                      length: source.isEmpty ? 4 : 0))
            }
            if self == .link {
                let label = source.isEmpty ? "Link" : source
                let url = "https://example.com"
                return ("[\(label)](\(url))", NSRange(location: label.utf16.count + 3, length: url.utf16.count))
            }
            let mark = self == .heading ? "# " : self == .bold ? "**" : self == .code ? "\u{60}" : "*"
            return (mark + placeholder + (self == .heading ? "" : mark),
                    NSRange(location: mark.utf16.count, length: placeholder.utf16.count))
        }
    }

    static func webLink(_ raw: Any) -> URL? {
        let link = (raw as? URL) ?? (raw as? String).flatMap(URL.init(string:))
        guard let link, ["http", "https"].contains(link.scheme?.lowercased() ?? ""),
              link.host?.isEmpty == false, link.user == nil, link.password == nil else { return nil }
        return link
    }

    static func convertedPaste(_ source: NSAttributedString) -> String {
        var result = ""
        source.enumerateAttributes(in: NSRange(location: 0, length: source.length)) { attributes, range, _ in
            var piece = (source.string as NSString).substring(with: range)
            if let font = attributes[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits
                if traits.contains(.bold) { piece = "**" + piece + "**" }
                if traits.contains(.italic) { piece = "*" + piece + "*" }
            }
            if let raw = attributes[.link], let target = webLink(raw) {
                piece = "[\(piece)](\(target.absoluteString))"
            }
            result += piece.replacingOccurrences(of: "\u{fffc}", with: "[Attachment omitted]")
        }
        return result
    }

    /// Build a text-only preview. Even linked images are never requested.
    static func preview(_ source: String) -> NSAttributedString {
        let result = NSMutableAttributedString(string: "")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                               failurePolicy: .returnPartiallyParsedIfPossible)
        for (index, raw) in source.components(separatedBy: "\n").enumerated() {
            if index > 0 { result.append(NSAttributedString(string: "\n")) }
            var line = raw
            let heading = line.prefix(while: { $0 == "#" }).count
            let isHeading = (1...6).contains(heading) && line.dropFirst(heading).first == " "
            if isHeading { line = String(line.dropFirst(heading + 1)) }
            else if line.hasPrefix("- ") { line = "•  " + line.dropFirst(2) }
            let parsed = (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
            for run in parsed.runs {
                let intent = run.inlinePresentationIntent ?? []
                let size: CGFloat = isHeading ? max(17, 26 - CGFloat(heading) * 2) : 15
                let weight: NSFont.Weight = isHeading || intent.contains(.stronglyEmphasized) ? .bold : .regular
                var font = intent.contains(.code) ? NSFont.monospacedSystemFont(ofSize: size - 1, weight: weight)
                    : NSFont.systemFont(ofSize: size, weight: weight)
                if intent.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
                var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
                if let link = run.link, let target = webLink(link) { attributes[.link] = target }
                result.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
            }
        }
        return result
    }
}

final class PiNoteTextView: NSTextView {
    var pasteNotice: ((String) -> Void)?
    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let data = pasteboard.data(forType: .rtf), data.count < 8 * 1024 * 1024,
           let rich = NSAttributedString(rtf: data, documentAttributes: nil) {
            insertText(PiNoteMarkdown.convertedPaste(rich), replacementRange: selectedRange())
            pasteNotice?("Pasted text, emphasis and web links. Other styling and attachments are omitted.")
        } else if let text = pasteboard.string(forType: .string) {
            insertText(text, replacementRange: selectedRange())
            if pasteboard.types?.contains(.html) == true { pasteNotice?("Pasted text only. HTML styling is omitted.") }
        } else { pasteNotice?("Paste text or Markdown. File attachments are unsupported.") }
    }
}
