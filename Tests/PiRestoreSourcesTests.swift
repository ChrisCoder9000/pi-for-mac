import AppKit
import CryptoKit

@main @MainActor private enum PiRestoreSourcesTests {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let mode = CommandLine.arguments[2]
        let source = root.appendingPathComponent("StorableSidebar.2026-01-02.json")
        let current = root.appendingPathComponent("complete.json")
        let broken = root.appendingPathComponent("bad.json")
        let app = AppComposition(clock: ManualScheduler())
        let store = app.store
        let baseline = root.appendingPathComponent("unchanged")
        let contents = try Data(contentsOf: source)
        let expected = try SidebarSnapshot.read(source)
        precondition(expected.spaces.count == 2 && expected.archive.isEmpty && expected.commandBarPicks.isEmpty)
        let previews = expected.spaces[0].piFolderPreviews
        precondition(expected.spaces[0].emoji == "🏠" && expected.spaces[1].symbol == "heart.fill")
        precondition(expected.spaces.allSatisfy { $0.piAppearanceWarnings.isEmpty })
        precondition(previews[0].icon == .arc(.star) && previews[0].warning == nil)
        precondition(previews[1].path == "Pinned › Reading › Level 0" && previews[1].icon == nil)
        precondition(previews[1].warning == "Unmapped icon “unmapped-folder-01” uses the default folder.")
        precondition(previews[2].icon == .system("birthday.cake.fill") && previews[2].warning?.contains("pizza") == true)
        precondition(previews[3].icon == .emoji("🌵") && previews[3].warning == nil)
        var hidden = expected.spaces[0]
        hidden.pinned = []
        precondition(hidden.piFolderPreviews.isEmpty && expected.spaces[1].piFolderPreviews.isEmpty)
        let fallbacks = try SidebarSnapshot.read(root.appendingPathComponent("fallbacks.json")).spaces
        precondition(fallbacks[0].emoji == ArcSpaceIcon.fallback)
        precondition(fallbacks[0].piAppearanceWarnings == ["Space · Unmapped icon “unmapped-space-02” uses 🗂️."])
        precondition(fallbacks[1].symbol == "bolt.fill")
        precondition(fallbacks[1].piAppearanceWarnings == ["Space · Icon “flash” is approximated with “bolt.fill”.", "Unsupported theme. Pi will use Ink."])
        print("PASS  M19 isolated Space and folder fallback notices, symbol and emoji mapping, unsupported theme")
        let skips = expected.spaces[0].skipped
        precondition(skips.contains { $0.reason == .notAWebPage })
        for title in ["Folder cycle","Missing sidebar item","Folder nesting exceeds 32 levels"] {
            precondition(skips.contains { $0.title == title }, "Unreported damage")
        }
        let info = try source.resourceValues(forKeys: [.contentModificationDateKey])
        precondition(SidebarSnapshot(url: source, modified: info.contentModificationDate).ageLabel.contains("Updated "))
        if mode == "begin" {
            try contents.write(to: baseline)
            let queue = ImportPlanLoader()
            let gate = DispatchSemaphore(value: 0)
            var callbacks = 0
            let old = queue.load({ gate.wait(); return try SidebarSnapshot.read(broken) }) { _ in preconditionFailure("Stale failure") }
            let middle = queue.load({ gate.wait(); return try SidebarSnapshot.read(current) }) { _ in preconditionFailure("Stale success") }
            let last = queue.load({ try SidebarSnapshot.read(source) }) { result in
                guard case .success(let value) = result, value.piSourceFile == source else { preconditionFailure() }
                callbacks += 1
            }
            await last.value
            gate.signal(); gate.signal()
            await old.value
            await middle.value
            precondition(callbacks == 1)
            let canceled = queue.load({ try SidebarSnapshot.read(source) }) { _ in preconditionFailure() }
            queue.cancel()
            await canceled.value
            precondition((try? SidebarSnapshot.read(broken)) == nil)
            precondition((try? SidebarSnapshot.read(current))?.spaces.count == 2)
            print("PASS  M10 damaged, complete and dated source races, cancellation and backup scope")
            store.setFavoritesShared(true)
            let restored = try PiSidebarHistory.commit(expected, in: store, expected: PiSidebarHistory.revision(in: store))
            precondition(restored.spaceIDs.count == 2)
            store.flushSaves()
        }
        let spaces = store.orderedSpaces
        precondition(spaces.map(\.title) == ["Personal","Home","Work"])
        let home = spaces[1], work = spaces[2]
        precondition(home.favoritesContainerID == work.favoritesContainerID)
        func addresses(_ parent: UUID) -> [String] {
            store.tabs(under: parent).compactMap { $0.tab?.url.replacingOccurrences(of: "https://example.com/", with: "") }
        }
        precondition(addresses(home.favoritesContainerID) == ["mail","calendar"])
        precondition(addresses(home.pinnedContainerID) == ["news/article","blog","news"])
        precondition(addresses(home.todayContainerID) == ["today/1","today/2","today/3"])
        precondition(addresses(work.todayContainerID) == ["docs","tracker"])
        let pages = store.tabs(under: home.pinnedContainerID)
        precondition(pages[0].tab?.savedURL == pages[2].tab?.savedURL && pages[0].id != pages[2].id)
        precondition(pages[1].title == "My blog" && pages[2].title == "Second copy")
        precondition(store.children(of: home.pinnedContainerID).first?.displayTitle == "Reading")
        precondition(store.integrityProblems().isEmpty)
        print("PASS  M17 restored ordering, shared Favorites, home and current, duplicates, damaged branch and split")
        if mode != "edit" {
            for dark in [true,false] {
                for (space, sample) in zip([home,work],expected.spaces) {
                    precondition(space.theme.resolved(systemDark: dark) == sample.theme?.resolved(systemDark: dark))
                    precondition(space.emoji == sample.emoji && space.symbol == sample.symbol)
                }
            }
            precondition(store.children(of: home.pinnedContainerID).first?.folderIconPick == .arc(.star))
            precondition(home.theme.resolved(systemDark:true).colors == ["#2C273B", "#32263A"])
            precondition(home.theme.resolved(systemDark:false).colors == ["#CDCDFC", "#FFE5E5"])
            if mode == "restore" {
                var edited = home
                edited.theme = work.theme
                store.updateSpace(edited)
                store.flushSaves()
            }
        } else {
            precondition(home.theme == work.theme)
            let original = try Data(contentsOf: baseline)
            precondition(contents == original)
            print("PASS  M19 both appearance variants, restart, local edit and source byte equality")
        }
    }
}
