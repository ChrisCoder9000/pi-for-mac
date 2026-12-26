import Foundation

/// Pi names Chromium pages in the address bar. Only a user-entered address is
/// translated for navigation. This never dispatches an app command or registers
/// an external URL handler.
public enum ChromePageAddress {
    public static let chromePrefix = "chrome://"
    public static let piPrefix = "pi://"
    public static let craPrefix = "cra://"
    public static let arcPrefix = "arc://"

    public static func display(_ url: String) -> String {
        guard url.lowercased().hasPrefix(chromePrefix) else { return IDNDisplay.url(url) }
        return piPrefix + url.dropFirst(chromePrefix.count)
    }

    /// Keep old Cra and imported Arc addresses working. Leave the path, query
    /// and fragment intact, including case-sensitive and escaped characters.
    public static func typed(_ text: String) -> String {
        let lower = text.lowercased()
        for prefix in [piPrefix, craPrefix, arcPrefix] where lower.hasPrefix(prefix) {
            return chromePrefix + text.dropFirst(prefix.count)
        }
        return text
    }

    /// Suggestions compare against displayed addresses, including partial hosts.
    public static func query(_ q: String) -> String {
        let lower = q.lowercased()
        for prefix in [chromePrefix, craPrefix, arcPrefix] where lower.hasPrefix(prefix) {
            return piPrefix + q.dropFirst(prefix.count)
        }
        return q
    }
}
