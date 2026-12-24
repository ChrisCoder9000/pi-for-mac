import AppKit
import CraCore

// Fake page capabilities exercise the actual MainWindowController sharing
// methods. No WebContents, call, screen, camera or microphone is opened.
private final class Page {
    var isClosed = false
    var isBeingShared = false
    var canShareInstead = false
    var accepted = false
    var requests = 0
    func shareInstead() -> Bool { requests += 1; return accepted }
}
private struct Runtime {
    let browser: Page
    var discarded = false
}
private final class Pages {
    var runtimes: [UUID: Runtime] = [:]
    func runtime(for id: UUID) -> Runtime? { runtimes[id] }
}
private final class Marks {
    var sharedTabIDs = Set<UUID>()
    var shareInsteadTabIDs = Set<UUID>()
}
private final class Selection {
    var selected: UUID?
    func selectTab(_ tab: UUID, window: UUID) { selected = tab }
}
private final class Application {
    var mainWindows: [Window] = []
}
@MainActor
private final class Window {
    let app: Application
    let browsers = Pages()
    let sidebarUI = Marks()
    let shell = Marks()
    let store = Selection()
    let windowID = UUID()
    var refusal: String?
    func showToast(_ message: String) { refusal = message }
    init(_ app: Application) { self.app = app }
}

@main
enum PiTabSharingTests {
    @MainActor static func main() {
        let app = Application()
        let left = Window(app), right = Window(app)
        app.mainWindows = [left, right]
        let first = UUID(), second = UUID(), unrelated = UUID()
        let a = Page(), b = Page(), c = Page()
        left.browsers.runtimes[first] = .init(browser: a)
        right.browsers.runtimes[second] = .init(browser: b)
        left.browsers.runtimes[unrelated] = .init(browser: c)
        a.isBeingShared = true
        b.canShareInstead = true
        left.browserManagerTabSharingChanged()
        for w in app.mainWindows {
            precondition(w.sidebarUI.sharedTabIDs == [first])
            precondition(w.shell.sharedTabIDs == [first])
            precondition(w.sidebarUI.shareInsteadTabIDs == [second])
        }
        precondition(a.requests == 0 && b.requests == 0 && c.requests == 0)
        left.shareTabInstead(first)
        left.shareTabInstead(unrelated)
        precondition(a.requests == 0 && c.requests == 0)
        left.shareTabInstead(second)
        precondition(b.requests == 1 && left.store.selected == nil && left.refusal != nil)
        b.accepted = true
        left.shareTabInstead(second)
        precondition(b.requests == 2 && left.store.selected == second)
        // The engine has not reported its change yet. A successful request
        // alone cannot move the ring or declare that sharing has stopped.
        precondition(right.shell.sharedTabIDs == [first])
        a.isBeingShared = false
        a.canShareInstead = true
        b.isBeingShared = true
        b.canShareInstead = false
        right.browserManagerTabSharingChanged()
        for w in app.mainWindows {
            precondition(w.shell.sharedTabIDs == [second] && w.sidebarUI.shareInsteadTabIDs == [first])
        }
        print("PASS  Explicit, engine-approved switch across windows, no navigation on refusal or optimistic marks")

        // Ambiguous ownership during a cross-window move must fail closed.
        let other = Page()
        other.canShareInstead = true
        right.browsers.runtimes[first] = .init(browser: other)
        right.syncTabSharing()
        precondition(left.sidebarUI.shareInsteadTabIDs.isEmpty)
        left.shareTabInstead(first)
        precondition(a.requests == 0 && other.requests == 0)
        right.browsers.runtimes[first] = nil
        a.canShareInstead = false
        b.isBeingShared = false
        left.browserManagerTabSharingChanged()
        for w in app.mainWindows {
            precondition(w.sidebarUI.sharedTabIDs.isEmpty && w.shell.sharedTabIDs.isEmpty)
        }
        b.isBeingShared = true
        right.syncTabSharing()
        b.isClosed = true
        left.syncTabSharing()
        precondition(right.sidebarUI.sharedTabIDs.isEmpty && left.shell.sharedTabIDs.isEmpty)
        b.isClosed = false
        right.browsers.runtimes[second]?.discarded = true
        left.syncTabSharing()
        precondition(right.shell.sharedTabIDs.isEmpty)
        right.browsers.runtimes[second] = nil
        left.syncTabSharing()
        precondition(right.sidebarUI.sharedTabIDs.isEmpty && left.shell.sharedTabIDs.isEmpty)
        print("PASS  Duplicate ownership refusal, stop, closed page, discard and removal clear both windows")

        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let host = NSView(frame: CGRect(x: 0, y: 0, width: 120, height: 40))
        host.wantsLayer = true
        let persistent = CALayer()
        host.layer?.addSublayer(persistent)
        let marks = PiSharingRings()
        let pane = CGRect(x: 60, y: 0, width: 60, height: 40)
        marks.update(on: host, frames: [pane], radius: 8)
        let ring = host.layer!.sublayers!.last!
        precondition(ring.frame == pane && ring.borderWidth == TabSharing.ringWidth)
        marks.update(on: host, frames: [], radius: 8)
        precondition(ring.superlayer == nil && persistent.superlayer === host.layer)
        marks.update(on: host, frames: [host.bounds], radius: 11, resize: true)
        marks.clear()
        precondition(host.layer!.sublayers?.count == 1)
        print("PASS  Offscreen AppKit pane and player overlays clear without removing existing layers")
    }
}
