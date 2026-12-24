import Foundation

/// Chromium's settings page for the site a page is on, which the Site Control Center opens (All Site Settings in its
/// "…" menu, "More" on its Settings header). Arc opens it in a Peek over the page, not a tab of its own (#1815).
public enum SiteSettingsPage {
    /// It opens in a Peek.
    public static let opensInPeek = true

    /// Whether it opens in a Peek when the Site Control Center it came from is a Peek's (`fromPeek`) or a tab's. From a
    /// Peek it opens in a new tab: a Peek in its place would close the Peek the person was reading, and the Peek waits on
    /// its tab while the settings are in front (#1815).
    public static func opensInPeek(fromPeek: Bool) -> Bool { opensInPeek && !fromPeek }

    /// Settings are scoped to the origin, including a non-default port.
    public static func url(for pageURL: String) -> String? {
        guard let u = URL(string: pageURL), let host = u.host, !host.isEmpty else { return nil }
        let scheme = u.scheme?.lowercased() ?? "https"
        // Foundation can return the bare IPv6 address. Keep the port outside its brackets.
        let authority = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        var origin = "\(scheme)://\(authority)"
        let defaults = ["http": 80, "https": 443, "ws": 80, "wss": 443, "ftp": 21]
        if let port = u.port, port != defaults[scheme] {
            guard (0...65535).contains(port) else { return nil }
            origin += ":\(port)"
        }
        return "chrome://settings/content/siteDetails?site=" + (origin.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? origin)
    }
}
