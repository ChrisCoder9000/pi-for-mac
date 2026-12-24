import AppKit
import CraCore

@main @MainActor private enum PiPortableTest {
    typealias H = PiSidebarHistory

    /// A page is identified by its category, folder ancestry, index in this
    /// depth-first traversal and address. Repeated addresses stay observable.
    static func rows(_ store: SidebarStore, _ space: Space) -> [String] {
        func walk(_ parent: UUID, _ prefix: String) -> [String] {
            store.children(of: parent).flatMap { item -> [String] in
                if let tab = item.tab {
                    precondition(tab.url.hasPrefix("https://example.com/"))
                    return [prefix + "|" + String(tab.url.dropFirst("https://example.com/".count))]
                }
                precondition(item.isFolder)
                return walk(item.id, prefix + "/" + item.displayTitle)
            }
        }
        return walk(space.favoritesContainerID, "F") + walk(space.pinnedContainerID, "P") +
               walk(space.todayContainerID, "T")
    }

    static func main() throws {
        let args = CommandLine.arguments
        let root = URL(fileURLWithPath: args[1])
        let mode = args[2]
        let destination = root.deletingLastPathComponent().appendingPathComponent(mode, isDirectory: true)
        guard root.path.contains("/pi-portable-"), root.lastPathComponent == "fixture",
              AppPaths.supportDir.resolvingSymlinksInPath().path == destination.resolvingSymlinksInPath().path
        else { exit(3) }
        func file(_ ext: String) -> URL { root.appendingPathComponent("sample." + ext) }
        func fresh() -> SidebarStore { AppComposition(clock: ManualScheduler()).store }
        let store = fresh()
        let original = store.orderedSpaces.first!.id
        let json = ["F|mail", "F|calendar", "P|today/1", "P/Reading|news", "P/Reading/Reviews|blog",
                    "T|today/1", "T|today/2", "T|today/3"]
        if mode == "export" {
            let plan = try SidebarSnapshot.read(file("json"))
            let result = store.apply(plan, includeArchive: false, includeSettings: false)
            precondition(result.spaceIDs.count == 1)
            store.deleteSpace(original)
            precondition(store.orderedSpaces.count == 1)
            let space = store.orderedSpaces[0]
            precondition(rows(store, space) == json, "unexpected JSON fixture \(rows(store,space))")
            try ArcDataExport.markdown(store.document).write(to: file("md"), atomically: true, encoding: .utf8)
            try SidebarExport.bookmarksHTML(store).write(to: file("html"), atomically: true, encoding: .utf8)
            print("PASS  Arc JSON fixture exported through the production Markdown and HTML writers")
            return
        }
        let expected: [String]
        let folderCount: Int
        let notice = previewNotice(file(mode))
        switch mode {
        case "json":
            expected = json
            folderCount = 2
        case "md":
            expected = ["mail","calendar","today/1","today/1","today/2","today/3"].map { "P/Favorites|" + $0 } +
                       ["P/Reading|news", "P/Reading/Reviews|blog"]
            folderCount = 3
            precondition(["favorites","pins","themes","archive","easels"].allSatisfy { notice.localizedCaseInsensitiveContains($0) })
        case "html":
            expected = ["P/🏠 Home/Favorites|mail", "P/🏠 Home/Favorites|calendar", "P/🏠 Home|today/1",
                        "P/🏠 Home/Reading|news", "P/🏠 Home/Reading/Reviews|blog"]
            folderCount = 4
            precondition(["one space","favorites","pins","themes","today"].allSatisfy { notice.localizedCaseInsensitiveContains($0) })
        default: exit(4)
        }
        let bytes = try Data(contentsOf: file(mode))
        let plan = try SidebarSnapshot.read(file(mode))
        precondition(initialSelection(plan) == [0] && plan.tabCount == expected.count && plan.folderCount == folderCount)
        precondition(plan.spaces[0].title == (mode == "html" ? "Bookmarks" : "Home"))
        let first = try H.commit(plan, in: store, expected: H.revision(in: store))
        precondition(first.spaceIDs.count == 1 && first.tabs == expected.count)
        let reopened = fresh()
        let restored = reopened.space(first.spaceIDs[0])!
        precondition(rows(reopened, restored) == expected, "restored tree \(rows(reopened, restored))")
        precondition(reopened.integrityProblems().isEmpty)
        let prior = H.revision(in: reopened)
        let second = try SidebarSnapshot.read(file(mode))
        precondition(initialSelection(second).isEmpty, "no Space reselected by default")
        precondition(prior == H.revision(in: reopened) && reopened.orderedSpaces.count == 2)
        // Explicitly selecting the previously imported Space is an opt-in copy.
        let again = try H.commit(second, in: reopened, expected: prior)
        precondition(again.spaceIDs.count == 1 && again.spaceIDs != first.spaceIDs)
        let twice = fresh()
        precondition(twice.orderedSpaces.count == 3 && twice.integrityProblems().isEmpty)
        for id in first.spaceIDs + again.spaceIDs {
            precondition(rows(twice, twice.space(id)!) == expected)
        }
        try H.undo(in: twice)
        let final = fresh()
        precondition(final.orderedSpaces.count == 2 && final.space(original) != nil && final.space(again.spaceIDs[0]) == nil)
        precondition(rows(final, final.space(first.spaceIDs[0])!) == expected && final.integrityProblems().isEmpty)
        let finalBytes = try Data(contentsOf: file(mode))
        precondition(finalBytes == bytes)
        print("PASS  \(mode) restored \(expected.count) pages in \(folderCount) folders, repeated preview unchecked, explicit copy and undo after restart")
        print("Preview  " + notice)
        if mode != "json" {
            let missing = ["Favorites", "pins", "Today", "themes", "archive", "Easel"]
                .filter { !notice.localizedCaseInsensitiveContains($0) }
            precondition(missing.isEmpty, "Every unavailable category must be disclosed")
        }
    }
}
