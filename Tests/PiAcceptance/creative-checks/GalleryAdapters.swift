import Foundation

// Compile the production offer, confirmation and sharing routines against these
// stand-ins. There is deliberately no import of AppKit in this or the offer file.
final class NSWindow { var attachedSheet: Bool? }
final class BrowserHost {
    var window: NSWindow? = NSWindow()
    var toasts = [String]()
    func showToast(_ message: String) { toasts.append(message) }
}
final class AppDelegate {
    final class Store {
        var settings = AppSettings()
        func profileName(_ id: UUID?) -> String { "Default" }
    }
    @MainActor func boostDestination(for window: NSWindow) -> BoostStore? { .shared }
    let store = Store()
    var main: BrowserHost? = BrowserHost()
    var mainWindows: [BrowserHost] { [main!] }
}
@MainActor enum NSApp { static let delegate: Any? = AppDelegate() }
struct DialogAction {
    var title: String
    init(_ title: String) { self.title = title }
    static let cancel = DialogAction("Cancel")
}
enum Response { case alertFirstButtonReturn, cancelled }
@MainActor struct AppDialog {
    static var next = Response.cancelled
    static var shown = [AppDialog]()
    let title: String
    let message: String
    var actions: [DialogAction] = []
    func present(over window: NSWindow, _ answer: (Response) -> Void) {
        Self.shown.append(self)
        answer(Self.next)
    }
}
@MainActor final class NSPasteboard {
    static let general = NSPasteboard()
    enum Format { case string }
    var buffer = ""
    func clearContents() { buffer = "" }
    func setString(_ text: String, forType: Format) { buffer = text }
}
@MainActor extension CreativeChecks {
    static func offerAndInstall(_ style: Boost) -> Boost {
        // A gallery entry only has the documented presentation fields.
        let gallery = SharedBoost(style)
        let data = try! JSONEncoder().encode(gallery)
        let listing = SharedBoost.from(json:data)!
        precondition(listing.problems.isEmpty && listing.host == style.host && listing.name == style.name)
        let app = NSApp.delegate as! AppDelegate
        app.store.settings.boostsEnabled = false
        let store = BoostStore.shared
        let initial = store.boosts
        precondition(BuiltInBoosts.all.allSatisfy{ store.boost($0.id) != nil })
        let link = listing.installURL!
        precondition(BoostInstall.isBoostLink(link) && !BoostInstall.isBoostLink("https://fixture.invalid/"))
        let window = app.main!.window!
        window.attachedSheet = true
        BoostInstall.offer(link,over:window,from:"offline gallery")
        precondition(AppDialog.shown.isEmpty && store.boosts == initial)
        window.attachedSheet = nil
        BoostInstall.offer(link,over:window,from:"offline gallery")
        precondition(AppDialog.shown.count == 1 && AppDialog.shown[0].actions.count == 2)
        precondition(AppDialog.shown[0].message.contains(style.host) && store.boosts == initial && !app.store.settings.boostsEnabled)
        AppDialog.next = .alertFirstButtonReturn
        BoostInstall.offer(link,over:window,from:"offline gallery")
        let added = store.boost(forHost:style.host)!
        precondition(added.id != style.id && added.css == style.css && added.zapped == style.zapped && added.js.isEmpty)
        precondition(app.store.settings.boostsEnabled && app.main!.toasts.count == 1)
        BoostInstall.offer(link,over:window,from:"offline gallery")
        precondition(BuiltInBoosts.saved(store.boosts).count == 1 && store.boost(forHost:style.host)!.id == added.id)
        store.delete(added.id)
        precondition(BuiltInBoosts.saved(store.boosts).isEmpty)
        BoostInstall.offer(link,over:window,from:"offline gallery")
        let copy = store.boost(forHost:style.host)!
        precondition(copy.id != added.id && copy.host == style.host && copy.strength == style.strength && copy.brightness == style.brightness)
        precondition(copy.hue == style.hue && copy.css == style.css && copy.zapped == style.zapped && copy.js.isEmpty)
        print("PASS C23 — synthetic gallery entry, modal suppression, cancel, install, replacement without duplicates, remove and reinstall through BoostInstall")
        return copy
    }

    static func sharedWithoutScript(_ style: Boost) -> String {
        var notice = ""
        precondition(BoostInstall.canShare(style))
        BoostInstall.share(style) { notice = $0 }
        let text = NSPasteboard.general.buffer
        precondition(notice.contains("JavaScript") && SharedBoost.from(link:text)?.boost().js.isEmpty == true)
        precondition(SharedBoost.from(link:text)?.boost().css == style.css)
        print("PASS C23 — production sharing displayed the JavaScript omission notice and wrote a script-free link to an in-memory receiver")
        return text
    }
}
