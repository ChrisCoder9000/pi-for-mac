import AppKit
import CraCore
@MainActor class PiShareTestWindow {
    var isIncognito = false
    var focusedSpaceID: UUID { UUID() }
    func showToast(_ value: String) {}
}
@MainActor class PiShareTestStore { func profileID(space: UUID) -> UUID? { nil } }
@MainActor class AppDelegate: NSObject, NSApplicationDelegate { var main: PiShareTestWindow?; var store = PiShareTestStore() }
@MainActor enum EaselFiles {
    static var folder: URL { URL(fileURLWithPath: "/tmp/unused") }
    static func all() -> [(id: UUID, title: String, edited: Date)] { [] }
    static func current(_ id: UUID) -> Easel { Easel(id: id) }
}
@MainActor enum AppPaths { static var supportDir: URL { URL(fileURLWithPath: "/tmp/unused") } }
