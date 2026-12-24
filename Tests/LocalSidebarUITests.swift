import AppKit
import SwiftUI

// The real sidebar view and store are hosted offscreen without Chromium. All events are
// delivered to this process's own sheet. No global pointer, keyboard, or other app is used.

@MainActor final class MainWindowController: NSWindowController {
    let store = SidebarStore()
    var requestedImport = 0
    func showImport() { requestedImport += 1 }
    var windowID: UUID { store.activeWindowID }
}

// Compiled in the same file as the private production view. Render the actual
// scrollable contents independently of macOS's onscreen popover placement.
private extension ArcRestoreSheet {
    @MainActor static func captureExample() throws {
        let sample = URL(fileURLWithPath: CommandLine.arguments[1])
        let preview = try SidebarSnapshot.read(sample).spaces[0]
        precondition(preview.symbol == "bolt.fill" && preview.piAppearanceWarnings.count == 1)
        precondition(preview.piFolderPreviews.first?.icon == .arc(.star))
        precondition(preview.theme?.resolved(systemDark: false).colors != preview.theme?.resolved(systemDark: true).colors)
        let sheet = ArcRestoreSheet(firstRun: true, size: CGSize(width: 1000, height: 710),
            destinations: [], defaultProfile: "Default", moreSources: {}, revision: { nil }, finish: { _, _ in })
        let host = NSHostingView(rootView: sheet.details(preview))
        let panel = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: host.fittingSize),
                             styleMask: [.borderless], backing: .buffered, defer: false)
        panel.alphaValue = 0
        panel.contentView = host
        panel.orderBack(nil)
        defer { panel.orderOut(nil) }
        SheetSmoke.wait(0.35)
        host.layoutSubtreeIfNeeded()
        try SheetSmoke.save(panel, as: "sheet-appearance")
        // The three rows used to share an index with the warning in LazyVStack.
        // Check the actual rendered bands of this fixed 446 by 401 pt fixture.
        // Comparing luminosity within a band works in both light and dark mode.
        let bytes = try Data(contentsOf: AppPaths.file("sheet-appearance.png"))
        guard let image = NSBitmapImageRep(data: bytes) else { exit(12) }
        func ink(_ r: CGRect) -> Bool {
            let scale = Double(image.pixelsWide) / 446
            var low = 1.0, high = 0.0
            for y in Int(r.minY * scale)..<Int(r.maxY * scale) {
                for x in Int(r.minX * scale)..<Int(r.maxX * scale) {
                    guard let c = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    let brightness = c.redComponent + c.greenComponent + c.blueComponent
                    low = min(low, brightness / 3)
                    high = max(high, brightness / 3)
                }
            }
            return high - low > 0.2
        }
        precondition(ink(CGRect(x: 19, y: 189, width: 21, height: 18)), "Folder star missing")
        precondition(ink(CGRect(x: 48, y: 189, width: 108, height: 18)), "Folder title missing")
        precondition(ink(CGRect(x: 68, y: 240, width: 118, height: 13)), "First Favorite missing")
        print("PASS appearance details with two variants, folder star and Space symbol warning")
    }
}

@main
struct SheetSmoke {
    @MainActor static func wait(_ delay: Double) {
        let until = Date(timeIntervalSinceNow: delay)
        while Date() < until {
            if let event=NSApp.nextEvent(matching:.any, until:Date(timeIntervalSinceNow:0.02), inMode:.default, dequeue:true) {
                if event.window?.isSheet == true { event.window?.sendEvent(event) }
            }
        }
    }
    @MainActor static func save(_ sheet: NSWindow, as label: String) throws {
        if let v = sheet.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
            v.cacheDisplay(in: v.bounds, to: rep)
            let ctx = NSGraphicsContext(bitmapImageRep: rep)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = ctx
            NSColor.windowBackgroundColor.setFill()
            v.bounds.fill(using: .destinationOver)
            NSGraphicsContext.restoreGraphicsState()
            try rep.representation(using: .png, properties: [:])!.write(to: AppPaths.file("\(label).png"))
        }
    }
    @MainActor static func click(_ root: AnyObject, title: String, depth: Int = 0) -> Bool {
        guard depth < 40 else { return false }
        let label:String = (root.accessibilityLabel?() ?? "") + (root.accessibilityTitle?() ?? "")

        if let role = root.accessibilityRole?(), role == .button, label.contains(title) {
            return root.accessibilityPerformPress?() ?? false
        }
        let children = root.accessibilityChildren?() ?? []
        for child in children {
            if click(child as AnyObject, title: title, depth: depth+1) { return true }
        }
        return false
    }
    @MainActor static func press(_ sheet: NSWindow, _ title: String) -> Bool {
        if click(sheet, title:title) { return true }
        guard let view=sheet.contentView else {return false}
        let p: NSPoint
        if view.bounds.width > 950 && !title.hasPrefix("Add ") {
            let fromTop: CGFloat = title.hasPrefix("Import from Another Browser") ? 301 : 480
            p = NSPoint(x: view.bounds.width / 4, y: view.bounds.height - fromTop)
        } else if view.bounds.width > 950 {
            p = NSPoint(x: view.bounds.width / 2 + 330, y: (view.bounds.height - 710) / 2 + 39)
        } else {
            p = NSPoint(x: title.hasPrefix("Import from Another Browser") ? 235 : view.bounds.width - 80, y: 39)
        }
        guard let target=view.hitTest(view.superview!.convert(p, from:nil)) else { return false }

        if let btn=target as? NSButton {btn.performClick(nil); return true}
        for kind in [NSEvent.EventType.leftMouseUp,.leftMouseDown] {
            let e=NSEvent.mouseEvent(with:kind, location:p, modifierFlags:[], timestamp:ProcessInfo.processInfo.systemUptime, windowNumber:sheet.windowNumber, context:nil, eventNumber:1, clickCount:1, pressure:1)!
            if kind == .leftMouseUp { NSApp.postEvent(e,atStart:true) } else { sheet.sendEvent(e) }
        }
        return true
    }
    @MainActor static func main() throws {
        let env=ProcessInfo.processInfo.environment
        guard env["CRA_ARC_DIR"]?.hasSuffix("/Tests/Fixtures/Arc") == true, env["CRA_DATA_DIR"]?.hasSuffix("/sheet-fixture") == true else { exit(11) }
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        app.applicationIconImage = NSImage(contentsOfFile: "build/pi-icon/segments-glass.png") ?? app.applicationIconImage
        let w = NSWindow(contentRect: NSRect(x:-5000, y:-5000, width: 1330, height:870), styleMask:[.titled], backing:.buffered, defer:false)
        let controller = MainWindowController(window:w)
        // The standalone harness lacks Pi's bundle defaults. Use the same
        // transition as Settings so the profile list exists before preview.
        controller.store.setFavoritesShared(true)
        let priorFavorites = controller.store.orderedSpaces.first?.favoritesContainerID
        precondition(controller.store.document.profileFavorites?.first?.containerID == priorFavorites)
        w.alphaValue = 0
        w.orderBack(nil)
        controller.restoreArcSidebar(firstRun:true)
        wait(0.9)
        guard let sheet = w.attachedSheet else { print("No sheet"); exit(2) }
        try save(sheet, as:"sheet-initial")
        if env["PI_WELCOME_FRAMES"] == "1" {
            for (seconds, sample) in [(2.0, "studio"), (2.2, "colors"), (4.5, "wide"), (7.7, "notes")] {
                wait(seconds)
                try save(sheet, as: "sheet-" + sample)
            }
        }
        guard press(sheet, "Preview Spaces") else { print("Preview control not found"); exit(3) }
        wait(1)
        try save(sheet, as:"sheet-preview")
        try ArcRestoreSheet.captureExample()
        guard press(sheet, "Add 2 Spaces") else { print("Add control not found"); exit(4) }
        wait(1)
        let spaces=controller.store.orderedSpaces.map(\.title)
        print("Saved:",spaces, "tab count",controller.store.allTabs().count)
        guard spaces.contains("Work"), spaces.contains("Home"), controller.store.allTabs().count >= 5,
              w.attachedSheet == nil else { exit(5) }
        let restored = SidebarStore()
        precondition(restored.orderedSpaces.map(\.title) == spaces)
        precondition(PiSidebarHistory.previousSources.count == 2)
        let portable = PiSpaceFile(restored.document)
        let bytes = try JSONEncoder().encode(portable)
        let decoded = try JSONDecoder().decode(PiSpaceFile.self, from: bytes)
        let prepared = try decoded.plan()
        // Home and Personal reference the same two Favorites. Each Space needs
        // a complete copy when exported alone. Applying both must deduplicate them.
        precondition(prepared.spaces.count == 3 && prepared.tabCount == 13)
        precondition(prepared.spaces[0].favorites.count == 2 && prepared.spaces[1].favorites.count == 2)
        precondition(!PiSpaceFile.web("file:///private") && !PiSpaceFile.web("pinote:///abc"))
        precondition(!PiSpaceFile.web("https://person:secret@example.com"))
        precondition(!PiSpaceFile.web("javascript:alert(1)") && PiSpaceFile.web("https://example.com"))
        var invalid = decoded
        invalid.piSpaceFormat = 300
        do { _ = try invalid.plan(); fatalError("Unknown format accepted") }
        catch is ImportError {}
        try PiSidebarHistory.undo(in: restored)
        let reset = SidebarStore()
        precondition(reset.orderedSpaces.count == 1 && PiSidebarHistory.previousSources.isEmpty)
        precondition(reset.orderedSpaces.first?.favoritesContainerID == priorFavorites)
        try PiSidebarHistory.save(before: reset.document, after: controller.store.document, sources: ["abc"])
        do { try PiSidebarHistory.undo(in: reset); fatalError("Changed sidebar was overwritten") }
        catch PiSidebarHistory.Failure.changed { precondition(reset.orderedSpaces.count == 1) }
        let result = reset.apply(prepared, includeArchive: false, includeSettings: false)
        precondition(result.spaces == 3 && result.tabs == 11)
        controller.restoreArcSidebar(firstRun: true)
        wait(0.7)
        guard let menu = w.attachedSheet, press(menu, "Import from Another Browser…") else { exit(8) }
        wait(0.7)
        precondition(controller.requestedImport == 1 && w.attachedSheet == nil)
        print("PASS welcome route into full multi-browser import")
        print("Fresh start, preview, restore, dismiss, reload, portable file, undo and conflict protection passed.")
    }
}
