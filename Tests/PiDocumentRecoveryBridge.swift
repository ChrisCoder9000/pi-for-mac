import AppKit
import CraCore

// The harness supplies a disposable data folder and no browser or network.
enum AppPaths {
    static var supportDir: URL { URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true) }
}
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var main: MainWindow?
    let store = SidebarStore()
}
@MainActor final class MainWindow {
    var window: NSWindow?
    let isIncognito = false
    var focusedSpaceID = UUID()
    func showToast(_ message: String) {}
}
@MainActor final class SidebarStore {
    let profiles = [BrowserProfile(id: UUID(), name: "Synthetic")]
    func profile(_ id: UUID?) -> BrowserProfile? { profiles.first { $0.id == id } }
    func profileID(space: UUID) -> UUID? { nil }
    func profileDirectoryName(space: UUID) -> String { "Test" }
    func profileName(_ id: UUID?) -> String { "Test" }
}
@MainActor enum EaselFiles {
    static var folder: URL { AppPaths.supportDir.appendingPathComponent("Easels", isDirectory: true) }
    static func store(_ id: UUID) -> JSONStore<Easel> { JSONStore("Easels/" + id.uuidString + ".json") }
    static func listChanged() {}
    static func all() -> [(id: UUID, title: String, edited: Date)] { [] }
    static func current(_ id: UUID) -> Easel { Easel(id: id) }
}
final class JSONStore<T: Codable> {
    let url: URL
    init(_ name: String) { url = AppPaths.supportDir.appendingPathComponent(name) }
    func load(or make: () -> T) -> T { make() }
    func save(_ value: T) { _ = saveNow(value) }
    func saveNow(_ value: T) -> Bool {
        do { try JSONEncoder().encode(value).write(to: url); return true } catch { return false }
    }
}

@MainActor final class DownloadHistory {
    static let shared = DownloadHistory()
    typealias Entry = DownloadList.Entry
    var entries = [Entry]()
    let file = JSONStore<[Entry]>("downloads.json")
}
