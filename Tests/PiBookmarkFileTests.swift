import Foundation

@main enum PiBookmarkFileTests {
    static func main() throws {
        func read(_ text: String, _ html: Bool = false) throws -> ImportPlan {
            try PiBookmarkFile.plan(Data(text.utf8), isHTML: html)
        }
        let md = """
        # Work
        ## Favorites
        - https://example.test/one
        - https://example.test/one
        ## Reading
        ### Books
        - http://example.test/two
        - file:///bad
        - https://user:pass@example.test/
        # Home
        ## Favorites
        - https://home.test/
        """
        let plan = try read("\u{FEFF}" + md.replacingOccurrences(of: "\n", with: "\r\n"))
        precondition(plan.spaces.map(\.title) == ["Work", "Home"] && plan.tabCount == 4 && plan.folderCount == 4)
        let first = plan.spaces[0]
        precondition(first.favorites.isEmpty && first.today.isEmpty && first.pinned[0].children.count == 2)
        precondition(first.pinned[1].children[0].children[0].url == "http://example.test/two")
        precondition(first.skipped.count == 2 && first.skipped.allSatisfy { $0.url.isEmpty })
        let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <H1>Bookmarks</H1>
        <DL><p><DT><H3>Work &amp; 🐝</H3>
        <DL><p>
        <DT><A HREF='https://a.example/?one&amp;two' ICON="https://unused.test/">Title &#x1F44D;</A>
        <DT><H3>More</H3>
        <DL><DT><A href="http://b.example/">Next</A></DL>
        </DL>
        <DT><a href=https://z.example/>Last</a>
        <DT><A HREF="javascript:void(0)">Ignored</A>
        <DT><A HREF="https://name&#64;example.test/">No credentials</A>
        <script><a href="https://never.test/">Never</a></script>
        <!-- <a href="https://never.test/">Never</a> -->
        </DL>
        """
        let result = try read(html, true)
        precondition(result.spaces.count == 1 && result.tabCount == 3 && result.folderCount == 2)
        let folder = result.spaces[0].pinned[0]
        precondition(folder.pageTitle == "Work & 🐝" && folder.children[0].pageTitle == "Title 👍")
        precondition(folder.children[0].url == "https://a.example/?one&two" && folder.children[0].faviconPath == nil)
        precondition(folder.children[1].children[0].url == "http://b.example/")
        precondition(result.spaces[0].pinned[1].pageTitle == "Last" && result.spaces[0].skipped.count == 2)
        for text in ["", "not a bookmark", "# Title\n- chrome://settings", "# Work\n### Orphan\n- https://a.example/",
                     "# Bad\n- https://john@example.test/", "# No host\n- https:///unsafe"] {
            precondition((try? read(text)) == nil)
        }
        precondition((try? read("<a href='https://outside.test/'>Not a list</a>", true)) == nil)
        let tile = ImportedItem(pageTitle: "Favorite", url: "https://example.test/tile")
        let today = ImportedItem(pageTitle: "Open", url: "https://example.test/open")
        var full = plan
        full.spaces[0].favorites = [tile]
        full.spaces[0].favoritesList = "shared"
        full.spaces[0].today = [today]
        full.spaces[0].emoji = "🍎"
        full.spaces[0].symbol = "star"
        full.spaces[0].profile = ImportedProfile(folder: "Profile 1", name: "One")
        full.favorites = [today]
        full.settings = ImportedSettings(sidebarWidth: 201, showToolbar: true, defaultLinkDestination: .mostRecentSpace,
                                         siteProfiles: [ImportedSiteProfile(site: "example.test", folder: "Default")])
        full.archive = [ImportedArchiveEntry(pageTitle: "Closed", url: "https://example.test/closed", archivedAt: Date(), reason: .auto)]
        full.commandBarPicks = [.init(query: "a", url: "https://example.test", selectedAt: nil, kind: .tab)]
        for flags in 0..<256 {
            func on(_ bit: Int) -> Bool { flags & (1 << bit) != 0 }
            let choices = PiImportChoices(favorites: on(0), pins: on(1), today: on(2), appearance: on(3),
                                        archive: on(4), preferences: on(5), routing: on(6), ranking: on(7))
            let output = choices.filter(full, spaces: [-1, 0, 7])
            precondition(output.spaces.count == 1)
            let one = output.spaces[0]
            precondition(one.profile?.name == "One" && !one.favorites.isEmpty == on(0))
            precondition((one.favoritesList != nil) == on(0) && !output.favorites.isEmpty == on(0))
            precondition(!one.pinned.isEmpty == on(1) && !one.today.isEmpty == on(2))
            precondition(!one.emoji.isEmpty == on(3) && (one.symbol != nil) == on(3))
            precondition(!output.archive.isEmpty == on(4) && output.hasPreferences == on(5))
            precondition(output.hasRouting == on(6) && !output.commandBarPicks.isEmpty == on(7))
        }
        var pick = PiImportChoices()
        pick.setAll(false)
        let empty = pick.filter(full, spaces: [])
        precondition(empty.tabCount == 0 && empty.settings.isEmpty && empty.archive.isEmpty && !pick.history)
        pick.setAll(true)
        let all = pick.filter(full, spaces: [0, 1])
        precondition(all.tabCount == full.tabCount && all.folderCount == full.folderCount && pick.history)
        full.spaces[1].profile = ImportedProfile(folder: "Profile 2", name: "Two")
        full.spaces[1].favorites = [tile]
        full.spaces[1].favoritesList = "shared"
        full.spaces[1].skipped = [.init(title: "unavailable", url: "about:config", reason: .notAWebPage)]
        let known: Set<String> = ["https://example.test/closed"]
        let inventory = PiImportInventory(plan: full, knownArchive: known)
        precondition(inventory.shared == 1 && inventory.unsupported == 3 && inventory.existingArchive == 1)
        precondition(inventory.entries.count == full.tabCount + 4 && full.report(includeArchive: true)[.favorites].copied == 2)
        let one = pick.filter(full, spaces: [0])
        let firstInventory = PiImportInventory(plan: one, knownArchive: [])
        precondition(firstInventory.shared == 0 && firstInventory.unsupported == 2 && firstInventory.existingArchive == 0)
        precondition(firstInventory.entries.count == one.tabCount + 3)
        pick.favorites = false
        let neither = PiImportInventory(plan: pick.filter(full, spaces: [0, 1]), knownArchive: [])
        precondition(neither.shared == 0 && neither.entries.count == inventory.entries.count - 3)
        print("PASS two-profile inventory, duplicate Favorites, unsupported item, existing archive, Space and category removal")
        print("PASS 256 combinations, Select All and Clear All, nested Favorites, separate settings, stable source and invalid indexes")
        print("Pi portable bookmarks passed Markdown and HTML hierarchy, duplicates, URL eligibility, inert input and invalid sources")
    }
}
