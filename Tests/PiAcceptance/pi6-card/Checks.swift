import AppKit
import SwiftUI
import CraCore

struct SystemAppearance {
    static let shared = SystemAppearance()
    let isDark = false
}
enum ReduceMotion { static let overlays = false }
enum FolderPreviewMetrics { static let windowInset: CGFloat = 2, gapFromSidebar: CGFloat = 2 }
enum CraLog { static func note(_ text: String) { print(text) } }
extension NSWindow {
    var takesHoverPanels: Bool { true }
    var sidebarSide: SidebarSide { .left }
}
@main @MainActor enum Check {
    static func check(_ condition: Bool, _ why: String) {
        if !condition { print("FAIL",why); exit(1) }
    }
    static func wait(_ time: Double) async { try? await Task.sleep(nanoseconds: UInt64(time*1e9)) }
    static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let parent = NSWindow(contentRect: .init(x:-20000,y:-20000,width:730,height:580),
                              styleMask:.borderless, backing:.buffered,defer:false)
        parent.isReleasedWhenClosed = false
        let tile = NSView(frame:.init(x:10,y:440,width:50,height:42))
        parent.contentView!.addSubview(tile)
        let root = "https://linear.app/"
        let pages = (1...3).map { RecentPagesPreview.Page(title: "Project \($0)",url: root+"project/\($0)",lastVisit:Date()) }
        var shown = [String](), requestTimes = [TimeInterval]()
        let target = FavoritePreviewCard.Target(favorite:root,profilePath:"QA",open:{shown.append($0)},openNewTab:{_ in exit(4)},recentPages:{
            requestTimes.append(ProcessInfo.processInfo.systemUptime)
            return pages
        })
        let card = FavoritePreviewCard.shared
        card.hover(tile,target:target)
        await wait(0.06)
        card.leave(tile)
        await wait(0.31)
        check(requestTimes.isEmpty && card.inspected == nil,"short hover")
        for i in 1...3 {
            let time = ProcessInfo.processInfo.systemUptime
            card.hover(tile,target:target)
            await wait(0.16)
            check(card.inspected == nil && requestTimes.count == i-1,"preview appeared too soon")
            for _ in 0..<90 where card.inspected == nil { await wait(0.005) }
            guard let panel = card.inspected, let tracking = panel.contentView else { print("FAIL no panel"); exit(2) }
            let start = requestTimes.last! - time
            let visible = ProcessInfo.processInfo.systemUptime - time
            print("Timing", i, start, visible)
            check(start >= 0.245 && start < 0.37 && visible < 0.55, "show delay")
            check(panel.parent === parent && !panel.canBecomeKey && !panel.isVisible,"panel should stay offscreen")
            let bounds = tracking.trackingAreas.first!.rect
            check(bounds.width == 238 && bounds.height > 100,"populated card")
            card.leave(tile)
            await wait(0.045)
            func crossing(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.enterExitEvent(with:type,location:.init(x:bounds.midX,y:bounds.midY), modifierFlags:[], timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber, context:nil,eventNumber:i,trackingNumber:0,userData:nil)!
            }
            tracking.mouseEntered(with:crossing(.mouseEntered))
            await wait(0.23)
            check(card.inspected === panel,"closed during handoff")
            tracking.layoutSubtreeIfNeeded()
            let point = NSPoint(x:bounds.midX,y:bounds.maxY-18-CGFloat(i-1)*37)
            let hit = tracking.hitTest(point)
            check(hit != nil && hit !== tracking,"missing target")
            check(ActionProbe.rows.count == 3,"expected three populated row actions")
            ActionProbe.rows[pages[i-1].url]?()
            ActionProbe.rows.removeAll()
            await wait(0.08)
            check(shown.count == i && shown.last == pages[i-1].url,"row action \(i) produced \(shown)")
            check(card.inspected == nil,"card should close after selection")
        }
        print("PASS U17 • Timed appearance, three row actions after pointer handoff, cancellation and dismissal.")
    }
}

enum ActionProbe {
    static var rows: [String:()->Void] = [:]
    static func save(_ name:String,_ block:@escaping ()->Void)->()->Void {
        rows[name] = block
        return block
    }
}
