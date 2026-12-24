import AppKit
import CraCore
import QuartzCore

// Production ReduceMotion reads these substitutes in this executable only.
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

// The script compiles the original placeStrip and panel slide setup into these
// fixtures. Count dispatches rather than scheduling actual compositor work.
final class SamplePager {
    let bounds = CGRect(x: 0, y: 0, width: 228, height: 900)
    var ui: SamplePager { self }
    var spaceSwipe: CGFloat = 0
    var placedIndex = 0, placedWidth: CGFloat = 0, placedSwipe: CGFloat = 0
    var pendingVelocity: Double = 0
    struct Target { var index: Int }
    var settling: Target?
    var ownSettle: Int?
    var offset: CGFloat = 0
    var landed: [Int] = [], animations = 0
    func place(index: Int, offset: CGFloat) { self.offset = offset }
    func stopSettle() { settling = nil }
    func finishSettle() {
        landed.append(settling?.index ?? placedIndex)
        ownSettle = nil
        offset = 0
    }
    func settle(index: Int, from x: CGFloat) {
        animations += 1
        settling = Target(index: index)
        ownSettle = animations
    }
}

final class SamplePanel {
    let layer: CALayer? = CALayer()
    var slider: SamplePanel { self }
    var animated = false, shadows = 0, stops = 0, lights = 0
    var frame = CGRect.zero
    func slideFrame(shown: Bool) -> CGRect {
        CGRect(x: shown ? 0 : -228, y: 0, width: 228, height: 900)
    }
    func placeShadow() { shadows += 1 }
    func stopSlide() { stops += 1 }
    func showWindowLights(_ out: Bool, back: CGFloat) { lights += 1 }
}

/// Locks Pi baselines. Printed REVIEW entries identify known Arc differences.
/// No windows or browser sessions. Samples use native layers and synthetic time.
@main @MainActor
struct PiVisualMetricsTests {
    static func main() {
        precondition(ProcessInfo.processInfo.environment["CRA_DATA_DIR"] == NSHomeDirectory())
        setbuf(stdout, nil)
        gestures()
        geometry()
        sidebarAnimations()
        reducedTransitions()
        spaces()
        profiles()
        frame()
        raster()
    }

    static func gestures() {
        var axis = ScrollGestureAxis()
        precondition(axis.route(phase: .began, momentum: .none, dx: 4, dy: 1) == .up)
        precondition(axis.route(phase: .changed, momentum: .none, dx: -1, dy: 7) == .up)
        precondition(axis.route(phase: .none, momentum: .cancelled, dx: 0, dy: 3) == .up)
        precondition(axis.route(phase: .began, momentum: .none, dx: 0, dy: 9) == .own)
        precondition(SpaceSwipeLanding.pages(travel: -228, width: 228) == 0.5)
        precondition(SpaceSwipeLanding.step(position: 0.1, velocity: 0.81, pages: -1...1) == 1)
        precondition(SpaceSwipeLanding.step(position: -0.1, velocity: 0, pages: -1...1) == 0)
        precondition(SpacePagerWindow.visiblePages(count: 7, index: 4, origin: 1.25, moving: true) == 1...5)
        precondition(LibrarySwipe.response == 0.205)
        let settle = TestPager.settleSpring(from: 100, velocity: 2)
        precondition(settle.isAdditive && settle.keyPath == "position.x" && settle.initialVelocity == 2)
        precondition(settle.duration == settle.settlingDuration)
        var haptics = PageDetentHaptics(page: 1)
        precondition(!haptics.trackSpaceSwipe(position: 1.005, pages: 0...2))
        precondition(haptics.trackSpaceSwipe(position: 1.02, pages: 0...2))
        precondition(!haptics.land(on: 2))
        for (button, step) in [(3,-1),(4,1)] {
            precondition(MouseButtonSpaceSwitch.offset(buttonNumber: button) == step)
            for sidebar in [true,false] {
                let action = MouseButtonSpaceSwitch.action(offset: step, pointerOverSidebar: sidebar, editingText: false, isRepeat: false)
                precondition(action == (sidebar ? .switchSpace(step) : .history(step)))
            }
        }
        for off in [true,false] {
            let lines = WheelSpaceSwitch.sidebarLines(precise: false, phased: false, scrollingDX: 0, scrollingDY: 2,
                                                     lineDX: 0, shift: true, swipeOff: off)
            precondition(lines == (off ? nil : 2))
        }
        var opens = 0
        for click in [1,2] {
            precondition(PiSidebarClick.consume(modifiers: [.option,.command], clickCount: click) { opens += 1 })
        }
        precondition(!PiSidebarClick.consume(modifiers: [.command], clickCount: 1) { opens += 1 })
        precondition(opens == 1)
        precondition(SidebarRowPress.tabClick(command: true, shift: false, option: false, clickCount: 1,
                                             isOpen: false, canSplit: true) == .pick(range: false))
        precondition(PiSidebarClick.destination(for: "https://example.invalid/", incognito: false) == .littleWindow)
        print("PASS U01–03 axis lock, reversal, 205 ms spring response, detents, mouse 3/4, Shift-wheel, modified click")
    }

    static func geometry() {
        var drag = SidebarResize(startWidth: 260)
        for (width,expected) in [(242,242),(241,228),(215,228),(214,214),(82,164),(81,0),(90,164),(600,500)] {
            precondition(drag.update(translation: Double(width-260), speed: 20) == (expected == 0 ? .hidden : .width(Double(expected))))
        }
        precondition(drag.update(translation: -40, speed: 50) == .width(220))
        precondition(SidebarWidth.edge(281.6, swiping: false) == 282 && SidebarWidth.edge(281.6, swiping: true) == 281.6)
        precondition(SidebarResize.doubleClickWidth == 228)
        precondition(CraMetrics.rowHeight - 2*TabSize.fillInset == 36 && CraMetrics.tabFillCorner == 12)
        precondition(CraMetrics.rowSpacing == 1 && CraMetrics.rowInset == 8 && CraMetrics.titleSize == 14)
        precondition(CraMetrics.tileCorner == 12 && Design.Radius.tile == 12 && CraMetrics.favicon == 16)
        let grid = FavoritesLayout(count: 4, width: 228-2*CraMetrics.rowInset)
        precondition(grid.columns == 4 && grid.tileWidth == 47 && grid.spacing == 8 && grid.rowHeight == 47)
        precondition(SplitRowMetrics.pillRadius == 8 && SplitRowMetrics.paneButtonInset == 2)
        precondition(SplitRowMetrics.button == 24 && SplitRowMetrics.paneButtonRadius == 6)
        let narrow = SidebarHeaderLayout.navButtons(width: 211)
        precondition(narrow.map(\.size) == [28,28,28])
        precondition(SidebarHeaderLayout.navButtons(width: 212).map(\.size) == [32,32,32])
        print("PASS U04 widths 164–500 reset 228, fill 36 r12, four 47 pt tiles, close target 24")
        precondition(narrow.map(\.x) == [121,149,177])
        precondition(SidebarHeaderLayout.navButtons(width: 164).map(\.x) == [74,102,130])
        precondition(SidebarHeaderLayout.navButtons(width: 211, floating: true).map(\.x) == [123,151,179])
        print("PASS U04 narrow 211 pt docked x \(narrow.map(\.x)), floating 4 pt inset")
        let prior = ["closed", "older"]
        let live: (String) -> Bool = ["older", "above"].contains
        precondition(CloseSuccessor.afterPinned(closing: "pin", isSplit: false, shownBefore: prior, counts: live) == nil)
        precondition(CloseSuccessor.afterDeselectedFavorite(closing: "fav", isSplit: false, shownBefore: prior, counts: live) == "older")
        precondition(CloseSuccessor.next(closing: "today", shownBefore: prior, counts: live, list: ["above","today","older"]) == "above")
        precondition(CloseSuccessor.next(closing: "today", opened: ["older"], shownBefore: prior, counts: live, list: ["above","today","older"]) == "older")
        print("PASS U20 one visit for pins and Today, link priority, independent Favorite history")
    }

    static func sidebarAnimations() {
        let fades: [(SidebarHoverFade, Double)] = [(.field,0.15),(.button,0.15),(.tabRowButton,0.10),(.space,0.25)]
        for (kind,duration) in fades {
            let animation = kind.animation("opacity", from: 0, to: 1)
            precondition(animation.duration == duration && animation.timingFunction != nil)
        }
        let c = SidebarHoverTiming.spaceDockCurve
        precondition(c == (0.25, 0.10, 0.25, 1.0))
        let band = (SidebarHoverTiming.time(reaching: 0.90, curve: c)-SidebarHoverTiming.time(reaching: 0.10, curve: c))*250
        precondition(abs(band - 140) <= 15) // Same tolerance as SidebarHoverTimingTests, Arc 1.177 at 120 Hz.
        let settled = SidebarHoverTiming.time(reaching: 0.99, curve: c)*250
        precondition((190...235).contains(settled))
        let clear = CGColor(gray: 0, alpha: 0), shade = CGColor(gray: 0.6, alpha: 0.25)
        for mode in 0...2 {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = mode == 1
            UserDefaults.standard.still = mode == 2
            let layer = CALayer()
            layer.bounds = CGRect(x: 0, y: 0, width: 24, height: 24)
            layer.backgroundColor = clear
            SidebarHoverFade.fill(shade, on: layer, fade: .tabRowButton)
            let fade = layer.animation(forKey: SidebarHoverFade.key)
            precondition(layer.backgroundColor == shade && fade?.duration == (mode == 0 ? 0.10 : nil))
            SidebarHoverFade.fill(clear, on: layer, fade: .tabRowButton)
            precondition(layer.backgroundColor == clear)
            SidebarPressFill.scaleButton(layer, pressed: true, animated: true)
            precondition(abs(layer.transform.m11 - 0.93) < 0.00001)
            precondition(layer.animation(forKey: "transform")?.duration == (mode == 0 ? 0.15 : nil))
            SidebarPressFill.scaleButton(layer, pressed: false, animated: true)
            precondition(CATransform3DIsIdentity(layer.transform))
            if mode != 0 { precondition(layer.movingKeyPaths.isEmpty) }
        }
        UserDefaults.standard.still = false
        var reveal = SidebarHoverReveal()
        reveal.show(true); reveal.show(false)
        precondition(reveal.covered && !reveal.buttonsOpaque)
        reveal.show(true); reveal.fadedOut()
        precondition(reveal.covered && reveal.buttonsOpaque)
        reveal.show(false); reveal.fadedOut()
        precondition(!reveal.covered)
        var dwell = FloatingSidebarRevealDwell()
        precondition(!dwell.sample(inStrip: true, at: 0) && !dwell.sample(inStrip: true, at: 0.099))
        precondition(!dwell.sample(inStrip: false, at: 0.1) && dwell.due == nil)
        precondition(!dwell.sample(inStrip: true, at: 1) && dwell.sample(inStrip: true, at: 1.1))
        let spring = FloatingSidebarSpring.reveal(travel: 270)
        precondition(spring == .init(stiffness: 1134, damping: 54, initialVelocity: 9.1))
        precondition(TestFloating.hideDuration == 0.102)
        precondition(TestFloating.hideCurve == (0.14, 0, 0.53, 1))
        let swing = spring.overshoot * 270
        precondition((3.5...4.8).contains(swing))
        precondition(abs(FloatingSidebarSpring.reveal(travel: 500).overshoot * 500 - swing) < 0.01)
        print("PASS U05–06 native hover/press, 3 motion modes, dock 10–90% \(Int(band.rounded())) ms, dwell 100 ms, hide 102 ms, spring \(String(format: "%.2f",swing)) pt")
    }

    static func reducedTransitions() {
        for system in [false,true] {
            let pager = SamplePager(), panel = SamplePanel()
            pager.placeStrip(at: 1, from: 0)
            precondition(pager.animations == 1 && pager.landed.isEmpty)
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = system
            UserDefaults.standard.still = !system
            pager.placeStrip(at: 2, from: 0.4)
            precondition(pager.landed == [2] && pager.ownSettle == nil && pager.settling == nil)
            pager.spaceSwipe = 0.5
            pager.placeStrip(at: 2, from: 2)
            precondition(pager.offset == -114)
            pager.spaceSwipe = 0
            pager.pendingVelocity = 3
            pager.placeStrip(at: 3, from: 2.5)
            pager.placeStrip(at: 3, from: 3)
            precondition(pager.landed == [2,3] && pager.pendingVelocity == 0 && pager.animations == 1)
            var callbacks = 0
            panel.slide(shown: true, entering: true) { callbacks += 1 }
            precondition(callbacks == 1 && !panel.animated && panel.frame == panel.slideFrame(shown: true))
            precondition(panel.stops == 1 && panel.lights == 1 && panel.shadows == 1)
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false
            UserDefaults.standard.still = false
            panel.slide(shown: true) { callbacks += 1 }
            precondition(panel.animated && callbacks == 1)
        }
        print("PASS R09 panel completion once, pager retarget and release cleanup, normal motion restored")
    }

    static func spaces() {
        precondition(NewSpaceSwipe.progress(overscroll: 11.25) == 0.5)
        precondition(!NewSpaceSwipe.isActivated(overscroll: 22.49) && NewSpaceSwipe.isActivated(overscroll: 22.5))
        precondition(!NewSpaceSwipe.createsOnLift(fullFor: 0.1) && NewSpaceSwipe.createsOnLift(fullFor: 0.101))
        let widths = SpaceDock.widths(count: 28, open: 18, room: 90)
        precondition(widths[18] == 22 && SpaceDock.overflows(widths, room: 90))
        precondition(SpaceDock.scroll(centring: 18, widths, room: 90) > 0)
        precondition(SpaceDock.swipeInk(from: 2, count: 4, offset: -0.5)?.neighbor == 1)
        precondition(SpaceDock.swipeInk(from: 0, count: 4, offset: -0.5) == nil)
        let ids = (0..<3).map { _ in UUID() }
        precondition(SpaceDeletion.spaceShownAfterDeleting(ids[1], in: ids) == ids[0])
        precondition(SpaceDeletion.asksFirst(pinned: 0, today: 1, favorites: 0, sharedFavorites: false))
        precondition(!SpaceDeletion.asksFirst(pinned: 0, today: 0, favorites: 0, sharedFavorites: false))
        for (w,h) in [(1728.0,1084.0),(927,1069),(927,531)] {
            let axis = SpaceGradient.axis(width: w, height: h)
            precondition(axis.end.x == axis.end.y && abs(axis.end.x / (w+h) - 0.38) < 1e-8)
        }
        precondition(SpaceGradient.layers(["a","b","c"]).overlay == "c")
        precondition(SpaceGradient.overlayOpacity(at: 0) == 0 && SpaceGradient.overlayOpacity(at: 1) == 0.92)
        print("PASS U07–09 creation 22.5 pt / >100 ms, dock overflow, deletion, gradient 45° at three aspect ratios")
    }

    static func profiles() {
        let spaces = [UUID(),UUID(),UUID()]
        let other = UUID()
        let input = spaces.enumerated().map { i,id in
            FavoritesSharing.SpaceFavorites(spaceID: id, profileID: i == 2 ? other : nil, containerID: UUID(), items: [])
        }
        let plan = FavoritesSharing.share(input, lists: [])
        precondition(plan.created.count == 2 && plan.containers[spaces[0]] == plan.containers[spaces[1]])
        precondition(plan.containers[spaces[2]] != plan.containers[spaces[0]])
        let tab = ProfileMove.Tab(profile: "a", inContainer: false)
        precondition(ProfileMove.question(moving: [tab], to: "lab", on: "a") == nil)
        precondition(ProfileMove.question(moving: [tab,tab], to: "lab", on: "b")?.several == true)
        precondition(PiSidebarClick.destination(for: "https://sample.invalid", incognito: true) == .privatePeek)
        for url in ["about:blank","chrome://history","file:///tmp/fixture","view-source:chrome://settings"] {
            precondition(PiSidebarClick.destination(for: url, incognito: true) == .unavailable)
        }
        print("PASS U10–12 profile lists, batch warning model, private Peek routing")
    }

    static func frame() {
        precondition(CraMetrics.contentInset == 10 && CraMetrics.contentCornerRadius == 6 && CraMetrics.toolbarHeight == 32)
        precondition(SidebarPresentation(sidebarVisible: false, hasSelectedTab: false).mode == .heldOpen)
        precondition(SidebarPresentation(sidebarVisible: false, hasSelectedTab: false, hiddenByToggle: true).mode == .hidden)
        var screen = WindowFullscreenLayout()
        screen.window(.willEnter, styleMaskFullscreen: false)
        precondition(screen.fullscreen && PageMargin.inset(margin: 10, fillsWindow: screen.fullscreen) == 0)
        screen.window(.didFailToEnter, styleMaskFullscreen: false)
        precondition(!screen.fullscreen && PageMargin.inset(margin: 10, fillsWindow: screen.fullscreen) == 10)
        var edge = SidebarEdgeDrag()
        precondition(edge.update(.next, at: 0) == nil && edge.update(nil, at: 0.49) == nil)
        precondition(edge.update(.next, at: 0.5) == nil && edge.update(.next, at: 1) == .next)
        for on in [true,false] {
            precondition(SidebarRowAccessibility.selected(openInWindow: on) == on)
            precondition(SidebarRowAccessibility.folderAction(expanded: on).opens != on)
        }
        print("PASS U37/R09 frame 10/6/32 pt, full-screen rollback, drag cancellation, accessibility state")
        precondition(PiSidebarSlide.referenceDuration == 0.085)
        for hz in [60,120] {
            for opening in [false, true] {
                let interval = 1.0 / Double(hz)
                var test = PiSidebarSlide(started: 0, revealing: opening)
                var samples = [Double]()
                for n in 1...hz {
                    guard let p = test.progress(atFrame: 0.12 + Double(n)*interval, interval: interval) else { break }
                    precondition(p > (samples.last ?? 0) && p < 1)
                    samples.append(p)
                }
                precondition(abs(Double(samples.count)*interval - test.duration) <= interval + 1e-6)
                var still = PiSidebarSlide(started: 0, duration: Design.Motion.moving(test.duration, reduceMotion: true), revealing: opening)
                precondition(still.progress(atFrame: interval, interval: interval) == nil)
                // First four positions from each 60 Hz recording in docs/arc-parity.md.
                let expected = opening ? [0.30,0.69,0.89,0.97] : [0.43,0.72,0.89,0.97]
                let positions = expected.indices.map { samples[($0+1)*(hz/60)-1] }
                precondition(zip(positions,expected).allSatisfy { abs($0 - $1) < 0.015 })
                let direction = opening ? "show" : "hide"
                print("PASS R09 \(direction) \(positions.map { Int(($0*100).rounded()) })% at 60 Hz intervals, nominal \(Int(test.duration*1000)) ms, \(hz) Hz model \(samples.count) intermediate frames, first \(Int((samples[0]*100).rounded()))%")
            }
        }
    }

    /// Build a test layer in memory. Width and radii come from production.
    /// Pixel comparisons are within this run, never against invented Arc imagery.
    static func pixels(width: Int, scale: Int, dark: Bool, radius: CGFloat) -> Data {
        let w = width * scale, h = 36 * scale
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        let layer = CALayer()
        layer.contentsScale = CGFloat(scale)
        layer.bounds = CGRect(x: 0, y: 0, width: width, height: 36)
        layer.cornerCurve = .continuous
        layer.backgroundColor = CGColor(gray: dark ? 0.2 : 0.9, alpha: 1)
        LayerCorners.apply(layer, radii: .init(uniform: radius), flipped: true)
        precondition(layer.cornerRadius == radius && !LayerCorners.hasMask(layer))
        layer.render(in: context)
        let bytes = Data(bytes: context.data!, count: w*h*4)
        precondition(bytes[3] < 16 && bytes[(h/2*w+w/2)*4+3] == 255)
        return bytes
    }

    static func raster() {
        var count = 0
        for width in [164,228,500] {
            for scale in [1,2] {
                for dark in [false,true] {
                    let points = width - 2*Int(CraMetrics.rowInset)
                    let sample = pixels(width: points, scale: scale, dark: dark, radius: CraMetrics.tabFillCorner)
                    for _ in 1...2 {
                        precondition(sample == pixels(width: points, scale: scale, dark: dark, radius: CraMetrics.tabFillCorner))
                    }
                    let alternative = pixels(width: points, scale: scale, dark: dark, radius: 6)
                    precondition(sample != alternative)
                    count += 1
                }
            }
        }
        print("PASS R09 \(count) synthetic CALayer variants × 3 identical renders, all detect radius changes")
    }
}
