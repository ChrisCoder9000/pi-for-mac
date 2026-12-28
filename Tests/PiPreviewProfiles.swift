import Foundation
import CoreGraphics

// Inert substitutes for the panel, pointer, network and hosted SwiftUI views.
// This executable has no connection to the app process, browser or clipboard.
struct NSImage {}
enum NSEvent { static let mouseLocation = CGPoint(x: -1, y: -1) }
enum FolderPreviewMetrics { static let windowInset: CGFloat = 2, gapFromSidebar: CGFloat = 2 }
enum CraLog { static func note(_ text: String) {} }
enum Order { case above }
class NSWindow {
    var frame = CGRect.zero, takesHoverPanels = true, sidebarSide = SidebarSide.left
    func convertToScreen(_ r: CGRect) -> CGRect { r }
    func addChildWindow(_ child: PreviewPanel, ordered: Order) { child.parent = self }
}
class NSView {
    var window: NSWindow? = NSWindow()
    let bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
    func convert(_ r: CGRect, to: NSView?) -> CGRect { r }
}
final class PreviewPanel {
    weak var parent: NSWindow?
    let frame = CGRect.zero, cardFrame = CGRect.zero
    var content: AnyView
    init(content: AnyView) { self.content = content }
    func replace(_ view: AnyView) { content = view }
    func place(cardTopLeft: NSPoint) {}
    func close(animated: Bool) {}
    func open() {}
}
struct AnyView { let value: Any; init(_ value: Any) { self.value = value } }
struct GmailPreviewView {
    let inbox: GmailPreview.Inbox
    let now: Date
    let open: (String) -> Void
    let compose: () -> Void
}
struct CalendarPreviewView {
    struct Actions {
        let open: (String) -> Void
        let join: (String) -> Void
        let newEvent: () -> Void
        let gear: (CGPoint) -> Void
        let signIn: () -> Void
    }
    let state: LiveCalendarClient.State
    let now: Date
    let service: String
    let actions: Actions
}
struct PullRequestPreviewView {
    let card: PullRequestPreview.Card
    let reservesChecksSlot: Bool
    let open: () -> Void
}
struct RecentPagesPreviewView {
    let site: RecentPagesPreview.Site
    let pages: [RecentPagesPreview.Page]
    let now: Date
    let favicon: (String) -> NSImage?
    let open: (String) -> Void
    let new: () -> Void
}
struct PreviewMessageCard { let text: String; var label = "Sign In"; let action: () -> Void }
enum LiveFolderManager { static let checksChanged = Notification.Name("pull") }
final class LiveCalendarClient {
    struct State {
        var events: [CalendarPreview.Event] = []
        var signedOut = true, failed = false
        var fetched = Date()
        var inbox: GmailPreview.Inbox?
    }
    static let changed = Notification.Name("events")
    static let shared = LiveCalendarClient()
    var calls: [(String,String?)] = []
    var cancellations: [(String,String?)] = []
    var failed = false
    func cancelPreview(favorite: String, profilePath: String?) { cancellations.append((favorite, profilePath)) }
    func refresh(favorite: String, profilePath: String?, ifOlderThan: Int = 0) { calls.append((favorite,profilePath)) }
    func state(for favorite: String, profilePath: String?) -> State? { State(signedOut: !failed, failed: failed) }
}
typealias OutlookClient = LiveCalendarClient
enum PiRestrictedFetch {
    static var canCheckRedirects = true
}
enum CraEngineRuntime {
    struct Request {
        let url: String
        let profile: String?
        let callback: (Int, String, String, String) -> Void
        func respond(_ status: Int, _ body: String = "", final: String? = nil) { callback(status, final ?? url, "", body) }
    }
    static var requests: [Request] = []
    static func fetchPluginURL(_ url: String, headers: [String:String]?, profilePath: String?,
                         callback: @escaping (Int, String, String, String) -> Void) {
        requests.append(Request(url: url, profile: profilePath, callback: callback))
    }
}

@main @MainActor enum ProfilePreviewTests {
    static var count = 0
    static func check(_ condition: Bool, _ why: String) {
        guard condition else { print("FAIL — " + why); exit(1) }
        count += 1
    }
    static func pause(_ ms: UInt64) async { try! await Task.sleep(nanoseconds: ms * 1_000_000) }
    static let mail = "https://mail.google.com/mail/u/2/"
    static let google = "https://calendar.google.com/calendar/u/0/"
    static let outlook = "https://outlook.live.com/mail/3/"
    static let outlookCal = "https://outlook.live.com/calendar/3/"
    static let notion = "https://calendar.notion.so/"
    static var opened: [String] = []
    static let card = FavoritePreviewCard.shared
    static var inbox: GmailPreviewView? { card.snapshot as? GmailPreviewView }
    static func target(_ url: String, _ profile: String) -> FavoritePreviewCard.Target {
        .init(favorite: url, profilePath: profile, open: { opened.append($0) }, openNewTab: { _ in fatalError() })
    }

    static func switches() throws {
        let switches: [WritableKeyPath<AppSettings, Bool>] = [
            \.folderPreviews, \.calendarHoverPreview, \.favoritePreviews, \.outlookCalendarPreviews,
            \.outlookMailPreviews, \.recentPagesPreviews, \.notionCalendarPreviews
        ]
        let urls: [(String,SidebarTabPreview,Int)] = [
            (google,.calendar,1), (mail,.gmail,2), (outlookCal,.outlookCalendar,3), (outlook,.outlookMail,4),
            ("https://linear.app/",.recentPages(.linear),5), ("https://figma.com/",.recentPages(.figma),5),
            ("https://notion.so/",.recentPages(.notion),5), ("https://test.atlassian.net/wiki/",.recentPages(.confluence),5),
            (notion,.notionCalendar,6)
        ]
        for enabled in -1..<switches.count {
            var settings = AppSettings()
            settings.liveCalendar = true
            for (i,key) in switches.enumerated() { settings[keyPath:key] = i == enabled }
            settings = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
            check(settings.folderPreviews == (enabled == 0), "folder independence")
            for (url, kind, expected) in urls {
                check(SidebarTabPreview.kind(for: url, settings: settings) == (expected == enabled ? kind : nil), "wrong provider for " + url)
                if enabled == expected {
                    var off = settings
                    kind.turnOff(&off)
                    check(SidebarTabPreview.kind(for: url, settings: off) == nil, "provider still enabled after turn-off")
                }
            }
        }
        check(FavoritePreviewMotion.showDelay == 0.25 && FavoritePreviewMotion.closeDelay == 0.15, "hover intervals")
    }

    static func main() async throws {
        try switches()
        let one = NSView(), two = NSView()
        let a = target(mail, "profile-A"), b = target(mail, "profile-B")
        let empty = "<feed><fullcount>0</fullcount></feed>"
        let fixture = "<feed><fullcount>5</fullcount><entry><title>Fixture A</title><link href=\"https://mail.google.com/mail/u/2/#inbox/sample\"/></entry></feed>"
        card.hover(one, target: a)
        card.leave(one)
        await pause(310)
        check(card.snapshot == nil && CraEngineRuntime.requests.isEmpty, "request before dwell")
        card.hover(one, target: a)
        check(card.snapshot == nil && CraEngineRuntime.requests.isEmpty, "no immediate card")
        await pause(310)
        let first = CraEngineRuntime.requests.last!
        check(first.url == "https://mail.google.com/mail/u/2/feed/atom" && first.profile == "profile-A", "wrong feed")
        first.respond(200, fixture)
        check(inbox?.inbox.unread == 5 && inbox?.inbox.mails.first?.subject == "Fixture A", "missing unread state")
        if let message = inbox?.inbox.mails.first?.link { inbox?.open(message) }
        check(opened == [mail + "#inbox/sample"] && card.snapshot == nil, "message did not open in favorite")
        card.hover(two, target: b)
        await pause(310)
        check(CraEngineRuntime.requests.last!.profile == "profile-B", "profile not forwarded")
        CraEngineRuntime.requests.last!.respond(401)
        await pause(310)
        check(inbox?.inbox.unread == 0 && inbox?.inbox.mails.isEmpty == true, "profile A leaked into signed-out B")
        card.leave(two)
        await pause(210)
        check(card.snapshot == nil, "pointer exit did not dismiss")
        card.hover(two, target: b)
        await pause(310)
        CraEngineRuntime.requests.last!.respond(200, empty)
        check(inbox?.inbox.unread == 0 && inbox?.inbox.mails == [], "empty account")
        inbox?.compose()
        check(opened.last == mail + "#inbox?compose=new" && card.snapshot == nil, "compose wrong account")
        for (i,url) in [google,notion,outlookCal,outlook].enumerated() {
            let profile = "account-\(i)"
            card.hover(one, target: target(url, profile))
            await pause(310)
            let call = LiveCalendarClient.shared.calls.last!
            check(call.1 == profile && call.0 == (url == notion ? NotionCalendarPreview.googleCalendar : url), "wrong calendar account")
            if url == outlook {
                let signin = card.snapshot as? PreviewMessageCard
                check(signin != nil, "signed-out mail missing")
                signin?.action()
            } else {
                let calendar = card.snapshot as? CalendarPreviewView
                check(calendar?.state.signedOut == true, "signed-out calendar missing")
                calendar?.actions.signIn()
            }
            check(opened.last == url && card.snapshot == nil, "sign-in lost the original favorite")
        }
        print("PASS B25/B32 — \(count) checks of persisted preview settings, profile routing, dwell, dismissal, unread state, open, compose and signed-out calendar and mail actions")
        // A request from a previous hover finishes after a newer authentication failure.
        card.hover(one, target: a)
        await pause(310)
        let pending = CraEngineRuntime.requests.last!
        card.cancel(one)
        card.hover(one, target: a)
        await pause(310)
        CraEngineRuntime.requests.last!.respond(401)
        check(inbox?.inbox.unread == 0 && inbox?.inbox.mails == [], "stale Gmail content after expiration")
        pending.respond(200, fixture)
        check(inbox?.inbox.unread == 0 && inbox?.inbox.mails == [], "late Gmail response reinstated expired content")
        print("PASS B25 — a 401 and an older out-of-order success cannot show stale mail")
        card.cancel(one)
        let work = UUID(), other = UUID()
        var local = try JSONDecoder().decode(WindowPrefs.self, from: Data("{}".utf8))
        check(!local.permits(.gmail, profile: nil) && !local.permits(.outlook, profile: work), "implicit upgrade consent")
        local.setAccess(true, to: .gmail, profile: work)
        local.setAccess(true, to: .outlook, profile: nil)
        local = try JSONDecoder().decode(WindowPrefs.self, from: JSONEncoder().encode(local))
        for id: UUID? in [nil, work, other] {
            for kind in [SidebarTabPreview.gmail, .outlookMail, .outlookCalendar] {
                for offRecord in [false,true] {
                    for container in [false,true] {
                        let expect = !offRecord && !container && (kind == .gmail ? id == work : id == nil)
                        check(kind.allowed(in: local, profile: id, isPrivate: offRecord, isContainer: container) == expect, "profile/service isolation")
                    }
                }
            }
        }
        let before = CraEngineRuntime.requests.count
        let liveCalls = LiveCalendarClient.shared.calls.count
        var denied = b
        denied.authorized = { SidebarTabPreview.gmail.allowed(in: local, profile: other, isPrivate: false, isContainer: false) }
        card.hover(two, target: denied)
        var outlookDenied = target(outlook, "profile-B")
        outlookDenied.authorized = { local.permits(.outlook, profile: work) }
        card.hover(two, target: outlookDenied)
        await pause(310)
        check(CraEngineRuntime.requests.count == before && LiveCalendarClient.shared.calls.count == liveCalls && card.snapshot == nil, "request without approval")
        var allowed = a
        allowed.authorized = { local.permits(.gmail, profile: work) }
        card.hover(one, target: allowed)
        await pause(310)
        check(CraEngineRuntime.requests.count == before + 1, "approved request missing")
        local.setAccess(false, to: .gmail, profile: work)
        CraEngineRuntime.requests.last!.respond(200, fixture)
        await pause(310)
        check(card.snapshot == nil, "late mail after revocation")
        card.hover(one, target: allowed)
        check(CraEngineRuntime.requests.count == before + 1 && local.permits(.outlook, profile: nil), "revoked access or grant leaked")
        print("PASS B25 — \(count) assertions including profile approval, persisted isolation, no private or container access and revocation during a request")

        let clients = LiveCalendarClient.shared
        for url in [google,notion,outlookCal,outlook] {
            var authorized = true
            var tile = target(url, "moving")
            tile.authorized = { authorized }
            let started = clients.calls.count, stopped = clients.cancellations.count
            card.hover(one, target: tile)
            authorized = false
            await pause(310)
            check(clients.calls.count == started && card.snapshot == nil, "approval lost before dwell")
            authorized = true
            card.hover(one, target: tile)
            await pause(310)
            check(clients.calls.count == started + 1 && card.snapshot != nil, "authorized card never started")
            authorized = false
            card.reconcileAuthorization()
            check(card.snapshot == nil && clients.cancellations.count == stopped + 1, "stale provider after profile change")
            check(clients.cancellations.last?.1 == "moving", "cancelled another profile")
        }
        clients.failed = true
        for (url, service) in [(google, "Google Calendar"), (notion, "Notion Calendar"), (outlookCal, "Outlook Calendar"),
                               (outlook, "Outlook Mail"), (mail, "Gmail")] {
            card.hover(one, target: target(url, "failure"))
            await pause(310)
            if url == mail { CraEngineRuntime.requests.last!.respond(503) }
            let message = card.snapshot as? PreviewMessageCard
            check(message?.text.contains(service) == true && message?.label == "Open Tab", "missing failure for " + service)
            message?.action()
            check(opened.last == url && card.snapshot == nil, "unavailable action opened the wrong tab")
        }
        card.hover(one, target: a)
        await pause(310)
        CraEngineRuntime.requests.last!.respond(200, fixture, final: "https://example.invalid/elsewhere")
        check(inbox == nil && card.snapshot is PreviewMessageCard, "unexpected final URL provided an inbox")
        card.leave(one)
        await pause(210)
        PiRestrictedFetch.canCheckRedirects = false
        let prior = CraEngineRuntime.requests.count
        card.hover(two, target: b)
        await pause(310)
        check(CraEngineRuntime.requests.count == prior && inbox == nil, "incompatible bridge received a Gmail request")
        let unavailable = card.snapshot as? PreviewMessageCard
        check(unavailable?.label == "Open Tab", "missing fallback for incompatible bridge")
        unavailable?.action()
        check(opened.last == mail && card.snapshot == nil, "fallback did not open the favorite")
        print("PASS B32 — \(count) assertions including dwell approval, profile cancellation and provider-specific unavailable cards")
    }
}
