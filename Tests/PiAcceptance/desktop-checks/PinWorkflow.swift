import Foundation
import CraCore

// Replace only the UI boundaries. The production methods are compiled by the
// harness and backed by the real store, persistence files and space models.
struct TestWindow { var windowController: AnyObject? }
struct DialogAction {
    enum Role { case destructive, cancel }
    static let cancel = DialogAction("Cancel", role: .cancel)
    init(_ title: String, role: Role) {}
}
@MainActor struct AppDialog {
    enum Outcome { case alertFirstButtonReturn, cancel }
    static let parentWindow: TestWindow? = nil
    static var answer = Outcome.cancel
    static var prompts = 0
    init(title: String, message: String = "", actions: [DialogAction] = []) {}
    @discardableResult func runModal(over: TestWindow?) -> Outcome {
        Self.prompts += 1
        return Self.answer
    }
}
enum SpaceIconImage {
    static func tintsByDefault(_ image: Data) -> Bool { preconditionFailure("image not supplied") }
}
@MainActor final class SamplePage {
    var isAudible = false
    var browser: SamplePage { self }
    var loads = [String]()
    var regainedFocus = 0
    func loadURL(_ url: String) { loads.append(url) }
    func setFocused(_ flag: Bool) { if flag { regainedFocus += 1 } }
}
struct PageHistoryStore {
    static let shared = PageHistoryStore()
    func load(_ id: UUID) -> PageHistoryStore? { nil }
    func goesWithPinnedClose(home: String) -> Bool { false }
    func forget(_ id: UUID) {}
}
@MainActor final class SampleApplication {
    typealias NSWindow = TestWindow
    typealias MainWindowController = SampleWindowController
    let store: SidebarStore
    var mainWindows = [SampleWindowController]()
    var main: SampleWindowController? { mainWindows.first }
    var pages: [UUID:SamplePage] = [:]
    init(_ store: SidebarStore) { self.store = store }
    func runtime(for id: UUID) -> SamplePage? { pages[id] }
    func browserManager(for id: UUID) -> SampleApplication { self }
}

@MainActor final class SidebarView {
    var focuses = 0
    var completions: [() -> Void] = []
    func focusSpaceCreationName() { focuses += 1 }
    func playSpaceCreation(icon: SpaceIcon, completion: @escaping () -> Void) { completions.append(completion) }
}

@MainActor final class SampleWindowController {
    let app: SampleApplication
    let view = SidebarView()
    var store: SidebarStore { app.store }
    var windowID: UUID { store.activeWindowID }
    var focusedSpaceID: UUID { store.focusedSpaceID }
    var selectedTabID: UUID? { store.selectedTabID }
    var window: TestWindow? { TestWindow(windowController: self) }
    var sidebarUI: SampleWindowController { self }
    var shell: SampleWindowController { self }
    var sidebarHost: AnyObject? { view }
    var commandBar: SampleWindowController { self }
    var floatingSidebar: SampleWindowController? { self }
    var browsers: SampleWindowController { self }
    func separatePage(from pinned: UUID, to next: UUID, source: SampleApplication) {
        guard let live = source.pages.removeValue(forKey: pinned) else { return }
        app.pages[next] = live
    }
    var currentBrowser: SamplePage? { selectedTabID.flatMap(app.runtime) }
    let isStandalone = false, contentFullscreen = false
    var sidebarVisible = false
    var libraryPage: Int?, creationOrigin: UUID?, creationCommit: UUID?
    var creationDone: ((UUID) -> Void)?
    var spaceCreation: SpaceCreationDraft?
    var opens = 0, toasts = 0
    var unloaded = [UUID](), droppedPreviews = [UUID]()
    var delayClose = false
    init(_ app: SampleApplication) { self.app = app }
    func showSpaceEditor(created: ((UUID) -> Void)?) { preconditionFailure("unexpected editor") }
    func closeLibrary() { libraryPage = nil }
    func close() {}
    func closeCreationPanels() {}
    func show(why: String) { opens += 1 }
    func showToast(_ value: String, keyCap: (String,String)) { toasts += 1 }
    func pagesClosing(_ id: UUID, fromItsMenu: Bool) -> [UUID] { [id] }
    func askPagesBeforeClosing(_ pages: [UUID], then: (SampleWindowController) -> Void) -> Bool {
        guard delayClose else { return false }
        // The confirmation can silence a page before the affirmative response returns.
        for id in pages { app.runtime(for: id)?.isAudible = false }
        then(self)
        return true
    }
    func unload(_ id: UUID) { unloaded.append(id); app.pages[id] = nil }
    func dropPeeks(from id: UUID) { droppedPreviews.append(id) }
}

@MainActor final class SampleDrag {
    struct NSDragOperation: OptionSet {
        let rawValue: Int
        static let copy = NSDragOperation(rawValue: 1)
    }
    final class Helper {
        var stopped = 0
        func stop() { stopped += 1 }
        func offer(_ id: UUID?) -> Bool { false }
    }
    enum FavoritesGridView { static func sidebarDragEnded() {} }
    let store: SidebarStore
    let spaceID: UUID, windowID: UUID
    let autoscroller = Helper(), edgePager = Helper(), reorderHaptics = Helper()
    var splitHold = Helper()
    var ui: SampleDrag { self }
    var actions: SampleDrag { self }
    static var floating: Int?, lineDrag: Int?
    var draggingID: UUID?, listDrop: UUID?
    var cleared = false
    init(_ store: SidebarStore) {
        self.store = store
        spaceID = store.focusedSpaceID
        windowID = store.activeWindowID
    }
    static func isOverAppWindow(_ point: NSPoint) -> Bool { true }
    func clearPicks() { cleared = true }
    func tearOffTab(_ id: UUID, _ point: NSPoint) { preconditionFailure("unexpected tear-off") }
}

@main @MainActor
struct PiSidebarWorkflowTests {
    static let home = "https://fixture.invalid/replaced?test=1#anchor"
    static let label = "Field research"
    static let icon = "symbol-test"
    static let light = SpaceThemeVariants.theme(key: ["#436A90","#99672A","#31846E"], intensity: 0.72, noise: 0.23, appearance: "light")
    static let dark = SpaceThemeVariants.theme(key: ["#802463","#402089"], intensity: 0.46, noise: 0.87, appearance: "dark")

    static func spaceCreation(_ c: SampleWindowController) {
        let s = c.store
        let tab = s.createTab(url: "https://fixture.invalid/origin")
        let page = SamplePage()
        c.app.pages[tab.id] = page
        let origin = s.focusedSpaceID, saved = s.focusedSpace.theme, original = s.spaceOrder
        var made = [UUID]()
        c.beginSpaceCreation { made.append($0) }
        precondition(c.spaceCreation != nil && c.creationOrigin == origin && c.opens == 1)
        precondition(s.windowsMakingSpace.contains(c.windowID) && s.focusedSpace.theme == c.spaceCreation?.theme)
        c.beginSpaceCreation()
        precondition(c.view.focuses == 1)
        c.spaceCreation?.title = "  "
        c.commitSpaceCreation()
        precondition(c.view.completions.isEmpty)
        c.spaceCreation?.title = "Aborted"
        c.commitSpaceCreation()
        let stale = c.view.completions[0]
        c.cancelSpaceCreation()
        precondition(s.spaceOrder == original && s.focusedSpace.theme == saved && s.selectedTabID == tab.id)
        precondition(page.regainedFocus == 1 && !s.windowsMakingSpace.contains(c.windowID))
        c.beginSpaceCreation { made.append($0) }
        c.spaceCreation?.title = "  Studio  "
        c.spaceCreation?.icon = .symbol("paperplane")
        c.spaceCreation?.theme = light
        c.spaceCreation?.themeChosen = true
        c.commitSpaceCreation()
        c.commitSpaceCreation()
        stale()
        precondition(s.spaceOrder == original && made.isEmpty && c.view.completions.count == 2)
        c.view.completions[1]()
        c.view.completions[1]()
        precondition(made == [s.focusedSpaceID] && s.spaceOrder.count == original.count + 1)
        precondition(s.focusedSpace.title == "Studio" && s.focusedSpace.icon == .symbol("paperplane"))
        precondition(s.focusedSpace.theme == light && s.space(origin)?.theme == saved)
        print("PASS U07 hidden sidebar, draft focus request, blank name, cancel with focus and theme restoration, stale completion and one commit")
    }

    static func dockAndDelete(_ c: SampleWindowController) {
        let s = c.store
        let protectedSpace = s.focusedSpaceID
        while s.spaceOrder.count < 80 {
            _ = s.createSpace(title: "Space \(s.spaceOrder.count)",emoji: "", focus: false)
        }
        let id = s.spaceOrder[76]
        var renamed = s.space(id)!
        renamed.title = "Measured"
        renamed.symbol = "leaf"
        renamed.emoji = ""
        s.updateSpace(renamed)
        let widths = SpaceDock.widths(count: 80, open: 76, room: 180)
        precondition(SpaceDock.overflows(widths, room: 180))
        precondition(SpaceDock.scroll(centring: 76, widths, room: 180) > 0)
        s.moveSpace(id, to: 5)
        let order = s.spaceOrder
        precondition(order[5] == id && s.space(id)?.icon == .symbol("leaf"))
        let archiveBefore = s.archive.map(\.id)
        let page = s.createTab(url: "https://fixture.invalid/protected", in: protectedSpace)
        AppDialog.answer = .cancel
        c.app.confirmDeleteSpace(s.space(protectedSpace)!)
        precondition(AppDialog.prompts == 1 && s.spaceOrder == order && s.item(page.id) != nil)
        precondition(s.archive.map(\.id) == archiveBefore)
        s.focusSpace(id)
        c.app.confirmDeleteSpace(s.space(id)!)
        precondition(AppDialog.prompts == 1 && c.toasts == 1 && s.focusedSpaceID == order[4])
        precondition(s.undoDeleteSpace() && s.spaceOrder == order && s.focusedSpaceID == id)
        precondition(s.space(id)?.title == "Measured" && s.space(id)?.icon == .symbol("leaf"))
        let remove = s.createSpace(title: "Remove", emoji: "", focus: false)
        let row = s.createTab(url: "https://fixture.invalid/remove", in: remove.id, select: false)
        AppDialog.answer = .alertFirstButtonReturn
        c.app.confirmDeleteSpace(remove)
        precondition(AppDialog.prompts == 2 && s.space(remove.id) == nil)
        precondition(s.archive.filter { $0.id == row.id && $0.reason == .spaceDeleted }.count == 1)
        print("PASS U08 80-space overflow, renamed symbol and reorder, populated cancellation, empty deletion and Undo, confirmed archive")
    }

    static func cancelledDrag(_ c: SampleWindowController) {
        let s = c.store
        let origin = s.focusedSpaceID, destination = s.spaceOrder[6]
        let tab = s.createTab(url: "https://fixture.invalid/moving")
        _ = s.createTab(url: "https://fixture.invalid/left", select: false)
        _ = s.createTab(url: "https://fixture.invalid/right", select: false)
        _ = s.createTab(url: "https://fixture.invalid/target", in: destination, select: false)
        func order(_ space: UUID) -> [UUID] { s.children(of: s.space(space)!.todayContainerID).map(\.id) }
        let sourceRows = order(origin), targetRows = order(destination), all = Set(s.items.values.map(\.id))
        let session = SampleDrag(s)
        session.draggingID = tab.id
        session.listDrop = tab.id
        SampleDrag.floating = 1
        SampleDrag.lineDrag = 1
        var edge = SidebarEdgeDrag()
        precondition(edge.update(.next, at: 0) == nil)
        precondition(edge.update(.next, at: 0.499) == nil)
        precondition(edge.update(.next, at: 0.50) == .next)
        s.focusSpace(offset: 1)
        precondition(s.focusedSpaceID == destination)
        // The target could accept an Option copy, but the operation is cancelled
        // inside the app. Calling performDrop here would incorrectly commit it.
        precondition(SidebarOptionDrop.copies(allowsCopy: true, allowsMove: false, draggedIsTab: true, picked: 1, place: .slot))
        session.dragExited()
        session.dragEnded(tab.id, at: NSPoint(x: 80,y: 90), operation: [])
        precondition(session.cleared && session.draggingID == nil && session.listDrop == nil)
        precondition(session.autoscroller.stopped == 2 && session.edgePager.stopped == 1)
        precondition(SampleDrag.lineDrag == nil && SampleDrag.floating == nil)
        precondition(order(origin) == sourceRows && order(destination) == targetRows && Set(s.items.values.map(\.id)) == all)
        s.focusSpace(origin)
        precondition(s.selectedTabID == tab.id)
        print("PASS U13 500 ms Space crossing and canceled in-app copy, no duplicates, order unchanged, picks and scrolling cleared")
    }

    static func themes(_ c: SampleWindowController) {
        let s = c.store
        let id = s.focusedSpaceID
        let old = s.focusedSpace.theme
        let initial = s.revision
        s.previewTheme(light, forSpace: id)
        precondition(s.focusedSpace.theme == light && s.revision == initial)
        s.previewTheme(dark, forSpace: id)
        precondition(s.focusedSpace.theme.intensity == dark.intensity && s.focusedSpace.theme.noise == dark.noise)
        precondition(s.revision == initial)
        s.endThemePreview(forSpace: id, keep: false)
        precondition(s.focusedSpace.theme == old && s.revision == initial)
        s.previewTheme(light, forSpace: id)
        s.previewTheme(dark, forSpace: id)
        s.endThemePreview(forSpace: id, keep: true)
        s.endThemePreview(forSpace: id, keep: true)
        precondition(s.focusedSpace.theme == dark && s.revision == initial + 1)
        precondition(!s.focusedSpace.theme.usesLightMaterial(systemDark: false))
        precondition(s.focusedSpace.theme.usesLightMaterial(systemDark: false, forcedDark: false))
        precondition(!s.focusedSpace.theme.usesLightMaterial(systemDark: false, forcedDark: nil))
        print("PASS U09 immediate intensity and noise, no revision on cancel, one revision for duplicate commit, forced and automatic appearance")
    }

    static func pins(_ c: SampleWindowController) {
        let s = c.store
        let tab = s.createTab(url: "https://fixture.invalid/start", title: "Initial")
        let page = SamplePage()
        c.app.pages[tab.id] = page
        s.pinDropped([tab.id], in: s.focusedSpaceID)
        precondition(s.isPinned(tab.id) && s.item(tab.id)?.tab?.savedURL == tab.tab?.url)
        s.rename(tab.id, to: label)
        s.setCustomIcon(icon, for: tab.id)
        s.updateTab(tab.id, url: "https://fixture.invalid/away")
        let edited = "https://fixture.invalid/edited"
        precondition(s.setPinnedURL(tab.id, to: edited))
        precondition(s.item(tab.id)?.tab?.url == "https://fixture.invalid/away")
        // Evaluate both presses against the live model after the first reset.
        var wentBack = false
        for click in [1,2] {
            let item = s.item(tab.id)!.tab!
            let action = PinnedIconClick.action(clickCount: click, onIcon: true, navigatedAway: item.url != item.savedURL,
                                                 command: false, previousWentBack: wentBack)
            wentBack = action.wentBack
            switch action {
            case .backToPinnedPage: c.resetPinnedTab(tab.id)
            case .nothing: break
            default: preconditionFailure("pin click took a different action")
            }
        }
        precondition(page.loads == [edited] && s.item(tab.id)?.tab?.url == edited)
        s.updateTab(tab.id, url: home)
        s.setPinnedHomeToCurrent(tab.id)
        precondition(s.item(tab.id)?.tab?.savedURL == home)
        precondition(s.item(tab.id)?.title == label && s.item(tab.id)?.tab?.customIconKey == icon)
        let current = s.focusedSpace(window: c.windowID)
        let outer = s.createFolder(named:"Parent", in:current.pinnedContainerID, open:false)
        let inner = s.createFolder(named:"Nested", in:outer.id, open:false)
        let deepHome = "https://fixture.invalid/deep"
        let second = s.createTab(url:deepHome, pinned:true, select:false, parent:inner.id)
        let secondPage = SamplePage()
        c.app.pages[second.id] = secondPage
        let excluded = s.createTab(url:"https://fixture.invalid/other", select:false)
        let ignoredPage = SamplePage()
        c.app.pages[excluded.id] = ignoredPage
        s.updateTab(excluded.id, url:"https://fixture.invalid/other-place")
        s.updateTab(second.id, url:"https://fixture.invalid/other-deep")
        s.updateTab(tab.id, url:"https://fixture.invalid/new-away")
        s.setExpanded(inner.id,false,window:c.windowID)
        s.setExpanded(outer.id,false,window:c.windowID)
        if !s.isPinnedCollapsed(current.id) { s.togglePinnedCollapsed(current.id) }
        precondition(s.isPinnedCollapsed(current.id))
        precondition(!s.isExpanded(inner.id,window:c.windowID) && !s.isExpanded(outer.id,window:c.windowID))
        s.revealInSidebar(second.id,window:c.windowID)
        precondition(!s.isPinnedCollapsed(current.id))
        precondition(s.isExpanded(inner.id,window:c.windowID) && s.isExpanded(outer.id,window:c.windowID))
        precondition(secondPage.loads.isEmpty && s.item(second.id)?.tab?.savedURL == deepHome)
        c.resetAllPinnedTabs()
        c.resetAllPinnedTabs()
        precondition(page.loads == [edited,home] && secondPage.loads == [deepHome])
        precondition(ignoredPage.loads.isEmpty && s.item(excluded.id)?.tab?.url == "https://fixture.invalid/other-place")
        s.unpinTab(second.id)
        precondition(!s.isPinned(second.id) && s.item(second.id)?.tab?.url == deepHome)
        precondition(s.item(second.id)?.parentID == current.todayContainerID)
        precondition(s.item(tab.id)?.title == label && s.item(tab.id)?.tab?.customIconKey == icon)
        print("PASS U14 reveal expanded both nested folders and collapsed pins, Reset All twice loaded two away pins once each, Today stayed put and unpin returned the saved address")
        print("PASS U14 Today drop into pins, edit while away, one load for a double-click on the icon, replace with current URL")
    }

    static func favorites(_ c: SampleWindowController) {
        let s = c.store
        let address = "https://fixture.invalid/favorite"
        let away = "https://fixture.invalid/current"
        let tile = s.createTab(url: address)
        s.addToFavorites(tile.id)
        let id = tile.id
        func load() -> SamplePage {
            let page = SamplePage()
            c.app.pages[id] = page
            s.selectTab(id)
            return page
        }
        let page = load()
        s.updateTab(id, url: away)
        let oldRows = s.children(of: s.focusedSpace.todayContainerID).map(\.id)
        c.separateFavorite(id)
        let rows = s.children(of: s.focusedSpace.todayContainerID)
        precondition(rows.first?.tab?.url == away && rows.dropFirst().map(\.id) == oldRows)
        precondition(s.selectedTabID == id && s.item(id)?.tab?.url == address && page.loads.isEmpty)
        precondition(c.app.runtime(for: rows[0].id) === page && c.app.runtime(for: id) == nil)
        let homePage = load()
        homePage.loadURL(address)
        c.closeTab(id, commandW: true)
        precondition(s.selectedTabID != id && c.app.runtime(for: id) === homePage && homePage.loads.count == 1)
        s.selectTab(id)
        s.updateTab(id,url: away)
        c.closeTab(id, commandW: true)
        precondition(s.selectedTabID != id && c.app.runtime(for: id) === homePage && homePage.loads == [address,address])
        precondition(s.item(id)?.tab?.url == address && c.unloaded.isEmpty)
        s.selectTab(id)
        c.closeTab(id, fromItsMenu: true)
        precondition(c.unloaded == [id] && c.app.runtime(for: id) == nil && s.isFavorite(id))
        let audible = load()
        audible.isAudible = true
        c.delayClose = true
        c.closeTab(id, asking: true, commandW: true)
        precondition(!audible.isAudible && c.unloaded == [id,id] && c.app.runtime(for: id) == nil)
        precondition(c.droppedPreviews == [id,id] && s.isFavorite(id) && s.item(id)?.tab?.savedURL == address)
        print("PASS U15 background copy and reset, silent close without reload, one reset away, menu unload and audible unload after simulated confirmation")
    }

    static func main() {
        let env = ProcessInfo.processInfo.environment
        guard let data = env["CRA_DATA_DIR"], let homePath = env["HOME"],
              URL(fileURLWithPath: data).deletingLastPathComponent().lastPathComponent.hasPrefix("pi-sidebar-workflows."),
              URL(fileURLWithPath: homePath).deletingLastPathComponent() == URL(fileURLWithPath: data).deletingLastPathComponent(),
              env["CFFIXED_USER_HOME"] == homePath else { fatalError("Run via the isolated harness") }
        precondition(AppPaths.supportDir.resolvingSymlinksInPath().path == URL(fileURLWithPath: data).resolvingSymlinksInPath().path)
        let store = AppComposition(clock: ManualScheduler()).store
        let app = SampleApplication(store)
        let c = SampleWindowController(app)
        app.mainWindows = [c]
        if CommandLine.arguments.last == "create" {
            spaceCreation(c)
            dockAndDelete(c)
            cancelledDrag(c)
            themes(c)
            pins(c)
            favorites(c)
            precondition(store.integrityProblems().isEmpty)
            store.saveAll()
            store.flushSaves()
        } else {
            let measured = store.orderedSpaces[5]
            let studio = store.orderedSpaces.first { $0.title == "Studio" }!
            precondition(store.spaceOrder.count == 80 && measured.title == "Measured" && measured.icon == .symbol("leaf"))
            precondition(measured.theme == dark && studio.theme == light)
            precondition(measured.theme.usesLightMaterial(systemDark: false) == false && studio.theme.usesLightMaterial(systemDark: true))
            let pin = store.children(of: measured.pinnedContainerID).first { $0.title == label }!
            precondition(pin.tab?.savedURL == home && pin.tab?.customIconKey == icon && store.isPinned(pin.id))
            precondition(store.integrityProblems().isEmpty)
            print("PASS U08/U09/U14 independent process reopened all 80 Spaces in order, two saved appearances, pin URL, name and icon")
        }
    }
}
