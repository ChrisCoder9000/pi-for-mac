import AppKit
import CraCore

// Production frame assignments use these lightweight controls. The measurements
// cover layout and the native layer model, without a screen or window server.
class SidebarGlyphButton {
    weak var superview: TestHeader?
    let size: CGSize
    let layer = CALayer()
    var glyphDrop: CGFloat = 0
    var frame: CGRect {
        get { layer.frame }
        set { layer.frame = newValue }
    }
    init(side: CGFloat, scale: CGFloat) {
        size = CGSize(width: side,height: side)
        layer.contentsScale = scale
        roundSidebarButton(layer)
    }
}
final class DevMenuChevron: SidebarGlyphButton {}
final class TestPill { var frame = NSRect.zero }
final class TestHeader {
    var bounds = CGRect.zero
    let pill = TestPill()
    let fullscreen: Bool, scale: CGFloat, compact: Bool
    var rowButtons = [SidebarGlyphButton]()
    var chevron: AnyObject?
    let navRow: Bool, devNav: Bool
    var narrow = false, narrowWidth = false, toggleShown = false
    var floatingSidebarPanel: Bool?

    init(scale: CGFloat, floating: Bool, fullscreen: Bool, toolbar: Bool, split: Bool, developer: Bool) {
        self.scale = scale
        compact = !toolbar
        self.fullscreen = fullscreen
        floatingSidebarPanel = floating ? true : nil
        devNav = developer
        navRow = SidebarHeaderLayout.titleRowButtons(toolbarShown: toolbar, splitShown: split, developerMode: developer) == .navigation
        apply()
    }
    func apply() {
        narrowWidth = SidebarHeaderLayout.isNarrow(width: bounds.width)
        narrow = (navRow || devNav) && narrowWidth
        toggleShown = !narrow
        let count = (toggleShown ? 1 : 0) + (navRow || devNav ? 3 : 0)
        rowButtons = (0..<count).map { _ in
            let b = SidebarGlyphButton(side: narrowWidth ? 28 : 32,scale: scale)
            b.superview = self
            return b
        }
        chevron = devNav && !narrow ? DevMenuChevron(side: 14,scale: scale) : nil
    }
    func verify(_ width: Int) {
        bounds = NSRect(x: 0,y: 0,width: width,height: 100)
        layout()
        var buttons = rowButtons
        if let chevron = chevron as? DevMenuChevron { buttons.append(chevron) }
        let frames = buttons.map(\.frame)
        precondition(toggleShown == (!(navRow || devNav) || width >= 212))
        precondition(zip(frames,frames.dropFirst()).allSatisfy { $0.maxX <= $1.minX })
        for b in buttons {
            precondition(b.layer.cornerRadius == 6 && b.layer.cornerCurve == .continuous)
            precondition(bounds.contains(b.frame))
            let r = b.frame
            for edge in [r.minX,r.minY,r.maxX,r.maxY] { precondition((edge * scale).rounded() == edge * scale) }
        }
        if navRow || devNav {
            let margin: CGFloat = width < 212 && floatingSidebarPanel != nil ? 4 : 6
            precondition(frames.last!.maxX == CGFloat(width) - margin)
            if width < 212 {
                precondition(frames.count == 3 && frames.allSatisfy { $0.width == 28 && $0.height == 28 })
                precondition(frames[0].minX >= 74 && frames[0].maxX == frames[1].minX && frames[1].maxX == frames[2].minX)
            } else {
                precondition(frames[0].maxX + 2 <= frames[1].minX)
            }
        }
        if compact {
            precondition(pill.frame == CGRect(x: 8,y: 46,width: CGFloat(width)-16,height: 36))
            precondition(TestPill.arcCorner == 12 && frames.allSatisfy { $0.maxY < pill.frame.minY })
        }
    }
}

@main
struct PiSidebarGeometryTests {
    static func main() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var frames = 0
        for scale: CGFloat in [1,2] {
            for floating in [true,false] {
                for fullscreen in [true,false] {
                    for (toolbar,split,dev) in [(false,false,false),(true,false,false),(false,true,false),(false,false,true),(true,false,true)] {
                        let head = TestHeader(scale: scale, floating: floating, fullscreen: fullscreen,
                                              toolbar: toolbar, split: split, developer: dev)
                        for width in Array(164...500) + Array((164...500).reversed()) {
                            head.verify(width)
                            frames += 1
                        }
                    }
                }
            }
            precondition(SidebarRowLook.titleTop(12,scale: scale) == (scale == 1 ? 11 : 12))
        }
        precondition(frames == 26960)
        precondition(CraMetrics.tabFillCorner == 12 && CraMetrics.tileCorner == 12)
        precondition(CraMetrics.rowHeight - 2*TabSize.fillInset == 36)
        for step in (0...2300) {
            let raw = Double(step)/4
            let edge = SidebarWidth.edge(SidebarWidth.clamped(raw),swiping: false)
            precondition(edge.rounded() == edge && (164...500).contains(edge))
        }
        precondition(SidebarResize.doubleClickWidth == 228)
        CATransaction.commit()
        print("PASS U04 \(frames) header layouts, 164–500 pt both ways at 1× and 2×, docked and floating, normal and full-screen, five toolbar modes")
        print("PASS U04 controls aligned and disjoint, address 36 pt, continuous button corners 6 pt, row and tile corners 12 pt")
        print("PASS U04 2301 fractional widths clamped to whole points at rest, reset to 228 pt")
    }
}
