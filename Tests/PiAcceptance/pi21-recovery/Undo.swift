import AppKit
import CryptoKit
import CraCore

// Holds only the test process's offscreen window and disposable store.
// The sheet and both button actions come from the production controller.
@MainActor final class UndoSheetProbe {
    let window: NSWindow?
    let store: SidebarStore
    init(_ window: NSWindow, store: SidebarStore) { self.window = window; self.store = store }
}

@main @MainActor private enum Undo {
    typealias H = PiSidebarHistory
    static let secret = "PRIVATE-NAME"
    static let source = Data("Selected profile fixture".utf8)
    static var input: URL { AppPaths.file("fixture.txt") }
    static let oldURL = "https://prior.example/"
    static let edited = "Changed imported title"
    static let unrelated = "Changed original Space"
    enum Stop: Error { case requested }

    static func plan() -> ImportPlan {
        var plan = ImportPlan(source: secret)
        plan.piSourceFile = input
        plan.piSourceHash = Data(SHA256.hash(data: source))
        let first = ImportedItem(pageTitle: secret, url: "https://test.example/same")
        let drop = ImportedItem(pageTitle: "Skip", url: "https://test.example/drop")
        let split = ImportedItem(customTitle: "Split", pageTitle: "", isFolder: true, children: [first, first], split: ImportedSplit())
        let folder = ImportedItem(customTitle: "Folder", pageTitle: "", isFolder: true, children: [split, drop])
        plan.spaces = [
            ImportedSpace(piSourceID: "test.0", title: secret, emoji: "", theme: nil, pinned: [folder], today: [drop],
                          profile: ImportedProfile(folder: "Imported", name: "Imported")),
            ImportedSpace(piSourceID: "test.1", title: "Remove", emoji: "", theme: nil, today: [drop])
        ]
        plan.archive = [ImportedArchiveEntry(pageTitle: secret, url: "https://test.example/archive",
                                             archivedAt: Date(timeIntervalSince1970: 1600000000), reason: .manual)]
        plan.piReviewedArchive = true
        return plan
    }

    static func check(_ condition: Bool, _ why: String) {
        guard condition else { print("FAIL " + why); exit(1) }
    }
    static func verify(_ store: SidebarStore) throws {
        check(!H.available && H.previousSources.isEmpty, "checkpoint remained")
        check(store.orderedSpaces.map(\.title) == [unrelated, secret], "Space identities")
        check(store.profiles.count == 1 && store.orderedSpaces.last?.profileID == store.profiles.first?.id, "profile mapping")
        let kept = store.allTabs()
        check(kept.count == 2 && kept.filter { $0.title == edited }.count == 1, "preserve one rename and both split panes")
        check(store.document.items.filter(\.isSplit).count == 1, "split")
        check(store.document.items.filter(\.isFolder).count == 1, "folder")
        check(store.archive.count == 1 && store.archive.first?.item.tab?.url == oldURL, "only the original archive item")
        check(store.integrityProblems().isEmpty, "sidebar graph")
        check(try Data(contentsOf: input) == source, "source changed")
    }

    static func prepare(_ store: SidebarStore) throws {
        try source.write(to: input)
        let archive = ArchivedItem(archivedAt: Date(timeIntervalSince1970: 1580000000), reason: .manual,
                                   sourceSpaceID: nil, wasPinned: false, item: .tab(oldURL, title: "Prior", parent: nil))
        store.appendArchived(archive)
        store.touchAfterImport()
        store.flushSaves()
        let result = try H.commit(plan(), in: store, expected: H.revision(in: store))
        check(result.spaces == 2 && result.archived == 1 && store.allTabs().count == 5, "fixture counts")
        var original = store.orderedSpaces[0]
        original.title = unrelated
        store.updateSpace(original)
        let split = store.document.items.first(where: \.isSplit)!
        store.rename(split.children[0], to: edited)
        store.flushSaves()
        check(store.integrityProblems().isEmpty, "fixture graph")
        do { try H.undo(in: store); check(false, "unconfirmed edits lost") }
        catch H.Failure.changed { check(H.available, "receipt lost") }
        let review = try H.reviewUndo(in: store)
        check(review.edits == 1 && review.retained == 2 && review.removed == 3 && review.archive == 1, "conflict counts")
        check(!review.message.contains(secret) && !review.message.contains("example") && !review.message.contains(edited), "redacted review")
        check(store.allTabs().count == 5 && store.archive.count == 2 && !H.hasPending, "cancel preview")
    }

    static func checkSheet(_ store: SidebarStore) throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.prohibited)
        application.finishLaunching()
        let parent = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 850, height: 610),
                              styleMask: [.titled], backing: .buffered, defer: false)
        parent.alphaValue = 0
        parent.orderBack(nil)
        defer { parent.orderOut(nil) }
        let controller = UndoSheetProbe(parent, store: store)
        func button(_ root: NSView, title: String) -> NSButton? {
            if let b = root as? NSButton, b.title == title { return b }
            for child in root.subviews {
                if let b = button(child, title: title) { return b }
            }
            return nil
        }
        for action in ["Cancel", "Keep Edits and Undo"] {
            controller.undoPiSidebarRestore()
            RunLoop.main.run(until: Date().addingTimeInterval(0.65))
            guard let sheet = parent.attachedSheet, let content = sheet.contentView,
                  let choice = button(content, title: action) else { print("FAIL sheet control \(action)"); exit(1) }
            choice.performClick(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.65))
            check(parent.attachedSheet == nil, "sheet dismissal")
            if action == "Cancel" {
                check(H.available && !H.hasPending && store.archive.count == 2 && store.allTabs().count == 5, "cancel changed data")
            } else {
                try verify(store)
            }
        }
        print("PASS offscreen native confirmation cancelled, then preserved reviewed edits on approval")
    }

    static func main() throws {
        guard AppPaths.supportDir.path.contains("/pi21-recovery."), CommandLine.arguments.count > 1 else { exit(3) }
        let store = AppComposition(clock: ManualScheduler()).store
        store.waitForSecondaryLoad()
        switch CommandLine.arguments[1] {
        case "prepare": try prepare(store)
        case "sheet":
            try prepare(store)
            try checkSheet(store)
        case "undo":
            let stop = Int(CommandLine.arguments[2])!
            var writes = 0
            let review = try H.reviewUndo(in: store)
            try H.undo(in: store, preserving: review) {
                writes += 1
                if writes == stop { _exit(91) }
            }
            check(writes == 3, "unexpected write boundaries")
        case "resume":
            check(H.hasPending && H.available, "missing journal")
            let journal = AppPaths.file("pi-sidebar-import-pending.json")
            let attr = try FileManager.default.attributesOfItem(atPath: journal.path)
            check((attr[.posixPermissions] as? NSNumber)?.intValue == 0o600, "journal permissions")
            let destination = AppPaths.file("fixture-sync")
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            let sync = SettingsSyncService(store: store, clock: ManualScheduler(), deviceID: "offline")
            sync.runPictures = { work, done in done(work.run()) }
            _ = sync.enable(folder: destination)
            sync.poll()
            let manifest = destination.appendingPathComponent(SettingsSync.folderName).appendingPathComponent(SettingsSync.manifestName)
            check(!FileManager.default.fileExists(atPath: manifest.path), "partial state published")
            check(sync.error?.contains("Undo Last Sidebar Import") == true, "missing sync explanation")
            do { _ = try H.commit(plan(), in: store, expected: H.revision(in: store)); check(false,"pending import overwritten") }
            catch H.Failure.interrupted {}
            try H.undo(in: store)
            sync.poll()
            check(sync.error == nil && FileManager.default.fileExists(atPath: manifest.path), "sync stayed paused")
            print("PASS local sync held during interruption and resumed only after verified undo")
        case "verify": try verify(store)
        case "stale":
            try prepare(store)
            let review = try H.reviewUndo(in: store)
            store.rename(store.allTabs().first { $0.title == edited }!.id, to: "Another change")
            do { try H.undo(in: store, preserving: review); check(false, "stale approval accepted") }
            catch H.Failure.changed {}
            check(store.allTabs().count == 5 && store.archive.count == 2 && !H.hasPending, "stale side effect")
            let prior = H.revision(in: store)
            var altered = store.archive
            altered[0].item.title = "Archive change"
            store.takeSyncedArchive(altered)
            do { try H.verify(plan(), in: store, revision: prior); check(false, "same-ID archive edit accepted") }
            catch H.Failure.stale {}
            do { _ = try H.reviewUndo(in: store); check(false, "edited archive accepted") }
            catch H.Failure.changed {}
            print("PASS stale confirmation and edited archive preserved")
        case "conflict":
            try prepare(store)
            let tab = store.allTabs().first { $0.title == edited }!
            store.moveTab(tab.id, toSpace: store.orderedSpaces[0].id)
            do { _ = try H.reviewUndo(in: store); check(false,"moved pane accepted") }
            catch H.Failure.changed {}
            check(H.available && !H.hasPending && store.archive.count == 2, "blocked movement")
            print("PASS structural conflict kept all data and the checkpoint")
        case "shared":
            store.setFavoritesShared(true)
            store.flushSaves()
            let prior = store.orderedSpaces[0]
            var plan = ImportPlan(source: "Mock")
            let fav = ImportedItem(pageTitle: "Favorite", url: "https://test.example/favorite")
            let tab = ImportedItem(pageTitle: "Discard", url: "https://test.example/drop")
            plan.spaces = [ImportedSpace(piSourceID: "test.0", title: secret, emoji: "", theme: nil, favorites: [fav], today: [tab])]
            _ = try H.commit(plan, in: store, expected: H.revision(in: store))
            store.rename(store.allTabs().first { $0.tab?.url == fav.url }!.id, to: edited)
            let review = try H.reviewUndo(in: store)
            try H.undo(in: store, preserving: review)
            let fresh = AppComposition(clock: ManualScheduler()).store
            check(fresh.orderedSpaces.map(\.id) == [prior.id], "unneeded shared Space")
            check(fresh.allTabs().count == 1 && fresh.allTabs().first?.title == edited, "edited shared favorite")
            check(fresh.integrityProblems().isEmpty, "shared graph")
            print("PASS retained edited favorite in the original shared container")
        case "folder", "space":
            try prepare(store)
            let folder = CommandLine.arguments[1] == "folder"
            if folder {
                store.rename(store.document.items.first(where: \.isFolder)!.id, to: "Changed folder")
            } else {
                var renamed = store.orderedSpaces[1]
                renamed.title = "Changed Space"
                store.updateSpace(renamed)
            }
            let review = try H.reviewUndo(in: store)
            check(review.retained == (folder ? 3 : 4), "edited group contents")
            try H.undo(in: store, preserving: review)
            let fresh = AppComposition(clock: ManualScheduler()).store
            check(fresh.integrityProblems().isEmpty, "renamed group graph")
            check(fresh.allTabs().count == review.retained, "renamed group children")
            check(fresh.orderedSpaces.count == 2 && fresh.orderedSpaces[0].title == unrelated, "unrelated name")
            if folder { check(fresh.document.items.contains { $0.title == "Changed folder" }, "folder title") }
            else { check(fresh.orderedSpaces[1].title == "Changed Space", "Space title") }
            print("PASS preserved edited \(CommandLine.arguments[1]) and all of its children")
        case "interrupted", "replacement":
            try prepare(store)
            let review = try H.reviewUndo(in: store)
            do { try H.undo(in: store, preserving: review) { throw Stop.requested } }
            catch Stop.requested {}
            check(H.hasPending && H.available && store.archive.count == 2, "undo journal")
            if CommandLine.arguments[1] == "interrupted" {
                let tab = store.allTabs().first { $0.title == edited }!
                store.rename(tab.id, to: "Changed after interruption")
                do { try H.undo(in: store); check(false, "resumption erased later edit") }
                catch H.Failure.changed {}
                check(H.hasPending && store.archive.count == 2 && store.allTabs().count == 5, "journal conflict")
                print("PASS refused a new revision after interrupted undo")
            } else {
                let file = AppPaths.file("pi-last-sidebar-import.json")
                let replacement = Data("replacement".utf8)
                try replacement.write(to: file)
                try H.undo(in: store)
                check(try Data(contentsOf: file) == replacement, "cleanup removed another checkpoint")
                check(!H.hasPending && store.archive.count == 1, "resume after replacement")
                print("PASS cleanup did not consume a replacement checkpoint")
            }
        default: exit(2)
        }
    }
}
