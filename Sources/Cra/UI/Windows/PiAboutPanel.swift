import AppKit

/// The app and its embedded engine have independent version numbers. Both need
/// to survive copying the text of the panel into a bug report.
@MainActor
final class PiAboutPanel {
    static let shared = PiAboutPanel()
    private var panel: NSWindow?

    func show(chromium: String) {
        if panel == nil {
            panel = Self.make(info: Bundle.main.infoDictionary ?? [:], chromium: chromium,
                              licenses: Bundle.main.url(forResource: "licenses", withExtension: nil))
            panel?.center()
        }
        let icon = panel?.contentView?.subviews.compactMap { $0 as? NSImageView }.first
        icon?.image = NSApp.applicationIconImage
        panel?.makeKeyAndOrderFront(nil)
    }

    static func make(info: [String: Any], chromium: String, licenses: URL?) -> NSWindow {
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        let build = info["CFBundleVersion"] as? String ?? ""
        let frame = NSRect(x: 0, y: 0, width: 360, height: 262)
        let style: NSWindow.StyleMask = [.titled, .closable]
        let content = NSWindow.contentRect(forFrameRect: frame, styleMask: style)
        let window = NSWindow(contentRect: content, styleMask: style, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = L10n.tr("About Pi")
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.identifier = NSUserInterfaceItemIdentifier("PiAbout")
        let view = NSView(frame: NSRect(origin: .zero, size: content.size))
        window.contentView = view
        let image = NSImageView(frame: NSRect(x: 148, y: 150, width: 64, height: 64))
        image.imageScaling = .scaleProportionallyUpOrDown
        image.image = NSApp.applicationIconImage
        image.setAccessibilityLabel("Pi")
        view.addSubview(image)

        func line(_ value: String, centerY: CGFloat, heading: Bool = false) {
            let field = NSTextField(labelWithString: value)
            field.font = heading ? .boldSystemFont(ofSize: 13) : .systemFont(ofSize: 11)
            field.alignment = .center
            field.isSelectable = true
            field.allowsDefaultTighteningForTruncation = true
            field.frame = NSRect(x: 10, y: centerY - 9, width: 340, height: 18)
            view.addSubview(field)
        }
        line("Pi", centerY: 133, heading: true)
        line(L10n.tr("Version \(version) (\(build))"), centerY: 109)
        line(L10n.tr("Chromium Engine Version \(chromium)"), centerY: 95)
        line(L10n.tr("Open source under the MIT License"), centerY: 73)

        // Preserve the actual upstream credit even in Pi’s branded catalogs.
        let upstream = "Cra"
        let source = L10n.tr("Pi source code")
        let notices = L10n.tr("third-party licenses")
        let credits = NSMutableAttributedString(string: L10n.tr("Pi is built on \(upstream) and Chromium.") + "\n")
        credits.append(NSAttributedString(string: L10n.tr("Explore the \(source) and\n\(notices).")))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let full = NSRange(location: 0, length: credits.length)
        credits.addAttributes([.font: NSFont.systemFont(ofSize: 11), .paragraphStyle: paragraph,
                               .foregroundColor: NSColor.labelColor], range: full)
        func link(_ name: String, to url: URL?) {
            let range = (credits.string as NSString).range(of: name)
            guard let url, range.location != NSNotFound else { return }
            credits.addAttributes([.link: url, .foregroundColor: NSColor.linkColor,
                                   .underlineStyle: NSUnderlineStyle.single.rawValue],
                                  range: range)
        }
        link("Cra", to: URL(string: "https://github.com/crabrowser/cra"))
        link("Chromium", to: URL(string: "https://www.chromium.org/"))
        link(source, to: URL(string: "https://github.com/ChrisCoder9000/pi-for-mac"))
        link(notices, to: licenses ?? URL(string: "https://github.com/ChrisCoder9000/pi-for-mac/tree/main/resources/licenses"))
        let links = NSTextView(frame: NSRect(x: 12, y: 15, width: 336, height: 45))
        links.isEditable = false
        links.isSelectable = true
        links.isRichText = true
        links.drawsBackground = false
        links.textStorage?.setAttributedString(credits)
        view.addSubview(links)
        window.initialFirstResponder = links
        return window
    }
}
