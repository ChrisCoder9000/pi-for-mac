import AppKit

/// Open only a fresh inbox URL. Never replay a message link, query or sign-in redirect.
@MainActor enum PiClassicEmail {
    static func inbox(_ raw: String) -> String? {
        guard let url = URLComponents(string: raw), url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "mail.google.com", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { return nil }
        let parts = url.percentEncodedPath.split(separator: "/")
        if parts.count >= 3, parts[0] == "mail", parts[1] == "u",
           parts[2].count <= 5, parts[2].utf8.allSatisfy({ (48...57).contains($0) }) {
            return "https://mail.google.com/mail/u/\(parts[2])/#inbox"
        }
        return "https://mail.google.com/mail/"
    }

    static func open(in parent: MainWindowController?, using app: AppDelegate) {
        guard let parent, !parent.isStandalone, let window = parent.window, window.attachedSheet == nil else { return }
        let source = parent.selectedTabID
        var target = inbox(parent.currentBrowser?.currentURL ?? "")
        if target == nil {
            let profile = source.map { app.store.profileID(item: $0) } ?? parent.focusedSpace.profileID
            let container = source.flatMap { app.store.container(ofItem: $0)?.id }
            let matches = app.store.tabs(under: parent.focusedSpace.favoritesContainerID).compactMap { item -> String? in
                guard app.store.profileID(item: item.id) == profile,
                      app.store.container(ofItem: item.id)?.id == container, let tab = item.tab else { return nil }
                return inbox(tab.savedURL.isEmpty ? tab.url : tab.savedURL)
            }
            if Set(matches).count == 1 { target = matches.first }
        }
        _ = app.openPeek(url: target ?? "https://mail.google.com/mail/", over: parent, fromTab: source)
    }
}
