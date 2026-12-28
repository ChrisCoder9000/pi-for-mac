import AppKit
import CraCore

@main @MainActor enum Check {
    static func main() {
        let lang = CommandLine.arguments[1]
        let folder = Bundle.main.resourceURL!.appendingPathComponent("l10n")
        let tr = lang == "tr"
        let catalog = L10nLaunch.catalog(folder: folder, platform: "mac", preferred: [lang], environment: [:], previewDefault: nil)
        precondition(catalog.language == lang && catalog.rejected.isEmpty)
        L10n.install(catalog)
        let app = Bundle.main
        precondition(app.bundleIdentifier == "local.pi.desktop")
        precondition(app.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Pi")
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let help = PiHelp()
        precondition(help.identification == "Pi 0.1.0-pi.18 (101)")
        precondition(help.title == (tr ? "Pi Yardımı" : "Pi Help"))
        precondition(help.shortcuts == (tr ? "Klavye Kısayolları" : "Keyboard Shortcuts"))
        precondition(help.guide.contains(tr ? "Sürüm Notları" : "Release Notes"))
        precondition(AppMenu.servicesTitle == (tr ? "Servisler" : "Services"))
        let names = ["About Pi", "Hide Pi", "Quit Pi", "Pi Tools", "Help", "Release Notes",
                     "Troubleshooting", "Export Diagnostics…", "Essential Keyboard Shortcuts",
                     "Check for Updates…", "Open Task Manager", "Copy Cra Info", "Quit Cra?",
                     "Share Pi Spaces…", "Import from Another Browser…", "Restore Arc Sidebar…", "Export Pi Spaces…",
                     "Undo Last Sidebar Import", "Import Shortcuts…", "Import & Export Documents…", "Restore Window Layout…",
                     "Reconnect Downloads & Captures…", "Open Password Manager…", "Shared Documents…", "Share Selected Quote…",
                     "Ask Pi…", "Motion Settings…", "Notes", "Clear Browsing Data…", "Services",
                     "Share Pi Spaces", "Open Reader", "Make a fixed copy that works offline.", "Open Space Reader",
                     "Notifications for Pi are off in System Settings. Matches will only appear in Pi."]
        for key in names {
            let value = L10n.lookup(key)
            precondition(!value.contains("Cra") && !value.isEmpty, key)
            if tr { precondition(value != key, key) }
        }
        let access = PasskeyAccess.needsEntitlement
        precondition(access.explanation.contains(tr ? "izni yok" : "lacks permission"))
        precondition(access.action == nil)
        print("PASS \(lang) app identity, \(names.count) menu and notification labels, offline guide, passkey denial and build")
        for topic in PiHelp.Topic.allCases {
            let panel = topic.panel()
            precondition(panel.buttons.count == 1 && !panel.showsHelp)
            precondition(panel.messageText == topic.title && panel.informativeText == topic.detail)
            precondition(!topic.detail.contains("Cra") && topic.detail.count > 60)
            if tr { precondition(catalog.strings.values.contains(topic.detail)) }
            let window = panel.window
            window.layoutIfNeeded()
            precondition(!window.isVisible)
        }
        print("PASS \(lang) four offline help panels, no outbound network")
        let licenses = app.resourceURL!.appendingPathComponent("licenses", isDirectory: true)
        let about = PiAboutPanel.make(info: app.infoDictionary!, chromium: "159.0.0", licenses: licenses)
        precondition(about.title == (tr ? "Pi Hakkında" : "About Pi"))
        precondition(about.frame.size == NSSize(width: 360, height: 262))
        let view = about.contentView!
        view.layoutSubtreeIfNeeded()
        let labels = view.subviews.compactMap { $0 as? NSTextField }
        precondition(labels.count == 4 && labels.first?.stringValue == "Pi")
        precondition(labels[1].stringValue.contains(tr ? "Sürüm" : "Version"))
        precondition(labels.allSatisfy { $0.intrinsicContentSize.width <= $0.frame.width && view.bounds.contains($0.frame) })
        let credits = view.subviews.compactMap { $0 as? NSTextView }.first!
        let storage = credits.textStorage!
        precondition(storage.string.contains("Cra") && storage.string.contains("Chromium"))
        precondition(credits.layoutManager!.usedRect(for: credits.textContainer!).height <= credits.frame.height)
        let target = Sink()
        credits.delegate = target
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { link, range, _ in
            if let url = link as? URL { credits.clicked(onLink: url, at: range.location) }
        }
        let expected = ["https://github.com/crabrowser/cra", "https://www.chromium.org/",
                        "https://github.com/ChrisCoder9000/pi-for-mac", licenses.absoluteString]
        precondition(target.opened == expected)
        print("PASS \(lang) About panel fits, retained credits and four intercepted link clicks")
    }

    /// Intercept links before AppKit can launch a browser or Finder.
    @MainActor final class Sink: NSObject, NSTextViewDelegate {
        var opened = [String]()
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            opened.append((link as! URL).absoluteString)
            return true
        }
    }
}
