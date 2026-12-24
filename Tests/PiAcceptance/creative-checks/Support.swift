import AppKit
import Foundation

// No NSApplication, window, page engine, network, clipboard, account or live store.
// All saved content is isolated under the runner's disposable CRA_DATA_DIR.
enum AppPaths {
    static let supportDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CRA_DATA_DIR"]!)
    static func file(_ item: String) -> URL { supportDir.appendingPathComponent(item) }
}
enum CraLog {
    static func note(_ text: String) {}
    static func fault(_ text: String) { fatalError(text) }
}
enum Perf {
    static func time<T>(_ metric: PerfMetric, _ run: () throws -> T) rethrows -> T { try run() }
    static func time(_ metric: PerfMetric, ms: Int) {}
    static func count(_ metric: PerfCounter, _ name: String) {}
    static func now() -> Int { 0 }
    static func ms(since: Int) -> Int { 0 }
}
@MainActor final class SidebarStore {
    struct Row { let id: UUID; let tab: Page? }
    struct Page { let url: String }
    var rows: [Row] = []
    func allTabs() -> [Row] { rows }
}
@MainActor final class EaselCanvasView {
    var document: Easel
    init(_ easel: Easel) { document = easel }
    var sheetView: EaselCanvasView { self }
    func replace(with e: Easel) { document = e }
    func insert(_ item: Easel.Item) { document.items.append(item) }
}
final class CraBrowser {
    let currentURL = "https://fixture.invalid/article?part=4#row-42"
    let currentTitle = "Numbered article — 42"
    func sendDevToolsMethod(_ method: String, params: String, completion: (String?, String?) -> Void) {
        precondition(method == "Runtime.evaluate" && params.contains("scrollX, scrollY, innerWidth, innerHeight"))
        completion(#"{"result":{"value":[13,410,1200,900]}}"#,nil)
    }
}
@MainActor final class CaptureController {}
@MainActor enum EaselHooks { static var openURL: ((String) -> Void)? }
final class InertText {
    var stringValue = ""
    var font = 0, textColor = 0
    var frame = CGRect.zero
    func removeFromSuperview() {}
}
@MainActor final class Sheet: NSObject {
    var history = EaselHistory()
    var document: Easel
    var picked: [UUID] = []
    var texts: [UUID:InertText] = [:]
    var dragBefore: Easel?
    var needsDisplay = false
    var title = InertText()
    struct Host { func makeFirstResponder(_ sheet: Sheet) {} }
    var window: Host? { nil }
    var changes: [Easel] = []
    init(_ board: Easel) { document = board }
    func confirmLive(_ id: UUID) { fatalError("no live website may open") }
    func setLive(_ on: Bool, for id: UUID) { fatalError() }
    func syncLives() {}
    func addTextField(for item: Easel.Item) {}
    func textFont(_ style: Easel.FontStyle?, size: Double) -> Int { 0 }
    func textColor(of item: Easel.Item) -> Int { 0 }
    func rect(_ frame: Easel.Rect) -> CGRect { .zero }
    func styleTitle() {}
    func placeSizePill() {}
    func onChange(_ value: Easel) { changes.append(value) }
}

enum ToolMode { case normal, developer, hidden }
struct ToolState { let kind: ToolMode }
struct Button { let shortcut: String; let run: () -> Void }
struct ToolbarMenuAction {
    static func item(_ title: String, shortcut: String, _ block: @escaping () -> Void) -> Button {
        .init(shortcut:shortcut,run:block)
    }
}
final class NSMenu {
    var items = [Button]()
    func addItem(_ button: Button) { items.append(button) }
}
final class ToolbarActions {
    var focus: UUID?
    var routed = [(String,UUID?)]()
    func focusPane(_ id: UUID) { focus = id }
    func performAction(_ name: String) { routed.append((name,focus)) }
}
final class FakeToolbar {
    var model = ToolState(kind:.normal)
    var paneTabID: UUID? = UUID()
    var actions = ToolbarActions()
    func copyURL() { fatalError() }
}
