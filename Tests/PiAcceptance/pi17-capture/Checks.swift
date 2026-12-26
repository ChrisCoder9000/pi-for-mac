import AppKit
import CraEngine

@MainActor enum AppDelegate {
    static let pasteboard = NSPasteboard.withUniqueName()
}
enum CraLog { static func note(_ text: String) { print(text) } }
extension CraBrowser {
    func captureScreenshot(params: String, done: (String?, String?) -> Void) { fatalError("unexpected page request") }
}
struct KeyBindingRegistry {
    static let shared = KeyBindingRegistry()
    let id = ""
    func action(for event: NSEvent) -> Self? { fatalError("unexpected key") }
}

// A plain NSWindow is used in --displays mode. In the portable fixture only,
// replace the backing factor and keep the window far outside every display.
final class FixtureWindow: NSWindow {
    var scale: CGFloat = 1
    override var backingScaleFactor: CGFloat { scale }
}

@main @MainActor
enum Checks {
    static let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CRA_DATA_DIR"]!)
    static let large = CGSize(width: 1200, height: 900)
    static let small = CGSize(width: 620, height: 460)
    static let w = 1080, h = 720

    static func check(_ condition: Bool, _ why: String) {
        if !condition { fputs("FAIL \(why)\n", stderr); exit(1) }
    }

    static func move(_ window: NSWindow, to scale: CGFloat, size: CGSize) {
        if let fixture = window as? FixtureWindow {
            fixture.scale = scale
            fixture.setFrame(CGRect(origin: CGPoint(x: -10000 * scale, y: -10000), size: size), display: false)
            fixture.contentView?.viewDidChangeBackingProperties()
        } else {
            guard let screen = NSScreen.screens.first(where: { $0.backingScaleFactor == scale }) else {
                fputs("--displays requires both a 1x and a 2x display\n", stderr)
                exit(2)
            }
            window.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2,
                                   width: size.width, height: size.height), display: false)
            let timeout = Date().addingTimeInterval(1)
            while window.backingScaleFactor != scale && Date() < timeout {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            }
            check(window.screen === screen, "window did not move to \(scale)x screen")
        }
        check(!window.isVisible && window.backingScaleFactor == scale, "hidden window backing scale \(scale)x")
        window.contentView?.layoutSubtreeIfNeeded()
        print("  \(Int(scale))x \(window.frame)")
    }

    static func bitmap(_ width: Int, _ height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
    }

    // Only the fixture rect is coloured, so an incorrect crop includes a transparent border.
    static func page(_ size: CGSize, scale: CGFloat, rect: CGRect) -> CapturePixels {
        let context = bitmap(Int(size.width * scale), Int(size.height * scale))
        context.setFillColor(red: 0, green: scale == 1 ? 0.6 : 0.35, blue: 0.6, alpha: 1)
        context.fill(CGRect(x: rect.minX * scale, y: (size.height - rect.maxY) * scale, width: CGFloat(w), height: CGFloat(h)))
        return CapturePixels(image: context.makeImage()!, grey: nil)
    }

    // Render the visible card (picture, sheet and tools) in backing pixels, independently
    // of the export path, which renders just the sheet at the original capture resolution.
    static func preview(_ editor: CaptureEditorView, _ name: String) throws -> CGImage {
        let card = editor.sheet.superview!, scale = card.window!.backingScaleFactor
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(card.bounds.width * scale),
            pixelsHigh: Int(card.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = card.bounds.size
        card.cacheDisplay(in: card.bounds, to: rep)
        let image = rep.cgImage!
        try CaptureView.png(image)!.write(to: output.appendingPathComponent(name + ".png"))
        return image
    }

    // The toolbar and rounded corners are deliberately absent from the export.
    // Compare each annotation separately so a large rectangle cannot mask missing glyphs.
    static func masks(_ image: CGImage) -> [String: Set<Int>] {
        let context = bitmap(w, h)
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        defer { withExtendedLifetime(context) {} }
        func mask(_ xs: Range<Int>, _ ys: Range<Int>, _ matches: (UInt8, UInt8, UInt8) -> Bool) -> Set<Int> {
            var result: Set<Int> = []
            for y in ys {
                for x in xs {
                    let i = y * w + x, offset = i * 4
                    if matches(pixels[offset], pixels[offset+1], pixels[offset+2]) { result.insert(i) }
                }
            }
            return result
        }
        return [
            "shape": mask(800..<1010, 530..<680) { $0 > 140 && $1 < 90 && $2 < 90 },
            "stroke": mask(20..<160, 80..<260) { max($0, $1, $2) < 80 },
            "band": mask(300..<780, 300..<420) { max($0, $1, $2) < 80 },
            "text": mask(300..<780, 300..<420) { min($0, $1, $2) > 180 }
        ]
    }

    static func compare(_ before: CGImage, _ after: CGImage, _ exported: CGImage, scale: CGFloat) {
        check(exported.width == w && exported.height == h, "unexpected PNG dimensions")
        let context = bitmap(w, h)
        context.draw(exported, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        defer { withExtendedLifetime(context) {} }
        for i in [0, w - 1, (h - 1) * w, w * h - 1, 684 * w + 62, 115 * w + 750] {
            check(pixels[i*4] < 5 && abs(Int(pixels[i*4+1]) - (scale == 1 ? 153 : 89)) < 5 &&
                  abs(Int(pixels[i*4+2]) - 153) < 5 && pixels[i*4+3] == 255, "crop, undo or toolbar leaked at \(i)")
        }
        let first = masks(before), last = masks(after), saved = masks(exported)
        for key in ["text", "band", "stroke", "shape"] {
            let original = first[key]!
            check(original.count > 150, "missing \(key) in original preview")
            func overlap(_ other: Set<Int>) -> Double {
                Double(original.intersection(other).count) / Double(original.union(other).count)
            }
            let moved = overlap(last[key]!), png = overlap(saved[key]!)
            print("  \(key) \(original.count) pixels, moved IoU \(moved), saved IoU \(png)")
            check(min(moved, png) >= 0.93, "\(key) differs after display change")
        }
    }

    static func capture(_ window: NSWindow, from scale: CGFloat, retake: Bool) throws {
        let name = retake ? "retake" : "first"
        let frame = window.contentView!.bounds
        let browser = CraBrowser(spareWithFrame: frame, profilePath: nil)
        let rect = CGRect(x: 20, y: 30, width: CGFloat(w) / scale, height: CGFloat(h) / scale)
        let view = CaptureView(frame: frame, pixels: page(frame.size, scale: scale, rect: rect), browser: browser, scale: scale)
        window.contentView = view
        view.lift(rect)
        let menu = view.subviews.compactMap { $0 as? CaptureMenu }.first!
        let file = output.appendingPathComponent(name + "-saved.png")
        var edited: Data?
        view.onEdited = { edited = $0 }
        view.perform = { action, data in
            switch action {
            case .copy: PageCommands.copyCapture(data)
            case .save:
                check(CaptureImageSaveSheet.store(data, at: file, replacing: false) == .saved, "PNG storage")
            default: fatalError("unexpected menu action")
            }
        }
        menu.run(.edit)
        let editor = view.editor as! CaptureEditorView
        let sheet = editor.sheet
        check(sheet.document.items.isEmpty, "old edits retained")
        check(editor.debug("type:Pi \(name)").contains("size=24 band="), "24pt capture text")
        editor.focus()
        sheet.insert(Easel.Item(kind: .rectangle, frame: .init(x: 850/scale, y: 570/scale, width: 110/scale, height: 80/scale), color: "#FF0000"))
        var stroke = Easel.freehand([.init(50/scale, 165/scale), .init(80/scale, 115/scale), .init(120/scale, 225/scale)])!
        stroke.color = "#000000"
        sheet.insert(stroke)
        sheet.clearPicks()
        let before = try preview(editor, name + "-before")
        move(window, to: 3 - scale, size: scale == 1 ? small : large)
        let after = try preview(editor, name + "-after")

        // A new hit on the refitted card must still reach the original item.
        let card = sheet.superview!
        let hit = sheet.convert(CGPoint(x: 900 / (3 - scale), y: 600 / (3 - scale)), from: card)
        let hitShape = sheet.document.item(at: .init(hit.x, hit.y))?.kind == .rectangle
        sheet.insert(Easel.Item(kind: .ellipse, frame: .init(x: 700/scale, y: 65/scale, width: 100/scale, height: 100/scale), color: "#FF0000"))
        editor.finish()
        let intermediate = edited
        menu.run(.edit)
        check(view.editor === editor && intermediate != nil, "reopen with undo history")
        sheet.undo(nil)
        check(sheet.document.items.count == 3, "undo after display change")
        editor.finish()
        menu.run(.copy)
        menu.run(.save)
        let data = try Data(contentsOf: file)
        check(data != intermediate && data == edited && AppDelegate.pasteboard.data(forType: .png) == data, "stale Copy or Save")
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        compare(before, after, CGImageSourceCreateImageAtIndex(source, 0, nil)!, scale: scale)

        check(hitShape, "hit testing moved")

        if !retake {
            var requested = false
            view.finish = { action, data in requested = action == .retake && data == nil }
            menu.run(.retake)
            check(requested, "Retake must request a fresh capture without stale bytes")
        }
        view.stop()
    }

    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        ReduceMotion.force(true)
        CaptureSound.enabled = false
        CaptureEditors.make = { CaptureEditorView(frame: $0, image: $1) }
        defer { AppDelegate.pasteboard.releaseGlobally() }

        let displays = CommandLine.arguments.dropFirst() == ["--displays"]
        check(displays || CommandLine.arguments.count == 1, "usage: run.sh [--displays]")
        let type: NSWindow.Type = displays ? NSWindow.self : FixtureWindow.self
        let window = type.init(contentRect: CGRect(origin: .zero, size: large), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        print("C07 \(displays ? "AppKit displays" : "simulated displays")")
        move(window, to: 1, size: large)
        try capture(window, from: 1, retake: false)
        try capture(window, from: 2, retake: true)
        print("PASS C07 Edit, resize, undo, Copy, Save and Retake in both directions")
    }
}
