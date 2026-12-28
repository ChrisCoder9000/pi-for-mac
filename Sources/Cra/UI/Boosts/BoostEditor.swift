import AppKit
import SwiftUI

/// Arc's Boost editor (Arc 1.172.1, captured 7 Nov 2026; docs/screenshots/arc-boost-*.png): a
/// 183 × 588 pt floating panel 10 pt in from the window's right edge and 215 pt down. Header: a grey
/// ✕ (Done), "My Boost ⌄" (Rename this Boost…, Shuffle, Reset all Edits, Delete this Boost, All
/// Boosts…), Undo. Then a 147 pt colour wheel, three 42 × 38 buttons (Invert lightness, Advanced
/// colour controls: Contrast, Brightness, Original Saturation; Reset to original colours), a white
/// card of 20 "Aa" fonts, Size and Case, Zap ⚡ and Code {} (which widens the panel to 480 pt with a
/// CSS / JS switch; under the code, the eyedropper (Show Selector Picker), the hammer (Show
/// Developer Tools) and, for JavaScript, Refresh this Page). Every change shows on the page at once.
@MainActor
final class BoostEditorController {
    static let shared = BoostEditorController()
    private var panel: NSPanel?
    private var model: BoostEditorModel?
    private(set) var tools: BoostPageTools?
    /// The Peek that takes the editor with it when it closes.
    private weak var owner: NSWindow?

    /// What the editor does to the page beside it.
    struct PageActions {
        var zap: (Bool) -> Void
        /// A shelf cell under the pointer dims the page (BoostZap).
        var dim: (Bool) -> Void
        var pick: (Bool) -> Void
        var toggleDevTools: () -> Void
        var devToolsOpen: () -> Bool
        var reload: () -> Void
        var toast: (String) -> Void
    }

    /// `card`: a Peek's card on screen. Arc 1.178 puts the editor 37 pt right of it, at the height it has beside a tab.
    func open(_ boost: Boost, in source: BoostStore, over window: NSWindow, beside card: NSRect? = nil, owner: NSWindow? = nil, tools: BoostPageTools) {
        // Opening the same Boost again (after a drag) isn't closing it.
        close(finished: model?.boost.id != boost.id || model?.source !== source)
        let m = BoostEditorModel(boost: boost, source: source, isNew: source.isFresh(boost.id))
        let page = tools.actions
        m.page = page
        m.devToolsOpen = page.devToolsOpen()
        m.onClose = { [weak self] in self?.close() }
        m.onWidth = { [weak self] w in self?.resize(width: w) }
        m.onDragPanel = { [weak self] at in self?.dragPanel(at) }
        let p = BoostEditorPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isOpaque = false
        p.becomesKeyOnlyIfNeeded = true
        let host = FirstClickHostingView(rootView: BoostEditorView(model: m))
        host.sizingOptions = []
        p.contentView = host
        let f = window.frame
        var x = f.maxX - 10 - 183
        if let card {
            x = card.maxX + 37
            // A card that nearly fills the screen leaves no room to its right.
            if let screen = (window.screen ?? NSScreen.main)?.visibleFrame { x = min(x, screen.maxX - 183) }
        }
        p.setFrame(NSRect(x: x, y: f.maxY - 215 - 588, width: 183, height: 588), display: false)
        window.addChildWindow(p, ordered: .above)
        p.orderFront(nil)
        panel = p
        model = m
        self.tools = tools
        self.owner = owner
        source.editorOpened(boost.id)
        growIn(p, host)
    }

    /// Where the drag that moves the panel started: the pointer on screen and the panel's origin then (#1045).
    private var panelDrag: (pointer: NSPoint, origin: NSPoint)?

    private func dragPanel(_ drag: (from: CGPoint, to: CGPoint)?) {
        guard let panel, let drag else { panelDrag = nil; return }
        func onScreen(_ p: CGPoint) -> NSPoint { NSPoint(x: panel.frame.minX + p.x, y: panel.frame.maxY - p.y) }
        // The gesture's places are in the panel, which the drag moves; with the panel's frame now they are the
        // pointer's places on screen, so the panel follows the pointer without feeding back on itself, and from the
        // press rather than from where the gesture began 2 pt later.
        let pointer = onScreen(drag.to)
        let start = panelDrag ?? (onScreen(drag.from), panel.frame.origin)
        panelDrag = start
        panel.setFrameOrigin(NSPoint(x: start.origin.x + pointer.x - start.pointer.x, y: start.origin.y + pointer.y - start.pointer.y))
    }

    /// cra://debug?boostDrag=x,y: a press at x,y in the panel (points from its top left), dragged 40 right and 30
    /// down in steps, then released, as a real drag would be. Logs how far the panel moved, and where it sits from
    /// the window's top right after the editor is closed and opened again (#1045).
    func debugDrag(x: CGFloat, y: CGFloat) {
        guard let panel, let parent = panel.parent else { return CraLog.note("boost drag: no editor") }
        let before = panel.frame
        let n = panel.windowNumber
        func post(_ type: NSEvent.EventType, _ dx: CGFloat, _ dy: CGFloat) {
            // The pointer's screen position, given in the panel's coordinates as they are now (it moves).
            let screen = NSPoint(x: before.minX + x + dx, y: before.maxY - y - dy)
            let local = NSPoint(x: screen.x - panel.frame.minX, y: screen.y - panel.frame.minY)
            guard let e = NSEvent.mouseEvent(with: type, location: local, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: n, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
            else { return }
            panel.sendEvent(e)
        }
        // A step every 30 ms, as a hand's drag arrives: SwiftUI reads a gesture between turns of the run loop.
        typealias Step = (NSEvent.EventType, CGFloat, CGFloat)
        let down: Step = (.leftMouseDown, 0, 0)
        let drags: [Step] = (1...8).map { (i: Int) -> Step in
            let k = CGFloat(i)
            return (NSEvent.EventType.leftMouseDragged, 5 * k, 3.75 * k)
        }
        let up: Step = (.leftMouseUp, 40, 30)
        let steps = [down] + drags + [up]
        for (i, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03 * Double(i)) { post(step.0, step.1, step.2) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03 * Double(steps.count) + 0.3) { [weak self] in
            let moved = "\(Int((panel.frame.minX - before.minX).rounded())),\(Int((before.maxY - panel.frame.maxY).rounded()))"
            guard let self, let model = self.model, let tools = self.tools else { return CraLog.note("boost drag \(Int(x)),\(Int(y)): moved \(moved)") }
            self.open(model.boost, in: model.source, over: parent, owner: self.owner, tools: tools)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                let f = self?.panel?.frame ?? .zero, w = parent.frame
                CraLog.note("boost drag \(Int(x)),\(Int(y)): moved \(moved) reopened at \(Int(w.maxX - f.maxX)),\(Int(w.maxY - f.maxY))")
            }
        }
    }

    private static var easeOut: CAMediaTimingFunction {
        let (x1, y1, x2, y2) = BoostEditorMotion.easeOut
        return CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2))
    }

    /// Arc's opening (BoostEditorMotion): drawn at 85 % and grown to full size about the middle of
    /// its right edge. The window's shadow can't scale, so the content carries one meanwhile.
    private func growIn(_ panel: NSPanel, _ view: NSView) {
        view.wantsLayer = true
        guard let layer = view.layer, !ReduceMotion.isOn else { return }
        let b = view.bounds
        let s = BoostEditorMotion.openScale
        // The layer scales about its anchor point; move the pivot to the right edge's middle.
        let dx = b.width * (BoostEditorMotion.openAnchor.x - layer.anchorPoint.x)
        let dy = b.height * (BoostEditorMotion.openAnchor.y - layer.anchorPoint.y)
        var t = CATransform3DMakeTranslation(dx, dy, 0)
        t = CATransform3DScale(t, s, s, 1)
        t = CATransform3DTranslate(t, -dx, -dy, 0)
        panel.hasShadow = false
        layer.shadowPath = CGPath(roundedRect: b, cornerWidth: 12, cornerHeight: 12, transform: nil)
        layer.shadowColor = NSColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: -3)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak panel, weak layer] in
            layer?.shadowOpacity = 0
            panel?.hasShadow = true
            panel?.invalidateShadow()
        }
        let a = CABasicAnimation(keyPath: "transform")
        a.fromValue = NSValue(caTransform3D: t)
        a.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        a.duration = BoostEditorMotion.openDuration
        a.timingFunction = Self.easeOut
        layer.add(a, forKey: "craBoostGrow")
        CATransaction.commit()
    }

    func close() { close(finished: true) }

    private func close(finished: Bool) {
        model?.finishZap()
        model?.finishPicking()
        if finished, let model { model.source.editorClosed(model.boost.id) }
        if let panel { panel.parent?.removeChildWindow(panel); panel.orderOut(nil) }
        panel = nil
        model = nil
        tools = nil
        owner = nil
        panelDrag = nil
    }

    var isOpen: Bool { panel != nil }

    /// Closes the editor with its window, or Zap would keep running on a page that's gone.
    func windowClosing(_ window: NSWindow) {
        if owner === window || panel?.parent === window { close() }
    }

    // For scenarios.
    var parentWindow: NSWindow? { panel?.parent }
    var ownerWindow: NSWindow? { owner }
    var panelFrame: NSRect? { panel?.frame }

    /// cra://debug?boostType=<text>: the Code panel's editor clicked and typed into the way a person
    /// does it: a click, then text sent to whatever has the keyboard (#478: the panel never took it, so
    /// nothing typed reached the CSS). Logs "boost type: key=… css=…".
    func debugType(_ text: String) {
        guard let model else { return CraLog.note("boost type: no editor") }
        if !model.showingCode { model.setCode(true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, let panel = self.panel, let model = self.model,
                  let tv = panel.contentView.flatMap(Self.textView(in:)) else { return CraLog.note("boost type: no code editor") }
            // Click inside the first line of code, beyond the line-number gutter.
            let origin = tv.textContainerOrigin
            let p = tv.convert(NSPoint(x: origin.x + 20, y: origin.y + 10), to: nil), n = panel.windowNumber
            func mouse(_ type: NSEvent.EventType) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: n, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            }
            // The text view tracks the click until the button comes up: queue the up first.
            if let up = mouse(.leftMouseUp) { NSApp.postEvent(up, atStart: false) }
            if let down = mouse(.leftMouseDown) { NSApp.sendEvent(down) }
            // Typing goes to the key window's first responder. (Posted key events would also need the
            // app's input context, which a scenario's background copy doesn't have.)
            for c in text.map(String.init) { NSApp.sendAction(#selector(NSResponder.insertText(_:)), to: nil, from: c) }
            CraLog.note("boost type: key=\(panel.isKeyWindow) first=\(panel.firstResponder === tv) css=\(model.boost.css)")
        }
    }

    /// cra://debug?boostAdvanced=1|0: the Advanced color controls popover open or shut (#478).
    /// With `dark`, the app is in Dark Mode meanwhile. Logs "boost advanced: <appearance> below=<bool>".
    func debugAdvanced(_ on: Bool, dark: Bool) {
        let before = NSApp.appearance
        if dark { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if model?.showingCode == true { model?.setCode(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.model?.showingColors = on }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in
            let pop = NSApp.windows.first { String(describing: type(of: $0)).contains("Popover") && $0.isVisible }
            let look = pop?.contentView?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])?.rawValue ?? "none"
            let below = pop.map { p in self?.panel.map { p.frame.maxY < $0.frame.maxY - 200 } ?? false } ?? false
            CraLog.note("boost advanced: \(look) below=\(below)")
            if dark { NSApp.appearance = before }
        }
    }

    /// cra://debug?boostHeader=<name>: the boost renamed to <name>, then where the header's Done and Undo
    /// buttons sit, from the panel's left and right edges (negative: pushed out of the panel). Logs
    /// "boost header: done=<x> undo=<x>". A long name pushed both out, so neither could be clicked.
    /// cra://debug?boostSizeClick=<label>[&shuffle=1]: a click on Size, or Shuffle, then what the button says.
    func debugSizeClick(_ label: String, shuffle: Bool) {
        guard let model else { return CraLog.note("boost size \(label): no editor") }
        if shuffle { model.shuffle() } else { model.setSize { $0.cycleSize() } }
        CraLog.note("boost size \(label): \(BoostEditorModel.sizeLabel(model.boost.textScale))")
    }

    func debugHeader(name: String) {
        guard let model else { return CraLog.note("boost header: no editor") }
        if model.showingCode { model.setCode(false) }
        model.change { $0.name = name }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let root = self?.panel?.contentView else { return CraLog.note("boost header: no editor") }
            guard let done = DialogClick.frames["Boost Done"], let undo = DialogClick.frames["Boost Undo"] else {
                return CraLog.note("boost header: buttons not drawn")
            }
            CraLog.note("boost header: done=\(Int(done.minX.rounded())) undo=\(Int((root.bounds.width - undo.maxX).rounded()))")
        }
    }

    /// cra://debug?boostMenu=<label>[&edit=shuffle|reset]: after that edit (Shuffle or Reset all Edits, as the
    /// title menu does), which of the title menu's Rename, Reset all Edits and Delete are on (#2320). Logs
    /// "boost menu <label>: rename=0|1 reset=0|1 delete=0|1".
    func debugMenu(_ label: String, edit: String?) {
        guard let model else { return CraLog.note("boost menu \(label): no editor") }
        if edit == "shuffle" { model.shuffle() } else if edit == "reset" { model.resetAll() }
        let a = model.menuActions
        func bit(_ on: Bool) -> Int { on ? 1 : 0 }
        CraLog.note("boost menu \(label): rename=\(bit(a.rename)) reset=\(bit(a.reset)) delete=\(bit(a.delete))")
    }

    private static func textView(in view: NSView) -> NSTextView? {
        if let tv = view as? NSTextView { return tv }
        for v in view.subviews { if let tv = textView(in: v) { return tv } }
        return nil
    }

    /// The boost being edited, for the Zap shelf.
    var editing: BoostEditorModel? { model }

    /// Zap ends (its page went to the back).
    func stopZapping() { model?.finishZap() }

    /// The picker ends (its page went to the back).
    func stopPicking() { model?.finishPicking() }

    /// DevTools opened or closed (the hammer, ⌥⌘I or their own close button).
    func devToolsChanged() { if let model { model.devToolsOpen = model.page.devToolsOpen() } }

    /// What Zap hid, into the boost being edited.
    func addZapped(_ selectors: [String]) {
        CraLog.note("zap kept \(selectors.count) selector\(selectors.count == 1 ? "" : "s")")
        guard let model, !selectors.isEmpty else { return }
        model.change { b in for s in selectors { b.zap(s) } }
    }

    private func resize(width: CGFloat) {
        guard let panel else { return }
        var f = panel.frame
        let duration = BoostEditorMotion.resizeDuration(fromWidth: f.width, to: width)
        f.origin.x = f.maxX - width
        f.size.width = width
        // Arc: Code widens the panel in 0.35 s, Back narrows it in 0.13 s, both easing out.
        guard duration > 0, !ReduceMotion.isOn else { panel.setFrame(f, display: true); return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = Self.easeOut
            panel.animator().setFrame(f, display: true)
        }
    }
}

@MainActor
@Observable
final class BoostEditorModel {
    let source: BoostStore
    var boost: Boost { didSet { if boost != oldValue { source.edit(boost) } } }
    var history = BoostHistory()
    var showingCode = false
    var codeIsJS = false
    var dismissedJSNotice = false
    var zapping = false
    /// The shelf cell under the pointer: the page dims and the hint offers to restore it.
    var hoveredZap: Int? { didSet { if (hoveredZap == nil) != (oldValue == nil) { page.dim(hoveredZap != nil) } } }
    var picking = false
    var devToolsOpen = false
    /// The Advanced color controls popover.
    var showingColors = false
    /// A drag on the panel's header or background (no control under it) moves the panel, as Arc's (#1045): the
    /// press and the pointer now in the panel's top-left coordinates, `nil` when the drag ends.
    @ObservationIgnored var onDragPanel: ((from: CGPoint, to: CGPoint)?) -> Void = { _ in }
    @ObservationIgnored var page = BoostEditorController.PageActions(zap: { _ in }, dim: { _ in }, pick: { _ in }, toggleDevTools: {}, devToolsOpen: { false }, reload: {}, toast: { _ in })
    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored var onWidth: (CGFloat) -> Void = { _ in }

    /// The Boost New Boost just made: until its first edit the title menu offers only Shuffle (BoostMenu, #2320).
    let isNew: Bool

    init(boost: Boost, source: BoostStore, isNew: Bool = false) {
        self.source = source
        self.boost = boost
        self.isNew = isNew
    }

    /// Which of Rename, Reset all Edits and Delete the title menu offers now.
    var menuActions: BoostMenu.Actions { BoostMenu.actions(for: boost, isNew: isNew) }

    func editing(_ active: Bool) { history.editing(active, current: boost) }

    func change(_ edit: (inout Boost) -> Void) {
        var b = boost
        edit(&b)
        guard b != boost else { return }
        history.record(boost)
        boost = b
    }

    /// Size zooms the page's site, and says so as ⌘+ does (#2320).
    func setSize(_ edit: (inout Boost) -> Void) {
        change(edit)
        page.toast(Self.sizeLabel(boost.textScale))
    }

    static func sizeLabel(_ size: Double) -> String { PageZoomSteps.label(level: PageZoomSteps.level(factor: size)) }

    func undo() { if let last = history.popLast() { boost = last } }

    func shuffle() {
        let size = boost.textScale
        change { $0.shuffleAppearance() }
        if boost.textScale != size { page.toast(Self.sizeLabel(boost.textScale)) }
    }

    func resetAll() {
        change { b in
            var fresh = Boost(id: b.id, host: b.host, name: b.name)
            fresh.enabled = b.enabled
            fresh.pendingSource = b.pendingSource
            b = fresh
        }
    }

    func toggleZap() {
        finishPicking()
        zapping.toggle()
        page.zap(zapping)
    }

    func finishZap() { if zapping { hoveredZap = nil; zapping = false; page.zap(false) } }

    /// A shelf cell's click (Arc: at once, no question).
    func unzap(_ selector: String) {
        hoveredZap = nil
        change { $0.unzap(selector) }
    }

    /// The eyedropper: outline elements on the page; a click offers their selectors.
    func togglePicker() {
        finishZap()
        picking.toggle()
        page.pick(picking)
    }

    func finishPicking() { if picking { picking = false; page.pick(false) } }

    func toggleDevTools() {
        page.toggleDevTools()
        devToolsOpen.toggle()
    }

    func setCode(_ on: Bool) {
        if !on { finishPicking(); codeIsJS = false }
        else if let pending = boost.pendingSource { codeIsJS = !pending.hasStyle && !pending.js.isEmpty }
        showingCode = on
        onWidth(on ? 480 : 183)
    }
}

private enum BoostStyle {
    /// Arc's measured editor colours (CraCore BoostEditorLook, #1045).
    static func color(_ s: BoostEditorLook.Shade) -> Color { Color(.sRGB, red: Double(s.r) / 255, green: Double(s.g) / 255, blue: Double(s.b) / 255) }
    static let orange = Color(hex: "#FFA012")
    static let vermilion = Color(hex: "#FF631E")
    static let red = Color(hex: "#FF201D")
    static func sizeColor(_ scale: Double) -> Color? {
        switch scale {
        case ..<1: Color(hex: "#2500EB")
        case 1: nil
        case ..<1.25: orange
        case ..<1.5: vermilion
        default: red
        }
    }

    static let actionSymbol = Font.system(size: 14, weight: .medium)
    static let headerSymbol = Font.system(size: 15, weight: .semibold)
    static let actionLabel = Font.system(size: 14, weight: .medium, design: .rounded)
    static let panel = color(BoostEditorLook.panel)
    static let header = color(BoostEditorLook.header)
    // The Code view uses neutral grays, unlike the subtly tinted main panel.
    static let codeHeader = Color(white: 247 / 255)
    static let codeButton = Color(white: 237 / 255)
    static let warningBackground = Color(hex: "#FF5A5F")
    static let codeToolInk = Color(white: 0.27)
    static let headerInk = Color(white: 0.17)
    // BoostsLabel and GrayButtonForeground from the Mac editor's palette.
    static let title = Color.black.opacity(0.8)
    static let buttonInk = color(.init(58, 58, 59))
    static let ink = Color(white: 0.24)
    static let secondary = Color(white: 0.55)
}

private struct BoostHeaderStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

private struct BoostEditorView: View {
    @Bindable var model: BoostEditorModel
    @State private var overClose = false
    @State private var overTitle = false
    @State private var overUndo = false

    var body: some View {
        VStack(spacing: 0) {
            header.overlay(alignment: .bottom) { Divider().opacity(model.showingCode ? 0.1 : 0.4) }
            if model.showingCode { code } else { controls }
        }
        // Arc lays the panel out at its final width and keeps it centred while the window
        // widens or narrows, so both sides are clipped meanwhile.
        .frame(width: model.showingCode ? 480 : 183)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BoostStyle.panel).gesture(movesPanel))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .environment(\.colorScheme, .light)
    }

    /// Where no control takes the press, on the header or the background, a drag moves the panel, as Arc's does (#1045).
    private var movesPanel: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { model.onDragPanel(($0.startLocation, $0.location)) }.onEnded { _ in model.onDragPanel(nil) }
    }

    /// The code panel's header is only Back and the CSS / JS switch, centred (Arc 1.172.1).
    @ViewBuilder private var header: some View {
        if model.showingCode {
            ZStack {
                Picker("CSS / JavaScript", selection: $model.codeIsJS) {
                    Text("CSS").tag(false)
                    Text("JS").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 100)
                HStack {
                    Button { model.setCode(false) } label: {
                        HStack { Image(systemName: "arrow.left"); Text(L10n.tr("Back")) }
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 14).frame(height: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(BoostStyle.headerInk)
                    Spacer()
                }
            }
            .frame(height: 40).background(BoostStyle.codeHeader.gesture(movesPanel))
        } else {
            boostHeader
        }
    }

    private var boostHeader: some View {
        HStack(spacing: 0) {
            Button { model.onClose() } label: {
                Image(systemName: "xmark.circle.fill").font(BoostStyle.headerSymbol)
                    .foregroundStyle(BoostStyle.color(overClose ? BoostEditorLook.doneHover : BoostEditorLook.done))
                    .frame(width: 16, height: 16)
                    .contentShape(Circle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let p): overClose = hypot(p.x - 8, p.y - 8) <= 8
                        case .ended: overClose = false
                        }
                    }
            }
            .buttonStyle(.plain).help(L10n.tr("Done"))
            .frame(width: 40, height: 40).clickTarget("Boost Done")
            Spacer(minLength: 0)
            Menu {
                let actions = model.menuActions
                Button(L10n.tr("Rename this Boost…")) { rename() }.disabled(!actions.rename)
                Button(L10n.tr("Shuffle")) { model.shuffle() }
                Button(L10n.tr("Reset all Edits")) { model.resetAll() }.disabled(!actions.reset)
                Button(L10n.tr("Delete this Boost")) { delete() }.disabled(!actions.delete)
                Divider()
                Button(L10n.tr("Share Boost…")) {
                    BoostInstall.share(model.boost) { text in (NSApp.delegate as? AppDelegate)?.main?.showToast(text) }
                }
                .disabled(!BoostInstall.canShare(model.boost))
                Button(L10n.tr("All Boosts…")) { NotificationCenter.default.post(name: .craShowBoostsLibrary, object: nil) }
            } label: {
                HStack(spacing: 8) {
                    Text(model.boost.name).font(.system(size: 13, weight: .medium)).foregroundStyle(BoostStyle.title).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .medium)).foregroundStyle(BoostStyle.secondary)
                }
            }
            .menuStyle(.button).buttonStyle(BoostHeaderStyle()).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(overTitle ? BoostStyle.color(BoostEditorLook.buttonHover) : .clear)
                .padding(-4).allowsHitTesting(false))
            .onHover { overTitle = $0 }
            Spacer(minLength: 0)
            Button { model.undo() } label: {
                Image(systemName: "arrow.counterclockwise").font(BoostStyle.headerSymbol).frame(width: 40, height: 40)
            }
            .buttonStyle(BoostHeaderStyle())
            .foregroundStyle(model.history.isEmpty ? Color(white: overUndo ? 0.58 : 0.67) : BoostStyle.ink)
            .disabled(model.history.isEmpty)
            .onHover { overUndo = $0 }
            .help(L10n.tr("Undo"))
            .clickTarget("Boost Undo")
        }
        .frame(height: 40)
        // Arc's header is a shade darker than the panel under it (#1045).
        .background(UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12, style: .continuous).fill(BoostStyle.header).gesture(movesPanel))
    }

    private var controls: some View {
        VStack(spacing: 15) {
            ColorWheel(hue: model.boost.hue, strength: model.boost.strength, darkHue: model.boost.darkHue,
                       active: !model.boost.colorsUntouched, editing: model.editing) { h, s in
                model.change { $0.hue = h; $0.strength = s }
            } setDarkHue: { d in
                model.change { $0.darkHue = d }
            }
            .frame(width: 147, height: 147)
            .padding(.top, 18)
            HStack(spacing: 10) {
                square("lightbulb", on: model.boost.invert, help: L10n.tr("Invert lightness"), opticalOffset: -0.5) { model.change { $0.invert.toggle() } }
                advancedButton
                    .popover(isPresented: $model.showingColors, arrowEdge: .bottom) { advanced }
                square("nosign", on: false, help: L10n.tr("Reset to original colors"), dimmed: model.boost.colorsUntouched) {
                    model.change { $0.hue = 0; $0.strength = 0; $0.darkHue = BoostWheel.accentOffset; $0.invert = false; $0.contrast = 50; $0.brightness = 50; $0.saturation = 50 }
                }
            }
            fonts
            HStack(spacing: 8) {
                Button { model.setSize { $0.cycleSize() } } label: {
                    let scale = model.boost.textScale
                    cycleLabel(scale == 1 ? L10n.tr("Size") : BoostEditorModel.sizeLabel(scale), color: BoostStyle.sizeColor(scale))
                }
                .buttonStyle(.plain).help(L10n.tr("Change text size")).accessibilityLabel(L10n.tr("Size"))
                .contextMenu {
                    ForEach([0.8, 0.9, 1, 1.1, 1.25, 1.5], id: \.self) { s in
                        Button(s == 1 ? L10n.tr("Original") : BoostEditorModel.sizeLabel(s)) { model.setSize { $0.textScale = s } }
                    }
                }
                Button { model.change { $0.cycleCase() } } label: {
                    switch model.boost.textCase {
                    case .none: cycleLabel(L10n.tr("Case"))
                    case .upper: cycleLabel("AA", color: BoostStyle.orange)
                    case .lower: cycleLabel("aa", color: BoostStyle.vermilion)
                    case .capitalize: cycleLabel("Aa", color: BoostStyle.red)
                    }
                }
                .buttonStyle(.plain).help(L10n.tr("Change text case")).accessibilityLabel(L10n.tr("Case"))
                .contextMenu {
                    ForEach(Boost.TextCase.allCases, id: \.self) { c in Button(c.title) { model.change { $0.textCase = c } } }
                }
            }
            .frame(width: 147)
            // Arc 1.172.2: with something zapped the bolt gives way to the count.
            Button { model.toggleZap() } label: {
                let count = model.boost.zapped.count
                wide(L10n.tr("Zap"), symbol: "bolt.fill", badge: count > 0 ? String(count) : "", on: model.zapping)
            }
            .buttonStyle(.plain).accessibilityLabel(model.boost.zapped.isEmpty ? L10n.tr("Zap") : L10n.tr("Zap, \(model.boost.zapped.count)"))
                .help(L10n.tr("Click things on the page to hide them"))
            Button { model.setCode(true) } label: {
                let badge = [model.boost.css.isEmpty ? nil : "CSS", model.boost.js.isEmpty ? nil : "JS"]
                    .compactMap { $0 }.joined(separator: " + ")
                wide(L10n.tr("Code"), symbol: "curlybraces", badge: model.boost.pendingSource == nil ? badge : "Review")
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .frame(width: 183)
    }

    private var advancedButton: some View {
        // The open popover uses a darker selection than the toggle buttons.
        square("slider.horizontal.3", on: model.showingColors, help: L10n.tr("Advanced color controls"),
               selectedFill: Color(white: 0.2)) { model.showingColors.toggle() }
    }

    /// Keep the popover light in Dark Mode to match the editor (#478).
    private var advanced: some View {
        // The archived Arc panel has three controls on a 62 pt pitch.
        // Leave the slider's native hit area and keyboard handling intact.
        VStack(alignment: .leading, spacing: 27) {
            slider(L10n.tr("Contrast"), \.contrast)
            slider(L10n.tr("Brightness"), \.brightness)
            slider(L10n.tr("Original Saturation"), \.saturation)
        }
        .padding(.horizontal, 19).padding(.top, 28).padding(.bottom, 19)
        .frame(width: 224)
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
        .presentationBackground(.regularMaterial)
    }

    private func slider(_ title: String, _ key: WritableKeyPath<Boost, Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12, weight: .medium))
            Slider(value: Binding(get: { model.boost[keyPath: key] }, set: { v in model.change { $0[keyPath: key] = v } }),
                   in: 0...100, onEditingChanged: model.editing)
                .tint(model.boost.colorsUntouched ? .gray : .accentColor)
                .accessibilityLabel(Text(title))
        }
    }

    private var fonts: some View {
        let columns = Array(repeating: GridItem(.fixed(26), spacing: 1.75), count: 5)
        return LazyVGrid(columns: columns, spacing: 0) {
            ForEach(Boost.editorFontIndices, id: \.self) { i in
                Button { model.change { $0.font = $0.font == i ? nil : i } } label: {
                    Hovering { hovered in BoostFontCell(index: i, selected: model.boost.font == i, hovered: hovered) }
                }
                .buttonStyle(.plain).help(BoostFontCell.name(i)).accessibilityLabel(BoostFontCell.name(i))
            }
        }
        // Five 26 pt cells and four 1.75 pt gutters leave 5 pt on each side.
        .padding(.vertical, 8).padding(.horizontal, 5)
        .frame(width: 147)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white).shadow(color: .black.opacity(0.12), radius: 5, y: 1))
    }

    private func square(_ symbol: String, on: Bool, help: String, size: CGFloat = 42, dimmed: Bool = false,
                        opticalOffset: CGFloat = 0, selectedFill: Color = BoostStyle.ink,
                        _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Hovering { hovered in
                Image(systemName: symbol).font(BoostStyle.actionSymbol)
                    .offset(x: opticalOffset)
                    .foregroundStyle(on ? .white : model.showingCode ? BoostStyle.codeToolInk : BoostStyle.buttonInk)
                    .opacity(dimmed ? 0.35 : 1)
                    .frame(width: size, height: 38)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(on ? selectedFill : model.showingCode && !hovered
                              ? BoostStyle.codeButton : BoostStyle.color(BoostEditorLook.buttonFill(hovered: hovered))))
            }
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

    private func cycleLabel(_ title: String, color: Color? = nil) -> some View {
        Hovering { hovered in
            Text(title).font(BoostStyle.actionLabel)
                .foregroundStyle(color == nil ? BoostStyle.buttonInk : .white)
                .frame(maxWidth: .infinity, minHeight: 38, maxHeight: 38)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color ?? BoostStyle.color(BoostEditorLook.buttonFill(hovered: hovered)))
                    .brightness(hovered && color != nil ? -0.05 : 0))
        }
    }

    private func wide(_ title: String, symbol: String, badge: String, on: Bool = false) -> some View {
        Hovering { hovered in
            HStack {
                Text(title).font(BoostStyle.actionLabel)
                Spacer()
                if badge.isEmpty {
                    Image(systemName: symbol).font(BoostStyle.actionSymbol)
                } else {
                    Text(badge).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                }
            }
            .foregroundStyle(on ? .white : BoostStyle.ink)
            .padding(.horizontal, 12)
            .frame(width: 147, height: 38)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(on ? BoostStyle.ink : BoostStyle.color(BoostEditorLook.buttonFill(hovered: hovered))))
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder private var code: some View {
        if let pending = model.boost.pendingSource,
           model.codeIsJS ? !pending.js.isEmpty : pending.hasStyle {
            sourceReview(pending, script: model.codeIsJS)
        } else {
            liveCode
        }
    }

    private func sourceReview(_ pending: Boost.PendingSource, script: Bool) -> some View {
        let host = model.boost.host
        let live = model.source.boost(model.boost.id)
        let issue = script ? nil : pending.styleIssue(host: host)
        let title = script ? "JavaScript" : "CSS and Zap"
        let text = script ? pending.js : [pending.css, pending.zapped.isEmpty ? "" :
            "Hidden elements\n" + pending.zapped.joined(separator: "\n")].filter { !$0.isEmpty }.joined(separator: "\n\n")
        return VStack(alignment: .leading, spacing: 12) {
            Label("Review \(title) · \(host)", systemImage: "lock.fill").font(.headline)
            Text(script ? "This script is locked. Scripts can read and change page content. Approve only code you trust."
                 : "These rules are locked. Approving them previews the changes on matching pages.")
            Text("Applies only to this site and its subdomains in this profile. Private windows are excluded.").font(.caption).foregroundStyle(.secondary)
            ScrollView([.horizontal, .vertical]) {
                Text(verbatim: text).font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled).fixedSize().padding(10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.white, in: RoundedRectangle(cornerRadius: 8))
            if let issue {
                Text(verbatim: issue).foregroundStyle(.red)
            } else if live?.enabled == true {
                Text("Turn this Boost off in the Library before approving recovered code.").foregroundStyle(.secondary)
            }
            HStack {
                Button("Discard…") { review(script: script, discard: true) }
                Spacer()
                Button(script ? "Review script…" : "Review style…") { review(script: script, discard: false) }
                    .disabled(issue != nil || live?.enabled != false)
            }
        }
        .padding(16).frame(width: 480)
    }

    private func review(script: Bool, discard: Bool) {
        let before = model.boost
        let subject = script ? "JavaScript" : "CSS and Zap rules"
        let alert = NSAlert()
        alert.messageText = "\(discard ? "Discard" : "Approve") \(subject) for \(before.host)?"
        if discard {
            alert.informativeText = "Remove only these imported rules from this copy. The original backup stays unchanged."
        } else {
            alert.informativeText = script
                ? "Pi will store this script in the editor. It can read and change pages on \(before.host) and its subdomains in this profile when you turn this Boost on."
                : "Pi will preview this style on \(before.host) and its subdomains. JavaScript approval is separate."
        }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: discard ? "Discard" : "Approve")
        guard alert.runModal() == .alertSecondButtonReturn, model.boost == before,
              let live = model.source.boost(before.id), live.pendingSource == before.pendingSource,
              live.host == before.host, !live.enabled || discard else { return }
        var result = live
        guard result.finishReview(script: script, discard: discard) else { return }
        model.history = BoostHistory()
        model.boost = result
        if let other = result.pendingSource { model.codeIsJS = !other.hasStyle }
    }

    private var liveCode: some View {
        VStack(spacing: 0) {
            BoostCodeEditor(language: model.codeIsJS ? .js : .css,
                            text: model.codeIsJS ? $model.boost.js : $model.boost.css)
                .id(model.codeIsJS)
            if model.codeIsJS && !model.dismissedJSNotice {
                HStack {
                    Text(L10n.tr("When you share a Boost, its JavaScript is left out."))
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button { model.dismissedJSNotice = true } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel(L10n.tr("Dismiss"))
                }
                .foregroundStyle(.white).padding(.horizontal, 15).frame(height: 40)
                .background(BoostStyle.warningBackground)
            }
            // Arc: 38 pt squares 15 pt in, in a 69 pt strip under the 479 pt editor.
            HStack(spacing: 10) {
                square("eyedropper", on: model.picking, help: model.picking ? L10n.tr("Hide Selector Picker") : L10n.tr("Show Selector Picker"), size: 38) {
                    model.togglePicker()
                }
                square("hammer", on: model.devToolsOpen, help: model.devToolsOpen ? L10n.tr("Hide Developer Tools") : L10n.tr("Show Developer Tools"), size: 38) {
                    model.toggleDevTools()
                }
                if model.codeIsJS {
                    square("arrow.clockwise", on: false, help: L10n.tr("Refresh this Page"), size: 38) { model.page.reload() }
                }
                Spacer()
            }
            .padding(.horizontal, 15)
            // Center the tools in the remaining 68 pt below the top divider.
            .padding(.top, 1)
            .frame(height: 69).background(Color.white)
            .overlay(alignment: .top) { Divider().opacity(0.6) }
        }
        .frame(width: 480)
    }

    private func rename() {
        let alert = NSAlert()
        alert.messageText = L10n.tr("Rename this Boost")
        let field = NSTextField(string: model.boost.name)
        field.frame = NSRect(x: 0, y: 0, width: 220, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: L10n.tr("Rename"))
        alert.addButton(withTitle: L10n.tr("Cancel"))
        if alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty { model.change { $0.name = field.stringValue } }
    }

    private func delete() {
        let alert = NSAlert()
        alert.messageText = L10n.tr("Delete this Boost?")
        alert.informativeText = L10n.tr("Its changes to \(model.boost.host) go away.")
        alert.addButton(withTitle: L10n.tr("Delete"))
        alert.addButton(withTitle: L10n.tr("Cancel"))
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.source.delete(model.boost.id)
        model.onClose()
    }
}

/// One of the font card's 26 pt cells: "Aa" in that font.
struct BoostFontCell: View {
    let index: Int
    var selected = false
    var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let sample = Self.samples[index]
        Text(verbatim: "Aa")
            .font(sample.font)
            .fixedSize()
            .offset(sample.shift)
            .foregroundStyle(Color(white: contrast == .increased ? 0.38 : 0.64))
            .frame(width: 26, height: 26)
            .background(Circle().fill(BoostEditorLook.fontDisc(picked: selected, hovered: hovered).map(BoostStyle.color) ?? .clear))
            .contentShape(Rectangle())
    }

    /// The tooltip over a font (Arc's says "System" over the first).
    static func name(_ index: Int) -> String {
        switch Boost.fonts[index] {
        case "-apple-system": return L10n.tr("System")
        case "ui-rounded": return L10n.tr("Rounded")
        case "ui-serif": return L10n.tr("Serif")
        case "ui-monospace": return L10n.tr("Monospace")
        case let family: return family
        }
    }

    /// Keep native text metrics for each face. In some script fonts the glyphs sit
    /// far off the line center. Preserve the baseline for small differences,
    /// nudging outliers in half points to keep the preview crisp at 2×.
    private static let samples = Boost.fonts.map { css -> (font: Font, shift: CGSize) in
        let face = font(css: css, size: 12)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Aa", attributes: [.font: face]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
        let dx = advance / 2 - ink.midX
        let dy = ink.midY - (face.ascender + face.descender) / 2
        func align(_ value: CGFloat) -> CGFloat {
            guard abs(value) >= 1 else { return 0 }
            if abs(value) < 1.5 { return value < 0 ? -0.5 : 0.5 }
            return (value * 2).rounded(.towardZero) / 2
        }
        // The rounded sample uses the bold system face, whose cap height
        // leaves its ink below the other samples on the same row.
        return (Font(face), CGSize(width: align(dx), height: css == "ui-rounded" ? -0.5 : align(dy)))
    }

    /// The page's CSS family as a Mac font: the system's own designs for the ui-* names.
    static func font(css name: String, size: CGFloat = 13) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: name == "ui-rounded" ? .bold : .regular)
        func design(_ d: NSFontDescriptor.SystemDesign) -> NSFont {
            system.fontDescriptor.withDesign(d).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        }
        switch name {
        case "-apple-system": return system
        case "ui-rounded": return design(.rounded)
        case "ui-serif": return design(.serif)
        case "ui-monospace": return design(.monospaced)
        default: return NSFontManager.shared.font(withFamily: name, traits: [], weight: 5, size: size) ?? NSFont(name: name, size: size) ?? system
        }
    }

    /// cra://debug?boostFonts=1 (#478): each cell drawn on its own, and how far its ink sits from
    /// the cell's middle. Logs "boost fonts: worst dx=… dy=… (<font>)".
    @MainActor static func debugMeasure() {
        var worst = (dx: 0.0, dy: 0.0, font: "")
        for i in Boost.editorFontIndices {
            let r = ImageRenderer(content: BoostFontCell(index: i).environment(\.colorScheme, .light))
            r.scale = 2
            guard let cg = r.cgImage, let ink = inkBounds(cg) else { continue }
            let dx = (ink.midX - CGFloat(cg.width) / 2) / 2, dy = (ink.midY - CGFloat(cg.height) / 2) / 2
            if max(abs(dx), abs(dy)) > max(abs(worst.dx), abs(worst.dy)) { worst = (dx, dy, Boost.fonts[i]) }
        }
        CraLog.note("boost fonts: worst dx=\(String(format: "%.1f", worst.dx)) dy=\(String(format: "%.1f", worst.dy)) (\(worst.font))")
    }

    /// The box round the pixels that aren't see-through, in pixels from the top left.
    private static func inkBounds(_ image: CGImage) -> CGRect? {
        let w = image.width, h = image.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 40 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        return maxX < 0 ? nil : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
}

/// Arc's colour wheel (BoostWheel, measured 17 Nov 2026, #478): a rounded square in a frame, dotted
/// inside. Both handles can be dragged: the big one is the tint (hue clockwise from 3 o'clock,
/// strength out from the middle) and the small one sets the hue dark pixels take, an eighth of a turn
/// from it until moved. A line joins them on the same circle. Untinted, the frame is brushed grey;
/// tinted, it is a ring of every hue in the wheel's order.
private struct ColorWheel: View {
    let hue: Double
    let strength: Double
    let darkHue: Double
    let active: Bool
    let editing: (Bool) -> Void
    let set: (Double, Double) -> Void
    let setDarkHue: (Double) -> Void

    @State private var dragging: BoostWheel.Handle?
    @State private var hovered: BoostWheel.Handle?
    @State private var inside = false
    @State private var lastHandles: BoostWheel.Handles?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func color(_ c: BoostWheel.HSB) -> Color { Color(hue: c.hue, saturation: c.saturation, brightness: c.brightness) }

    /// Three sizes: at rest, under the pointer, and under the pointer while held.
    private func scale(_ handle: BoostWheel.Handle) -> CGFloat {
        if dragging == handle, hovered == handle { return Self.draggedScale }
        if hovered == handle { return ColorPillButtonStyle.hovered }
        return 1
    }

    private static let draggedScale: CGFloat = 1.16

    /// The brushed rim catches its brightest reflection just right of bottom center.
    private static let metal = AngularGradient(stops: [
        .init(color: Color(white: 0.89), location: 0),
        .init(color: Color(white: 0.2), location: 0.125),
        .init(color: Color(white: 0.41), location: 0.3125),
        .init(color: Color(white: 0.39), location: 0.375),
        .init(color: Color(white: 0.41), location: 0.5),
        .init(color: Color(white: 0.62), location: 0.625),
        .init(color: Color(white: 0.95), location: 0.73),
        .init(color: Color(white: 0.87), location: 0.82),
        .init(color: Color(white: 0.89), location: 1)
    ], center: .center, angle: .degrees(180))

    private var spectrum: AngularGradient {
        AngularGradient(stops: BoostWheel.ringGradient.map {
            .init(color: Color(red: $0.1, green: $0.2, blue: $0.3), location: $0.0)
        }, center: .center)
    }

    private func handleFill(_ value: BoostWheel.HSB) -> AnyShapeStyle {
        let base = color(value)
        if active { return AnyShapeStyle(base) }
        return AnyShapeStyle(LinearGradient(colors: [Color(white: max(0, value.brightness - 0.13)), base],
                                           startPoint: .top, endPoint: .bottom))
    }

    private func handle(_ id: BoostWheel.Handle, _ value: BoostWheel.HSB) -> some View {
        let radius = id == .big ? BoostWheel.bigHandleRadius : BoostWheel.smallHandleRadius
        let diameter = 2 * radius + (id == .big ? 4 : 3)
        let edge = active ? color(BoostWheel.HSB(value.hue, value.saturation * 0.2, value.brightness + 0.65 * (1 - value.brightness))) : Color(white: 0.84)
        return Circle().fill(handleFill(value))
            .padding(3)
            .background(Circle().fill(.white))
            .overlay(Circle().stroke(edge, lineWidth: 0.5))
            .frame(width: diameter, height: diameter)
            .compositingGroup()
            .shadow(color: .black.opacity(0.10), radius: 3)
            .scaleEffect(scale(id))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered == id)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: dragging == id)
            .onHover { if $0 { hovered = id } else if hovered == id { hovered = nil } }
    }

    var body: some View {
        GeometryReader { geo in
            let c = geo.size.width / 2
            let position = BoostWheel.handles(hue: hue, strength: strength, darkHue: darkHue)
            // Reset removes the tint but leaves the grey handles at their last positions.
            let h = active ? position : lastHandles ?? position
            let showOrbit = inside || dragging != nil
            let big = CGPoint(x: c + h.big.x, y: c + h.big.y), small = CGPoint(x: c + h.small.x, y: c + h.small.y)
            let previewStrength = active && strength == 0 ? BoostWheel.restRadius / BoostWheel.maxRadius : strength
            let accentHSB = BoostWheel.accent(hue: hue, strength: previewStrength, darkHue: darkHue)
            let accent = color(accentHSB)
            let tint = BoostWheel.tint(hue: hue, strength: previewStrength)
            ZStack {
                ZStack {
                    Color.white
                    if active {
                        spectrum.opacity(0.06)
                    } else {
                        LinearGradient(colors: [Color(white: 0.95), Color(white: 0.99)], startPoint: .top, endPoint: .center)
                    }
                    Canvas { ctx, s in
                        for x in stride(from: 3.0, to: s.width - 3, by: 4) {
                            for y in stride(from: 3.0, to: s.height - 3, by: 4) {
                                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.black.opacity(0.095)))
                            }
                        }
                        guard showOrbit else { return }
                        // The orbit both handles are on, and the arc from the big one to the small one.
                        let r = hypot(h.big.x, h.big.y)
                        ctx.stroke(Path(ellipseIn: CGRect(x: c - r, y: c - r, width: 2 * r, height: 2 * r)), with: .color(Color(white: 0.92)), lineWidth: 1.5)
                        let sweep = BoostWheel.connectorSweep(big: h.big, small: h.small)
                        if sweep > 0 {
                            var line = Path()
                            let start = atan2(h.big.y, h.big.x)
                            line.addArc(center: CGPoint(x: c, y: c), radius: r,
                                        startAngle: Angle(radians: start), endAngle: Angle(radians: start + sweep),
                                        clockwise: false)
                            ctx.stroke(line, with: .color(accent), lineWidth: 2)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 5, y: 1)
                if active {
                    RoundedRectangle(cornerRadius: 15.5, style: .continuous)
                        .inset(by: 3.5)
                        .stroke(spectrum, lineWidth: 7)
                } else {
                    // Arc's frame: brushed metal, dark at the top left and right, light at the bottom.
                    RoundedRectangle(cornerRadius: 15.5, style: .continuous)
                        .inset(by: 3.5)
                        .stroke(Self.metal, lineWidth: 7.1)
                }
                handle(.small, accentHSB).position(small)
                // Align the tint handle's half-point outline without moving
                // its picking coordinates or the orbit.
                handle(.big, tint).position(x: big.x + 0.25, y: big.y)
            }
            .contentShape(Rectangle())
            .onHover { inside = $0 }
            .onChange(of: position, initial: true) { _, value in
                if active { lastHandles = value }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if dragging == nil { editing(true) }
                    let offset = CGPoint(x: g.location.x - c, y: g.location.y - c)
                    // A press takes the handle under it; one on the small dot keeps the big one still.
                    let grabbed = dragging ?? BoostWheel.grabbedHandle(at: g.startLocation, big: big, small: small)
                    dragging = grabbed
                    if grabbed == .small {
                        setDarkHue(BoostWheel.darkHue(pickedAt: offset, hue: hue))
                    } else {
                        let picked = BoostWheel.pick(offset)
                        set(picked.hue, picked.strength)
                    }
                }
                .onEnded { _ in dragging = nil; editing(false) })
        }
    }
}

/// The Code panel's editor: dark, monospaced, no smart quotes.
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let tv = FirstClickTextView(frame: .zero)
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        scroll.documentView = tv
        tv.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.backgroundColor = NSColor(srgbRed: 0.13, green: 0.13, blue: 0.15, alpha: 1)
        tv.textColor = NSColor(white: 0.92, alpha: 1)
        tv.insertionPointColor = .white
        tv.textContainerInset = NSSize(width: 10, height: 10)
        tv.delegate = context.coordinator
        tv.string = text
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        let tv = view.documentView as! NSTextView
        if tv.string != text { tv.string = text }
        context.coordinator.text = $text
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func textDidChange(_ n: Notification) { if let tv = n.object as? NSTextView { text.wrappedValue = tv.string } }
    }
}

/// The panel isn't key while the page has the keyboard, and a text view ignores the click that makes
/// its window key, so the code took a second click before it could be typed in (#478).
private final class FirstClickTextView: NSTextView {
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if let panel = window as? BoostEditorPanel, !panel.isKeyWindow { panel.makeKey() }
        super.mouseDown(with: event)
    }
}

/// A control's look with the pointer on it or not (#1045: Arc's buttons react to the pointer).
private struct Hovering<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @State private var hovered = false
    var body: some View { content(hovered).onHover { hovered = $0 } }
}

/// The editor beside the page. A borderless window can't become key on its own, so the code editor
/// never got the keyboard (#478); with `becomesKeyOnlyIfNeeded` only a click in the text takes it,
/// and the page keeps it for everything else.
private final class BoostEditorPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The editor sits beside the page, which keeps the keyboard: its first click acts, as Arc's does.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension Notification.Name {
    static let craShowBoostsLibrary = Notification.Name("craShowBoostsLibrary")
}
