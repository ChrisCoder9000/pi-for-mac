import Foundation

// Local stand-ins shadow AppKit only in this test executable. No application
// instance, Handoff activity, open request or registered handler escapes it.
final class NSApplication {}

final class NSUserActivity {
    static var offered: [URL] = []
    static var withdrawn = 0
    var webpageURL: URL?
    let activityType: String
    init(activityType: String) { self.activityType = activityType }
    func becomeCurrent() {
        precondition(activityType == NSUserActivityTypeBrowsingWeb)
        Self.offered.append(webpageURL!)
    }
    func invalidate() { Self.withdrawn += 1 }
}

@MainActor final class AppDelegate {
    var received: [URL] = []
    func application(_ application: NSApplication, open urls: [URL]) { received.append(contentsOf: urls) }
}

// Publication is driven through refresh() so the test never registers observers.
@MainActor func observeChanges<T>(of read: () -> T, _ changed: (T) -> Void) { changed(read()) }

@main @MainActor enum PiHandoffTests {
    static var count = 0
    static func check(_ condition: Bool, _ why: String) {
        precondition(condition, why)
        count += 1
    }

    static func main() {
        let delegate = AppDelegate()
        let application = NSApplication()
        let browsing = NSUserActivityTypeBrowsingWeb
        let inbound = NSUserActivity(activityType: browsing)
        let other = NSUserActivity(activityType: "local.pi.test.unsupported")
        func receive(_ activity: NSUserActivity) -> Bool {
            delegate.application(application, continue: activity) { _ in
                preconditionFailure("A web Handoff must only enqueue the web link")
            }
        }
        let first = URL(string: "http://127.0.0.1:8123/page.html?n=pi-one")!
        let second = URL(string: "https://localhost:8124/page.html?q=a%20b#fixture")!
        let fixture = URL(fileURLWithPath: CommandLine.arguments[1])
        let unavailable = [fixture, URL(string: "about:blank")!, URL(string: "arc://settings")!,
                           URL(string: "cra://settings")!, URL(string: "https:///missing-host")!]
        check(delegate.application(application, willContinueUserActivityWithType: browsing), "Web Handoff accepted")
        check(!delegate.application(application, willContinueUserActivityWithType: other.activityType), "Unrelated Handoff ignored")
        check(!receive(inbound), "No page to open")
        other.webpageURL = first
        check(!receive(other), "A web link cannot change an unsupported activity type")
        for url in unavailable {
            inbound.webpageURL = url
            check(!receive(inbound), "Rejected local or unsupported Handoff")
        }
        check(delegate.received.isEmpty, "Rejected inputs never reach browser routing")
        for url in [first, second] {
            inbound.webpageURL = url
            check(receive(inbound), "Accepted valid web activity")
        }
        check(delegate.received == [first, second], "A valid activity preserves query, fragment and order")

        var page: HandoffPublisher.Page?
        let publisher = HandoffPublisher { page }
        publisher.refresh()
        check(NSUserActivity.offered.isEmpty, "No selected page")
        for url in [first, second] {
            page = .init(address: url.absoluteString, offTheRecord: false)
            publisher.refresh()
            publisher.refresh()
            check(publisher.offered == url, "Publisher follows ordinary navigation")
        }
        check(NSUserActivity.offered == [first, second], "No duplicate offers on repeated refreshes")
        page = .init(address: second.absoluteString, offTheRecord: true)
        publisher.refresh()
        check(publisher.offered == nil && NSUserActivity.withdrawn == 1, "Private windows suppress publication")
        for url in unavailable {
            page = .init(address: url.absoluteString, offTheRecord: false)
            publisher.refresh()
            check(publisher.offered == nil, "No activity for pages outside http and https")
        }
        page = .init(address: first.absoluteString, offTheRecord: false)
        publisher.refresh()
        page = nil
        publisher.refresh()
        check(NSUserActivity.offered.count == 3 && NSUserActivity.withdrawn == 2, "Offers resume and withdraw")

        for enabled in [false, true] {
            var choice = LoginItemChoice()
            check(choice.change(current: enabled) == nil, "Untouched login setting")
            choice.toggle(current: enabled)
            check(choice.change(current: enabled) == !enabled, "Explicit login item choice")
            check(choice.change(current: !enabled) == nil, "No redundant change")
            choice.toggle(current: enabled)
            check(choice.change(current: enabled) == nil, "Reverted choice")
        }
        print("Pi Handoff · \(count) isolated checks passed")
    }
}
