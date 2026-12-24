import Foundation

// The synthetic profile store never supplies an installed extension.
final class ExtensionStore {
    struct Entry { let extensionID: String }
    struct Shares { func isShared(_: String) -> Bool { false } }
    static let shared = ExtensionStore()
    static let canShareData = false
    let shares = Shares()
    static func liveExtensionSettings(inProfile _: String) -> [String: Any]? { nil }
    func entries(inProfile _: String) -> [Entry] { [] }
    func setSharedOn(_: Entry, _: Bool) { fatalError("unexpected extension change") }
}

@main @MainActor enum PiProfilePreferenceTests {
    static var count = 0
    static func check(_ condition: Bool, _ why: String) {
        guard condition else {
            FileHandle.standardError.write(Data(("FAIL " + why + "\n").utf8))
            exit(1)
        }
        count += 1
        print("PASS " + why)
    }

    static func main() throws {
        precondition(CommandLine.arguments.count == 3)
        let phase = CommandLine.arguments[1]
        let dir = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true).resolvingSymlinksInPath()
        let env = ProcessInfo.processInfo.environment
        precondition(dir.lastPathComponent.hasPrefix("pi-pref.") && ["seed", "override", "reset"].contains(phase))
        for (key, name) in [("CRA_DATA_DIR", "data"), ("CFFIXED_USER_HOME", "home"), ("CRA_TEST_DOWNLOADS_DIR", "downloads")] {
            precondition(URL(fileURLWithPath: env[key]!).resolvingSymlinksInPath().path == dir.appendingPathComponent(name).path)
        }
        let first = dir.appendingPathComponent("home-files", isDirectory: true)
        let second = dir.appendingPathComponent("work-files", isDirectory: true)
        let clock = ManualScheduler()
        let store = SidebarStore(clock: clock)
        store.settings.searchSuggestions = false
        ProfileFixtureDownloads.store = store
        let bindings = KeyBindingRegistry()
        let engine = SuggestionEngine(store: store, bindings: bindings)
        defer { withExtendedLifetime(bindings) {} }
        if phase == "seed" {
            try FileManager.default.createDirectory(at: first, withIntermediateDirectories: false)
            try FileManager.default.createDirectory(at: second, withIntermediateDirectories: false)
            let p = store.createProfile(name: "Profile B")
            store.createSpace(title: "Fixture A", emoji: "A")
            for title in ["Fixture B", "B override"] {
                let space = store.createSpace(title: title, emoji: "B")
                store.setProfile(p.id, forSpace: space.id)
            }
            SearchEngines.shared.setDefault(ChromiumSearchEngine(.duckduckgo), profileID: nil, store: store)
            SearchEngines.shared.setDefault(ChromiumSearchEngine(.bing), profileID: p.id, store: store)
            store.settings.setAutoArchive(.after(.twelveHours), profileID: nil, otherProfiles: [p.id])
            store.settings.setAutoArchive(.after(.sevenDays), profileID: p.id, otherProfiles: [p.id])
            store.settings.setDownloadLocation(.init(folder: first.path), profileID: nil)
            store.settings.setDownloadLocation(.init(folder: second.path, askWhereToSave: true), profileID: p.id)
            store.settings.setNewDocumentApp(.googleDoc, profileID: nil)
            store.settings.setNewDocumentApp(.notionPage, profileID: p.id)
        }
        let profile = store.profiles.first(where: { $0.name == "Profile B" })!.id
        func space(_ name: String) -> UUID { store.orderedSpaces.first(where: { $0.title == name })!.id }
        let a = space("Fixture A"), b = space("Fixture B"), special = space("B override")
        if phase == "seed" { store.setSearchEngine("startpage.com", forSpace: special) }

        func focus(_ id: UUID) {
            store.focusSpace(id)
            engine.spaceChanged()
        }
        func ensureSearch(_ id: UUID, _ expectedURL: String) {
            focus(id)
            check(engine.searchURL("pi check") == expectedURL, store.focusedSpace.title + " search destination")
        }
        let duck = "https://duckduckgo.com/?q=pi%20check"
        let bing = "https://www.bing.com/search?q=pi%20check"
        let start = "https://www.startpage.com/sp/search?query=pi%20check"
        check(store.settings.searchEngine == .duckduckgo, "named profile leaves the app search setting alone")
        ensureSearch(a, duck)
        ensureSearch(b, bing)
        ensureSearch(special, phase == "reset" ? bing : start)
        ensureSearch(b, bing)
        if phase == "override" {
            store.setSearchEngine(nil, forSpace: special)
            ensureSearch(special, bing)
            ensureSearch(a, duck)
        }
        if phase == "reset" { check(store.space(special)?.searchEngine == nil, "cleared override stays cleared on restart") }

        func route(_ id: UUID, profileID: UUID?, folder: URL, asks: Bool, document: NewDocumentApp, url: String,
                   timer: AutoArchiveChoice) -> UUID {
            focus(id)
            let mapped = ProfileFixtureDownloads.profileID(profilePath: store.profilePath(space: id))
            let title = store.focusedSpace.title
            check(store.profileID(space: id) == profileID && mapped == profileID, title + " Space and download profile")
            check(ProfileFixtureDownloads.folder(profileID: mapped).path == folder.path, title + " download location")
            let location = ProfileFixtureDownloads.location(profileID: mapped)
            check(location.asksWhereToSave(saveAs: false) == asks && location.asksWhereToSave(saveAs: true), title + " save prompts")
            let matches = engine.suggestions(forActionsMatching: document.commandName, currentTabID: nil).items
                .filter { $0.id == "cmd:newDocument" }
            check(matches.count == 1 && matches.first?.title == document.commandName, title + " matching New Document command")
            guard case .command(let action) = matches[0].kind else { fatalError("expected document command") }
            let old = store.selectedTabID
            ProfileFixtureDispatch.perform(action, store: store)
            guard let tab = store.selectedTab else { fatalError("expected selected tab") }
            check(tab.id != old && tab.tab?.url == url, title + " opened a new local tab record at the expected address")
            check(store.spaceID(ofItem: tab.id) == id && store.profileID(item: tab.id) == profileID, title + " correct tab owner")
            check(store.autoArchiveChoice(forTab: tab.id) == timer, title + " effective archive timer")
            return tab.id
        }
        let homeTab = route(a, profileID: nil, folder: first, asks: false, document: .googleDoc,
                            url: "https://doc.new", timer: .after(.twelveHours))
        let workTab = route(special, profileID: profile, folder: second, asks: true, document: .notionPage,
                            url: "https://app.notion.com/new", timer: .after(.sevenDays))
        if phase == "reset" {
            let itemA = store.createTab(url: "https://a.example.invalid/", in: a, select: false)
            let itemB = store.createTab(url: "https://b.example.invalid/", in: b, select: false)
            clock.advance(by: 13 * 3600)
            store.runAutoArchive()
            check(store.item(itemA.id) == nil && store.archive.contains { $0.id == itemA.id && $0.reason == .auto },
                  "thirteen hours archives an inactive twelve-hour tab")
            check(store.item(itemB.id) != nil, "thirteen hours preserves a seven-day tab")
            clock.advance(by: 7 * 86400)
            store.runAutoArchive()
            check(store.archive.contains { $0.id == itemB.id && $0.reason == .auto }, "seven-day tab archives when due")
            check(store.item(homeTab) != nil && store.item(workTab) != nil, "selected tabs survive both archive passes")
            let ordinary = store.window().id
            let incognito = store.addIncognitoWindow(frame: nil, profileID: profile)
            store.activeWindowID = incognito.id
            engine.spaceChanged()
            check(engine.newDocumentApp == nil, "private window has no document command")
            ProfileFixtureDispatch.perform(NewDocumentApp.commandID, store: store)
            check(store.selectedTabID == nil, "private dispatch creates no document tab")
            store.activeWindowID = ordinary
            focus(b)
            store.settings.setNewDocumentApp(nil, profileID: profile)
            let previous = store.selectedTabID
            ProfileFixtureDispatch.perform(NewDocumentApp.commandID, store: store)
            check(engine.newDocumentApp == nil && store.selectedTabID == previous, "cleared document choice cannot dispatch")
            focus(a)
            check(engine.newDocumentApp == .googleDoc, "clearing one document choice preserves the other")
            try FileManager.default.removeItem(at: second)
            check(ProfileFixtureDownloads.folder(profileID: profile).path == dir.appendingPathComponent("downloads").path,
                  "missing download location falls back inside the fixture")
            check(ProfileFixtureDownloads.folder(profileID: nil).path == first.path, "other profile keeps its download location")
        } else {
            store.saveAll()
        }
        print("Pi preferences " + phase + " · " + String(count) + " checks passed")
    }
}

// No background watch reads are available to the isolated Command Bar.
@MainActor enum PageWatchService {
    static let shared = Unavailable()
    struct Unavailable { let isOn = false }
}
