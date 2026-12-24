import AppKit
import CraCore

// The local executable supplies fake windows, storage and preferences. Production
// handlers receive real in-memory NSEvents but never post them to the window server.
enum NSApp { static var delegate: AnyObject? }
enum CraLog { static func note(_ text: String) {} }
enum NSWorkspace {
    final class Sample { var accessibilityDisplayShouldReduceMotion = false }
    static let shared = Sample()
}
enum UserDefaults {
    final class Sample {
        var still = false
        func bool(forKey key: String) -> Bool { key == "PiStillSidebar" && still }
    }
    static let standard = Sample()
}
enum FavoritePreviewCard {
    static let shared = FavoritePreviewCard.TypeStub()
    struct TypeStub { func cancel(_ item: SampleFavorite) {} }
}

struct SamplePage {
    var url: String
    var savedURL: String
}
struct SampleItem {
    var tab: SamplePage?
    var isEmptyTab: Bool { tab == nil }
}
final class SampleList {
    let windowID = UUID(), space = UUID()
    let open = UUID(), second = UUID(), pin = UUID(), tile = UUID(), other = UUID()
    var store: SampleList { self }
    var ui: SampleList { self }
    var actions: SampleList { self }
    var iconWentBack: UUID?, tabBeforePress: UUID?, draggingID: UUID?, keyboardFocusID: UUID?, renamingID: UUID?
    var selected: UUID?
    var state = SidebarRowPicks.State()
    var calls: [String] = []
    var pages: [UUID:SamplePage] = [:]
    init() {
        selected = open
        keyboardFocusID = open
        for id in [open,second,pin,tile,other] {
            pages[id] = SamplePage(url: "https://example.invalid/" + id.uuidString,
                                   savedURL: "https://example.invalid/original")
        }
    }
    func item(_ id: UUID) -> SampleItem? { pages[id].map { SampleItem(tab: $0) } }
    func selectedTabID(window: UUID) -> UUID? { precondition(window == windowID); return selected }
    func selectTab(_ id: UUID, window: UUID) { precondition(window == windowID); calls.append("select"); selected = id }
    func spaceID(ofItem id: UUID, window: UUID? = nil) -> UUID? { space }
    func focusedSpaceID(window: UUID) -> UUID { space }
    var dragged: [UUID] = []
    func closeGroup(for id: UUID) -> [UUID] {
        guard state.picks.contains(id) else { return [id] }
        return SidebarRowPicks.acted(state.picks, order: [pin, open, second, other]) { _ in [] }
    }
    func outsideShownSplit(_ id: UUID) -> Bool { false }
    func beginDrag(_ id: UUID, from row: SampleRow, event: NSEvent) {
        draggingID = id
        dragged = closeGroup(for: id)
    }
    func clearPicks(anchor: UUID? = nil) { state = .init(anchor: anchor); calls.append("clear") }
    func separateFavorite(_ id: UUID) { calls.append("separate favorite") }
    func resetPinnedTab(_ id: UUID) { calls.append("reset") }
    func separatePinnedTab(_ id: UUID) { calls.append("separate pin") }
    func dropPeeks(_ id: UUID) { calls.append("drop") }
    func openPinnedTabInToday(_ id: UUID, modified: Bool, window: UUID) -> Bool { false }
    func performAction(_ name: String) { calls.append(name) }
    func pick(_ id: UUID, range: Bool, in store: SampleList) {
        let rows = [pin, open, second, other].map { SidebarRowPicks.Row(id: $0, pinned: $0 == pin) }
        state = SidebarRowPicks.click(id, range: range, rows: rows, state: state, open: selected)
    }
}

final class MainWindowController {
    let store = SampleList()
    var windowID: UUID { store.windowID }
    let isIncognito: Bool
    unowned let app: AppDelegate
    init(_ app: AppDelegate, privateMode: Bool) { self.app = app; isIncognito = privateMode }
}
final class AppDelegate {
    var mainWindows: [MainWindowController] = []
    enum Output: Equatable { case little(String, UUID?, UUID), peek(String, UUID, UUID) }
    var recorded: [Output] = []
    func openPeek(url: String, over host: MainWindowController, fromTab: UUID) -> Bool {
        recorded.append(.peek(url, host.windowID, fromTab)); return true
    }
    func openLittleWindow(url: String, space: UUID?, fromTab: UUID) {
        recorded.append(.little(url, space, fromTab))
    }
}
class SampleControl {
    var pushed = false
    func push(in down: Bool) { pushed = down }
    func convert(_ point: NSPoint, from: NSView?) -> NSPoint { point }
}
final class SampleRow: SampleControl {
    struct Model {
        var id: UUID
        var navigatedAway: Bool
        var opensInToday: Bool
        var editing = false
    }
    var model: Model?
    var list: SampleList?
    var press: (event: NSEvent, point: NSPoint)?
    var actedOnPress = false
    let pressRow = SidebarRowPress.Row.tab
    let iconRegion = CGRect(x: 0, y: 0, width: 20, height: 24)
    var canReset: Bool { model?.navigatedAway == true }
    func dragItemID(at point: NSPoint) -> UUID? { model?.id }
    func commitRename() { preconditionFailure("unexpected rename") }
    func setOverIcon(_ value: Bool) {}
}
final class SampleFavorite: SampleControl {
    struct Cell { let id: UUID }
    struct Model { var cells: [Cell] }
    var model: Model?
    var itemID = UUID()
    var grid: SampleList?
    var press: NSEvent?
    func cellIndex(at point: NSPoint) -> Int { point.x < 20 ? 0 : 1 }
}

// Return a deliberately different displayed value during in-flight reversal.
final class InFlightLayer: CALayer {
    var displayed: InFlightLayer?
    override func presentation() -> Self? { displayed as? Self }
}

@main
struct PiSidebarInteractionTests {
    static func event(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags, _ click: Int, x: CGFloat = 12) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 11), modifierFlags: flags, timestamp: 2,
                           windowNumber: 0, context: nil, eventNumber: 1, clickCount: click, pressure: 1)!
    }

    static func send(_ view: SampleControl, _ flags: NSEvent.ModifierFlags, count: Int = 1, travel: CGFloat = 0) {
        let down = event(.leftMouseDown,flags,count)
        let dragged = event(.leftMouseDragged,flags,count,x: 12 + travel)
        let up = event(.leftMouseUp,flags,count,x: 12 + travel)
        if let row = view as? SampleRow {
            row.mouseDown(with: down)
            if travel > 0 { row.mouseDragged(with: dragged) }
            row.mouseUp(with: up)
            precondition(row.press == nil)
        } else if let tile = view as? SampleFavorite {
            tile.mouseDown(with: down)
            if travel > 0 { tile.mouseDragged(with: dragged) }
            tile.mouseUp(with: up)
            precondition(tile.press == nil)
        }
        precondition(!view.pushed)
    }

    static func clickRouting() {
        let app = AppDelegate()
        NSApp.delegate = app
        defer { NSApp.delegate = nil }
        var dispatched = 0, cancelled = 0
        for incognito in [false, true] {
            let source = MainWindowController(app, privateMode: incognito)
            let decoy = MainWindowController(app, privateMode: !incognito)
            // An unrelated window is first. Dispatch has to use the row's owner.
            app.mainWindows = [decoy, source]
            let list = source.store
            let row = SampleRow()
            row.list = list
            let tile = SampleFavorite()
            tile.grid = list
            tile.itemID = list.tile
            for kind in ["Today","Pin","Pin opening in Today","Favorite","Favorite pane"] {
                let favorite = kind.hasPrefix("Favorite")
                let id = favorite ? list.tile : (kind == "Today" ? list.second : list.pin)
                let control: SampleControl = favorite ? tile : row
                row.model = .init(id: id, navigatedAway: id == list.pin, opensInToday: kind == "Pin opening in Today")
                tile.model = kind == "Favorite pane" ? .init(cells: [.init(id: id), .init(id: list.other)]) : nil
                tile.itemID = kind == "Favorite pane" ? list.other : id
                let url = list.pages[id]!.url
                let expected: AppDelegate.Output = incognito ? .peek(url,source.windowID,id) : .little(url,list.space,id)
                list.state = .init(picks: [list.open, list.other], anchor: list.other)
                let picks = list.state
                for flags: NSEvent.ModifierFlags in [[.option,.command],[.option,.command,.capsLock]] {
                    for travel: CGFloat in [0, 3, 3.25] {
                        app.recorded.removeAll()
                        list.draggingID = nil
                        send(control, flags, travel: travel)
                        if travel > 3 {
                            precondition(app.recorded.isEmpty && list.draggingID == (favorite ? tile.itemID : id))
                            cancelled += 1
                        } else {
                            precondition(app.recorded == [expected] && list.draggingID == nil)
                            send(control, flags, count: 2)
                            precondition(app.recorded == [expected])
                            dispatched += 1
                        }
                        precondition(list.selected == list.open && list.state == picks && list.calls.isEmpty)
                        precondition(list.keyboardFocusID == list.open && list.renamingID == nil && list.pages[id]?.url == url)
                    }
                }
                app.recorded.removeAll()
                app.mainWindows = [decoy]
                send(control, [.option,.command])
                precondition(app.recorded.isEmpty)
                app.mainWindows = [decoy,source]
                if incognito {
                    for blocked in ["about:blank", "file:///test", "pi://note/internal", "https:///"] {
                        list.pages[id]?.url = blocked
                        send(control, [.option,.command])
                        precondition(app.recorded.isEmpty && list.selected == list.open)
                    }
                    list.pages[id]?.url = url
                }
            }
            list.state = .init()
            row.model = .init(id: list.second, navigatedAway: false, opensInToday: false)
            send(row, [.command])
            precondition(list.state.picks == [list.open,list.second])
            row.model?.id = list.other
            send(row, [.command])
            precondition(list.state.picks == [list.open,list.second,list.other])
            send(row, [.command])
            precondition(list.state.picks == [list.open,list.second])
            precondition(list.selected == list.open && app.recorded.isEmpty)
            // A plain Shift-click extends from the open tab. Crossing the pin divider
            // stops the range. Starting a drag must leave the whole selection intact.
            list.state = .init()
            send(row, [.shift])
            precondition(list.state.picks == [list.open, list.second, list.other])
            let selection = list.state
            row.model?.id = list.second
            send(row, [], travel: 4)
            precondition(list.dragged == [list.open,list.second,list.other] && list.state == selection)
            precondition(list.selected == list.open && app.recorded.isEmpty)
            row.model?.id = list.pin
            send(row, [.shift])
            precondition(list.state.picks == [list.open] && app.recorded.isEmpty)
            // Positive control. A plain click does change the selected tab.
            row.model?.id = list.second
            send(row, [])
            precondition(list.selected == list.second && list.state.picks.isEmpty)
        }
        print("PASS U03 \(dispatched) single dispatches with second-click suppression, \(cancelled) drag cancellations")
        print("PASS U03 Today, pin, open-in-Today pin, Favorite and Favorite pane in both window types")
        print("PASS U03 source window lookup, missing owner, private URL guard, selection preservation and Command-click toggles")
        print("PASS U13 Shift range, section boundary, drag-start selection and order, plain-click control")
    }

    @MainActor static func reversals() {
        let fades: [(SidebarHoverFade, TimeInterval)] = [(.field, 0.15), (.button, 0.15), (.tabRowButton, 0.10), (.space, 0.25)]
        let clear = CGColor(red: 0, green: 0, blue: 0, alpha: 0)
        let ink = CGColor(red: 0.15, green: 0.50, blue: 0.75, alpha: 0.6)
        var shadeCases = 0, pressCases = 0
        let key = SidebarHoverFade.key
        for scale: CGFloat in [1,2] {
            for mode in ["animated","accessibility","sidebar"] {
                for (kind,duration) in fades {
                    for progress: CGFloat in [0.02,0.25,0.50,0.75,0.98] {
                        for entering in [false,true] {
                            // The underlying model has already reached its final shade. The composited
                            // frame is still partway through the old animation when direction changes.
                            let layer = InFlightLayer()
                            let frame = InFlightLayer()
                            layer.contentsScale = scale
                            layer.backgroundColor = entering ? ink : clear
                            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false
                            UserDefaults.standard.still = false
                            SidebarHoverFade.fill(entering ? clear : ink, on: layer, fade: kind)
                            precondition(layer.animation(forKey: key) != nil)
                            let visible = ink.copy(alpha: ink.alpha * progress)!
                            frame.backgroundColor = visible
                            layer.displayed = frame
                            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = mode == "accessibility"
                            UserDefaults.standard.still = mode == "sidebar"
                            let target = entering ? ink : clear
                            SidebarHoverFade.fill(target, on: layer, fade: kind)
                            precondition(layer.backgroundColor == target)
                            if mode == "animated" {
                                let change = layer.animation(forKey: key) as! CABasicAnimation
                                precondition(change.keyPath == "backgroundColor" && change.duration == duration)
                                precondition((change.fromValue as! CGColor) == visible)
                                let end = change.toValue as! CGColor
                                precondition(end == (entering ? ink : ink.copy(alpha: 0)!))
                            } else {
                                precondition(layer.animation(forKey: key) == nil)
                            }
                            shadeCases += 1
                        }
                    }
                }
                for size: CGFloat in [24,28,32,47] {
                    for anchor in [CGPoint.zero,CGPoint(x: 0.5,y: 0.5),CGPoint(x: 1,y: 0)] {
                        for progress: CGFloat in [0.15,0.5,0.85] {
                            let layer = InFlightLayer()
                            let frame = InFlightLayer()
                            layer.contentsScale = scale
                            layer.bounds = CGRect(x: 0,y: 0,width: size,height: size)
                            layer.anchorPoint = anchor
                            layer.position = CGPoint(x: 81,y: 29)
                            let location = layer.position
                            let center = CGPoint(x: (0.5 - anchor.x) * size, y: (0.5 - anchor.y) * size)
                            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false
                            UserDefaults.standard.still = false
                            SidebarPressFill.scaleButton(layer,pressed: true,animated: true)
                            let scaled = CATransform3DGetAffineTransform(layer.transform)
                            precondition(abs(scaled.a - 0.93) < 0.00001 && abs(scaled.d - 0.93) < 0.00001)
                            let displayedCenter = center.applying(scaled)
                            precondition(hypot(displayedCenter.x-center.x,displayedCenter.y-center.y) < 0.00001)
                            precondition(layer.position == location && layer.anchorPoint == anchor)
                            let shownScale = 1 - 0.07 * progress
                            let halfway = CGAffineTransform(translationX: center.x * (1-shownScale), y: center.y * (1-shownScale))
                                .scaledBy(x: shownScale,y: shownScale)
                            frame.transform = CATransform3DMakeAffineTransform(halfway)
                            layer.displayed = frame
                            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = mode == "accessibility"
                            UserDefaults.standard.still = mode == "sidebar"
                            SidebarPressFill.scaleButton(layer,pressed: false,animated: true)
                            precondition(CATransform3DIsIdentity(layer.transform) && layer.position == location && layer.anchorPoint == anchor)
                            if mode == "animated" {
                                let change = layer.animation(forKey: "transform") as! CABasicAnimation
                                let from = (change.fromValue as! NSValue).caTransform3DValue
                                precondition(CATransform3DEqualToTransform(from, frame.transform))
                                precondition(change.duration == 0.15)
                                precondition(CATransform3DIsIdentity((change.toValue as! NSValue).caTransform3DValue))
                            } else {
                                precondition(layer.animation(forKey: "transform") == nil && layer.movingKeyPaths.isEmpty)
                            }
                            pressCases += 1
                        }
                    }
                }
            }
        }
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false
        UserDefaults.standard.still = false
        precondition(shadeCases == 240 && pressCases == 216)
        print("PASS U05/R09 \(shadeCases) hover reversals, \(pressCases) press releases at 1× and 2× layer scales")
        print("PASS U05/R09 displayed shade and transform continuity, fixed center and cleanup on both reduced motion controls")
    }

    @MainActor static func main() {
        clickRouting()
        reversals()
    }
}
