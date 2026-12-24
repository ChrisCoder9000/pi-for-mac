import AppKit

/// ⌥⌘ on a sidebar tab is distinct from ⌘ selection, ⌥ splitting and page link preferences.
/// Called on release, after drag handling and before an away-from-home favicon can reset a pin.
enum PiSidebarClick {
    enum Destination: Equatable { case littleWindow, privatePeek, unavailable }

    static func consume(modifiers: NSEvent.ModifierFlags, clickCount: Int, open: () -> Void) -> Bool {
        guard modifiers.intersection([.command, .control, .option, .shift]) == [.command, .option] else { return false }
        // Consume a double click's second release without renaming or opening another window.
        if clickCount == 1 { open() }
        return true
    }

    static func destination(for url: String, incognito: Bool) -> Destination {
        guard !url.isEmpty, url != "about:blank" else { return .unavailable }
        if incognito {
            // Standalone Little Windows use the normal profile. A Peek inherits its parent's
            // private session. Never send unsupported private pages to the normal browser.
            guard IncognitoPages.allows(url), let parts = URLComponents(string: url),
                  ["http", "https"].contains(parts.scheme?.lowercased() ?? ""), parts.host?.isEmpty == false
            else { return .unavailable }
            return .privatePeek
        }
        return .littleWindow
    }
}
