import AppKit
import CraCore

/// Boosts from the gallery (crabrowser.app/boosts) and Share Boost… links. The site's Open in Cra
/// button is a `cra-boost:` address with the boost packed in it (SharedBoost): macOS hands it to Cra
/// from any browser, and a Cra page's click on one comes here directly (AppLinkPrompt, CraEngine's
/// OnBeforeBrowse). Nothing is added without the user's yes, and only a boost's look ever is: the
/// format has no JavaScript, and CSS that would load anything is refused (`SharedBoost.problems`).
@MainActor
enum BoostInstall {
    /// Whether `url` is a boost to install. Then it is dealt with here and must not load or open.
    static func isBoostLink(_ url: String) -> Bool {
        url.lowercased().hasPrefix(SharedBoost.installScheme + ":")
    }

    /// Describe only the parsed visual payload. AppDialog renders this as scrollable,
    /// literal text. No external page is opened to provide a preview.
    static func styleReview(_ shared: SharedBoost) -> String {
        var lines = ["Applies to \(shared.host) and its subdomains across Pi profiles. No JavaScript is included."]
        let visual = shared.boost()
        var effects: [String] = []
        if visual.strength > 0 {
            effects.append(String(format: "Tint %.0f° at %.0f%%, accent offset %.0f°", visual.hue * 360, visual.strength * 100, visual.darkHue * 360))
        }
        if visual.invert { effects.append("Invert lightness") }
        for (name, value) in [("Contrast",visual.contrast), ("Brightness",visual.brightness), ("Saturation",visual.saturation)] where value != 50 {
            effects.append(name + " " + String(format: "%.1f", value))
        }
        if let font = shared.font { effects.append("Font · " + font) }
        if visual.textScale != 1 { effects.append(String(format: "Text size %.1f%%", visual.textScale * 100)) }
        if visual.textCase != .none { effects.append("Case · " + visual.textCase.title) }
        if !effects.isEmpty { lines.append(effects.joined(separator: "\n")) }
        if !visual.zapped.isEmpty {
            lines.append("Hidden elements (\(visual.zapped.count))\n" + visual.zapped.joined(separator: "\n"))
        }
        if !visual.css.isEmpty { lines.append("Custom CSS\n" + visual.css) }
        return lines.joined(separator: "\n\n")
    }

    /// Asks over `window` (the page's, or the front browser window) whether to add the boost.
    static func offer(_ url: String, over window: NSWindow?, from page: String) {
        guard let app = NSApp.delegate as? AppDelegate else { return }
        guard let window = window ?? app.main?.window else { return }
        // One question at a time: a page asking again while it is up gets nothing.
        guard window.attachedSheet == nil else {
            CraLog.note("boost link from \(page) while a sheet is up, ignored")
            return
        }
        guard let shared = SharedBoost.from(link: url) else {
            CraLog.note("boost link from \(page) doesn't read")
            AppDialog(title: L10n.tr("This Boost Link Doesn’t Work"),
                      message: L10n.tr("It may have been cut short when it was copied.")).present(over: window) { _ in }
            return
        }
        let problems = shared.problems
        guard problems.isEmpty else {
            CraLog.note("boost link from \(page) refused: \(problems.joined(separator: " "))")
            AppDialog(title: L10n.tr("Cra Can’t Add “\(shared.name)”"),
                      message: problems.joined(separator: "\n")).present(over: window) { _ in }
            return
        }
        let store = app.store
        guard let source = app.boostDestination(for: window) else {
            AppDialog(title: "Open this Boost in a regular browser window", message: "Private windows do not load or install site changes.").present(over: window) { _ in }
            return
        }
        // A built-in keeps its place: a link that shares its name is added beside it.
        let existing = source.boosts.first { $0.host == shared.host && $0.name == shared.name && $0.pendingSource == nil && !BuiltInBoosts.isBuiltIn($0.id) }
        var message = "Profile · \(store.profileName(source.profileID))\n\n" + styleReview(shared)
        if let about = shared.about, !about.isEmpty { message += "\n\nFrom the author\n" + about }
        if !store.settings.boostsEnabled { message += "\n\nAdding this will turn Boosts on." }
        if existing != nil { message += "\n\n" + "This replaces your existing Boost by that name on \(shared.host), including any code." }
        CraLog.note("boost link from \(page) offers \(shared.host)")
        let alert = AppDialog(title: L10n.tr("Add the “\(shared.name)” Boost to \(shared.host)?"), message: message,
                              actions: [DialogAction(existing == nil ? L10n.tr("Add Boost") : L10n.tr("Replace Boost")), .cancel])
        alert.present(over: window) { response in
            guard response == .alertFirstButtonReturn, app.boostDestination(for: window) === source else { return }
            // The user may have edited or replaced the local record in another window.
            if let existing, source.boost(existing.id) != existing { return }
            var boost = shared.boost()
            if let existing { boost.id = existing.id }
            source.add(boost)
            store.settings.boostsEnabled = true
            CraLog.note("boost added for \(shared.host)")
            (app.mainWindows.first { $0.window === window } ?? app.main)?.showToast(L10n.tr("Boost Added"))
        }
    }

    /// Share Boost…: the boost's look in a crabrowser.app link, copied. A boost's JavaScript stays
    /// on this Mac, and the toast says so.
    static func share(_ boost: Boost, toast: (String) -> Void) {
        let shared = SharedBoost(boost)
        guard let link = shared.link else {
            toast(shared.isEmpty ? L10n.tr("This Boost Doesn’t Change Anything Yet") : L10n.tr("This Boost Can’t Be Shared"))
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        toast(boost.js.isEmpty ? L10n.tr("Copied Boost URL") : L10n.tr("Copied Boost URL, Without Its JavaScript"))
    }

    /// Whether Share Boost… has anything to share.
    static func canShare(_ boost: Boost) -> Bool { SharedBoost(boost).link != nil }
}
