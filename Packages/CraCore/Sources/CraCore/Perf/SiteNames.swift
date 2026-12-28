import Foundation

/// Settings ▸ Performance ▸ "Hide site names": every site Cra saw this session becomes `site-1`,
/// `site-2`… in every file of Help ▸ Export Diagnostics (GitHub #91). The same site gets the
/// same name in every file of one export, so a report can still say "site-3 crashed twice".
/// Not a hash: the list of domains is public, and a hash of one is found by looking it up.
public struct SiteNames {
    private var known: Set<String> = []
    private var aliases: [String: String] = [:]

    /// `hosts` are the sites to hide (from tabs, history and Cra's log). Hosts inside a web
    /// address in the text are hidden as well, known or not.
    public init(hosts: some Sequence<String>) {
        for h in hosts { if let k = Self.key(h) { known.insert(k) } }
    }

    /// A site's name in this export: the same for `www.example.com`, `example.com` and `EXAMPLE.COM`.
    public mutating func alias(_ host: String) -> String {
        guard let k = Self.key(host) else { return host }
        if let a = aliases[k] { return a }
        let a = "site-\(aliases.count + 1)"
        aliases[k] = a
        return a
    }

    /// Keep a bracketed IPv6 address or a Unicode hostname in one token.
    /// Splitting on non-ASCII bytes could leave part of a name in a report.
    private static let tokens = try! NSRegularExpression(
        pattern: #"(?i)(\b(?:https?|wss?|ftp)://)?(\[(?=[a-f0-9.]*:)[a-f0-9:.]+(?:%[\w.-]+)?\]|[\p{L}\p{N}\p{M}._-]+)"#)

    /// Replace known hosts and all web address hosts. Leave the address's
    /// scheme, port and surrounding punctuation in place.
    public mutating func apply(_ text: String) -> String {
        let source = text as NSString
        let full = NSRange(location: 0, length: source.length)
        // Stream large log files without retaining a match for every word.
        var names = self, out = "", start = 0
        Self.tokens.enumerateMatches(in: text, range: full) { match, _, _ in
            guard let match else { return }
            var range = match.range(at: 2)
            while range.length > 0, [45, 46].contains(source.character(at: range.location)) {
                range.location += 1
                range.length -= 1
            }
            while range.length > 0, [45, 46].contains(source.character(at: NSMaxRange(range) - 1)) {
                range.length -= 1
            }
            guard range.length > 0 else { return }
            let host = source.substring(with: range)
            guard match.range(at: 1).location != NSNotFound || names.known.contains(Self.key(host) ?? "") else { return }
            out += source.substring(with: NSRange(location: start, length: range.location - start))
            out += names.alias(host)
            start = NSMaxRange(range)
        }
        self = names
        out += source.substring(from: start)
        return out
    }

    /// The comparison key: lower case, without a leading `www.` or a trailing dot. Nil for what
    /// can't be a host Cra logged (empty, or Cra's own placeholders like "(no page)").
    public static func key(_ host: String) -> String? {
        var h = host.lowercased()
        while h.hasSuffix(".") { h.removeLast() }
        if h.hasPrefix("www.") { h.removeFirst(4) }
        guard !h.isEmpty else { return nil }
        if h.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 46 || $0 == 45 || $0 == 95 }) { return h }
        guard let match = tokens.firstMatch(in: h, range: NSRange(h.startIndex..., in: h)),
              match.range(at: 2).length == h.utf16.count else { return nil }
        // Chromium can log the ASCII form of a Unicode display name.
        if !h.utf8.allSatisfy({ $0 < 128 }) { return URL(string: "https://\(h)")?.host ?? h }
        return h
    }

    /// Hosts that name a site: http(s), ws(s) and ftp addresses. Cra's own pages, Chrome's,
    /// extensions and files are not sites.
    public static func siteHost(of url: String) -> String? {
        guard let u = URL(string: url), let scheme = u.scheme?.lowercased(),
              ["http", "https", "ws", "wss", "ftp"].contains(scheme), let host = u.host, !host.isEmpty else { return nil }
        return host
    }
}
