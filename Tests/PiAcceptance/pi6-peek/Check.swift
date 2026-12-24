import AppKit
import CraCore

struct SystemAppearance {
    static let shared = SystemAppearance()
    let isDark = false
}
enum FloatingSidebarController { static let inWindow = true }
final class ArcTooltipAnchorView {
    var text = ""
    var keys: [String] = []
    static func attach(to: NSView, help: String) -> ArcTooltipAnchorView? { nil }
}
enum SidebarSymbols {
    static func image(_ name: String, size: CGFloat, weight: NSFont.Weight) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: weight))
    }
}
@main @MainActor enum Check {
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let observe = CommandLine.arguments.dropFirst().first == "--observe"
        var failures = 0
        for width: CGFloat in [420,480,540,640,710,720,850,1220] {
            let frame = NSRect(x:-10000,y:-10000,width:width,height:420)
            let w = NSWindow(contentRect:frame, styleMask:.borderless, backing:.buffered,defer:false)
            w.isReleasedWhenClosed = false
            let root = w.contentView!
            root.wantsLayer = true
            let controls = zip(PeekControl.allCases,["xmark","arrow.up.right","rectangle.split.2x1"])
            let panel = PeekControlsPanel(buttons: controls.map { name, icon in
                .init(control:name, symbol:icon, help:name.rawValue, run:{})
            })
            let host = PeekInWindowHost(panel.contentView!,level:.controls,panel:panel)
            panel.inWindowHost = host
            host.attach(to:w)
            let card = PeekLayout.card(in: PeekLayout.area(window: w.frame.size,contentMinX:211))
            let buttons = PeekLayout.buttons(beside:card)
            panel.place(buttons.map{ w.convertToScreen($0) },theme:.firstSpace)
            root.layoutSubtreeIfNeeded()
            guard !panel.isVisible && !w.isVisible && host.content.subviews.count == 3 else { exit(3) }
            for (i,v) in host.content.subviews.enumerated() {
                let rect = v.convert(v.bounds,to:root)
                let available = rect.intersection(root.bounds)
                let center = NSPoint(x:rect.midX,y:rect.midY)
                let hit = root.hitTest(center)
                let visible = v.bounds.intersection(v.visibleRect)
                guard rect == buttons[i], visible.width == available.width, let layer = v.layer else { exit(2) }
                // Compare the actual round face to the portion AppKit can draw. A
                // rectangular shadow margin alone does not demonstrate clipping.
                let cols = Int(rect.width*2), rows = Int(rect.height*2)
                let ctx = CGContext(data:nil,width:cols,height:rows,bitsPerComponent:8,bytesPerRow:cols*4,
                                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.scaleBy(x:2,y:2)
                layer.render(in:ctx)
                let data = ctx.data!.assumingMemoryBound(to:UInt8.self)
                var clipped = 0, whole = 0
                for y in 0..<rows {
                    for x in 0..<cols where data[(y*cols+x)*4+3] >= 240 {
                        whole += 1
                        if x >= Int(visible.width*2) { clipped += 1 }
                    }
                }
                print("U28",width,PeekControl.allCases[i].rawValue,"frame",rect,"visible",visible,"opaque pixels lost at 2x",clipped,"of",whole,"center hit",hit === v)
                guard whole > 1000 else { exit(4) }
                if hit !== v || clipped > 0 || !root.bounds.contains(rect) { failures += 1 }
            }
        }
        print("U28 •", failures, "of 24 buttons clipped")
        if failures > 0 && !observe { exit(5) }
    }
}
