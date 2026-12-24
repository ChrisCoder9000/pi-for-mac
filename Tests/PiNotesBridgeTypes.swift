// Narrow compile-only seams for the PiNotes/CraEngine bridge. The app target
// provides its real page factory, sidebar and windows. This file is never linked.
import AppKit
import CraEngine

@MainActor protocol NativePage: AnyObject { func owns(_ url: String) -> Bool }
@MainActor enum PageEngines {
    static var isNativePage: ((String) -> Bool)?
    static var nativePage: ((NSRect, String, CraBrowserDelegate?, Bool, String?) -> CraBrowser?)?
}
enum AppPaths { static var supportDir: URL { fatalError() } }
@MainActor final class AppDelegate {
    var main: MainWindowController! { fatalError() }
    var store: CompileOnlyStore { fatalError() }
}
@MainActor final class MainWindowController {
    var focusedSpaceID: UUID { fatalError() }
    var windowID: UUID { fatalError() }
    var isIncognito: Bool { fatalError() }
    var currentBrowser: CraBrowser? { fatalError() }
    var selectedTabID: UUID? { fatalError() }
    func showToast(_ value: String) {}
    func refresh() {}
}
struct CompileOnlyTab {
    struct Contents { let url: String }
    let id: UUID
    let tab: Contents?
}
@MainActor final class CompileOnlyStore {
    var splitPaneLimit: Int { fatalError() }
    func paneTabIDs(for id: UUID) -> [UUID] { fatalError() }
    func profileID(space: UUID) -> UUID? { fatalError() }
    func profileID(path: String?) -> UUID? { fatalError() }
    func profileName(_ id: UUID?) -> String { fatalError() }
    func profilePath(profile: UUID?) -> String? { fatalError() }
    func profilePath(space: UUID) -> String? { fatalError() }
    func profilePath(item: UUID) -> String? { fatalError() }
    func visibleTabs(in space: UUID) -> [CompileOnlyTab] { fatalError() }
    func selectTab(_ id: UUID?, window: UUID?) {}
    func createTab(url: String, title: String = "", select: Bool = true, window: UUID?) -> CompileOnlyTab { fatalError() }
    func addEmptyPane(nextTo: UUID, url: String, title: String, window: UUID?) -> CompileOnlyTab? { fatalError() }
}
