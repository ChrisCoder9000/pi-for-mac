import AppKit

@main @MainActor
struct Check {
    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let app = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
        precondition(app.bundleIdentifier == "local.pi.desktop")
        let folder = URL(fileURLWithPath: CommandLine.arguments[2])
        NSApp.applicationIconImage = NSImage(contentsOf: app.url(forResource: "AppIcon", withExtension: "icns")!)
        let licenses = app.url(forResource: "licenses", withExtension: nil)!
        let framework = app.privateFrameworksURL!.appendingPathComponent("Cra Framework.framework")
        let engine = Bundle(url: framework)!.infoDictionary!["CFBundleShortVersionString"] as! String
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let w = PiAboutPanel.make(info: app.infoDictionary!, chromium: engine, licenses: licenses)
            w.appearance = NSAppearance(named: appearance)
            guard let view = w.contentView else { fatalError() }
            precondition(w.frame.size == NSSize(width: 360, height: 262) && !w.isVisible)
            precondition(w.styleMask.contains(.closable) && !w.styleMask.contains(.resizable))
            let labels = view.subviews.compactMap { $0 as? NSTextField }
            precondition(labels.count == 4 && labels.first?.stringValue == "Pi")
            precondition(labels[1].stringValue.contains(app.infoDictionary!["CFBundleShortVersionString"] as! String))
            precondition(labels[2].stringValue.hasSuffix(engine))
            for line in labels {
                precondition(line.isSelectable && line.intrinsicContentSize.width <= line.bounds.width)
                precondition(view.bounds.contains(line.frame))
            }
            let links = view.subviews.compactMap { $0 as? NSTextView }.first!
            let text = links.textStorage!
            var urls: [URL] = []
            text.enumerateAttribute(.link, in: NSRange(location: 0, length: text.length)) { value, _, _ in
                if let url = value as? URL { urls.append(url) }
            }
            precondition(urls.count == 4 && urls.last == licenses && urls.filter { $0.scheme == "https" }.count == 3)
            precondition(links.isSelectable && !links.isEditable)
            view.layoutSubtreeIfNeeded()
            let lm = links.layoutManager!
            lm.ensureLayout(for: links.textContainer!)
            precondition(lm.usedRect(for: links.textContainer!).height <= links.bounds.height)
            let frame = view.superview!
            let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)!
            frame.cacheDisplay(in: frame.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
            print("PASS \(name) frame 360 × 262, independent app and engine versions, 4 attribution links and no clipped text")
            w.close()
        }
    }
}
