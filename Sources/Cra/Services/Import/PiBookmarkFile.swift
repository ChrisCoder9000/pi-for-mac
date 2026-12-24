import Foundation

/// A portable Arc export contains only links and headings. Keep even the mixed "Favorites"
/// heading as a folder, isolated from other Spaces' profile-wide Favorites.
enum PiBookmarkFile {
    private static let invalid = ImportError.unreadableSpacesAndTabs("Bookmark export")

    static func plan(_ data: Data, isHTML: Bool) throws -> ImportPlan {
        guard data.count <= 100 * 1024 * 1024,
              var text = String(data: data, encoding: .utf8) ?? (isHTML ? String(data: data, encoding: .isoLatin1) : nil),
              !text.contains("\0") else { throw invalid }
        if text.first == "\u{FEFF}" { text.removeFirst() }
        var tree = Tree(plan: ImportPlan(source: isHTML ? "Bookmarks HTML" : "Arc Markdown"))
        if isHTML { try html(text, into: &tree) } else { try markdown(text, into: &tree) }
        tree.close(to: 0)
        guard !tree.plan.spaces.isEmpty, tree.plan.tabCount > 0 else { throw invalid }
        return tree.plan
    }

    private struct Tree {
        var plan: ImportPlan
        var stack: [ImportedItem] = []
        var count = 0

        mutating func space(_ name: String) throws {
            close(to: 0)
            guard plan.spaces.count < 4096 else { throw invalid }
            plan.spaces.append(ImportedSpace(title: name, emoji: ""))
        }

        mutating func folder(_ name: String) throws {
            count += 1
            guard stack.count < 32, !plan.spaces.isEmpty, count <= 200_000 else { throw invalid }
            let title = name.isEmpty ? "Untitled Folder" : name
            stack.append(ImportedItem(customTitle: title, pageTitle: title, isFolder: true))
        }

        mutating func append(_ item: ImportedItem) {
            if stack.isEmpty { plan.spaces[plan.spaces.count - 1].pinned.append(item) }
            else { stack[stack.count - 1].children.append(item) }
        }

        mutating func close(to level: Int) {
            while stack.count > level {
                let folder = stack.removeLast()
                append(folder)
            }
        }

        mutating func link(_ address: String, title: String = "") throws {
            count += 1
            guard !plan.spaces.isEmpty, count <= 200_000 else { throw invalid }
            let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
            guard raw.rangeOfCharacter(from: .controlCharacters) == nil, !raw.contains("\\"),
                  let parts = URLComponents(string: raw), let scheme = parts.scheme?.lowercased(),
                  ["http", "https"].contains(scheme), let host = parts.host, !host.isEmpty,
                  parts.user == nil, parts.password == nil, !host.contains("@"),
                  parts.url?.host?.isEmpty == false else {
                // Skipped text may itself contain credentials. Never carry it into previews or reports.
                plan.spaces[plan.spaces.count - 1].skipped.append(ImportSkip(title: "Unsupported address", url: "", reason: .notAWebPage))
                return
            }
            append(ImportedItem(customTitle: title.isEmpty ? nil : title, pageTitle: title.isEmpty ? host : title, url: raw))
        }
    }

    private static func markdown(_ text: String, into tree: inout Tree) throws {
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("- ") {
                try tree.link(String(line.dropFirst(2)))
            } else {
                let level = line.prefix(while: { $0 == "#" }).count
                let rest = line.dropFirst(level)
                guard level > 0, rest.first == " ", level <= tree.stack.count + 2 else { throw invalid }
                let name = rest.trimmingCharacters(in: .whitespaces)
                if level == 1 { try tree.space(name) }
                else {
                    tree.close(to: level - 2)
                    try tree.folder(name)
                }
            }
        }
    }

    /// Parse only the Netscape bookmark vocabulary. No document renderer, URL resolution,
    /// DTD expansion, external resources, scripts, favicon attributes or live folder actions.
    private static func html(_ text: String, into tree: inout Tree) throws {
        let tokens = try NSRegularExpression(
            pattern: #"<!--.*?(?:-->|\z)|<(script|style|template)\b[^>]*>.*?(?:</\1\s*>|\z)|<(h3|a)\b((?:[^>"']|"[^"]*"|'[^']*')*)>(.*?)</\2\s*>|<(/?)dl\b[^>]*>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators])
        let attrs = try NSRegularExpression(pattern: #"(?:^|\s)href\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>]+))"#, options: [.caseInsensitive])
        let entities = try NSRegularExpression(pattern: #"&(#(?:[xX][0-9a-fA-F]{1,6}|[0-9]{1,7})|amp|lt|gt|quot|apos|nbsp);"#)
        func decode(_ source: String) -> String {
            let input = source as NSString
            let names = ["amp":"&", "lt":"<", "gt":">", "quot":"\"", "apos":"'", "nbsp":" "]
            var out = "", start = 0
            entities.enumerateMatches(in: source, range: NSRange(location: 0, length: input.length)) { match, _, _ in
                guard let m = match else { return }
                let code = input.substring(with: m.range(at: 1))
                let hex = code.lowercased().hasPrefix("#x")
                let value = names[code] ?? UInt32(code.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10).flatMap(Unicode.Scalar.init).map(String.init)
                guard let value else { return }
                out += input.substring(with: NSRange(location: start, length: m.range.location - start)) + value
                start = NSMaxRange(m.range)
            }
            return out + input.substring(from: start)
        }
        let input = text as NSString
        var offset = 0, depth = 0
        var pending: String?
        try tree.space("Bookmarks")
        while offset < input.length, let m = tokens.firstMatch(in: text, range: NSRange(location: offset, length: input.length - offset)) {
            offset = NSMaxRange(m.range)
            if m.range(at: 5).location != NSNotFound {
                if m.range(at: 5).length == 0 {
                    if depth > 0 { try tree.folder(pending ?? "Untitled Folder") }
                    depth += 1
                } else if depth > 0 {
                    depth -= 1
                    tree.close(to: max(0, depth - 1))
                }
                pending = nil
            } else if depth > 0, m.range(at: 2).location != NSNotFound {
                let title = decode(input.substring(with: m.range(at: 4)).replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if input.substring(with: m.range(at: 2)).lowercased() == "h3" {
                    pending = title
                } else {
                    let attributes = input.substring(with: m.range(at: 3))
                    let bound = NSRange(location: 0, length: (attributes as NSString).length)
                    let match = attrs.firstMatch(in: attributes, range: bound)
                    let href = (1...3).compactMap { match?.range(at: $0) }.first { $0.location != NSNotFound }
                    let address = href.map { decode((attributes as NSString).substring(with: $0)) } ?? ""
                    try tree.link(address, title: title)
                }
            }
        }
    }
}
