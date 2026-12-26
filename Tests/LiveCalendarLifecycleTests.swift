import AppKit
import CraEngine
import Foundation

/// Compiles production LiveCalendarClient.swift and HiddenPage against the deterministic CraEngine
/// test double: verifies that closing a hidden page triggers the memory-reclaim hook once, and
/// that background polling and Join follow the current favorites and respect idle time.
@MainActor
@main
struct LiveCalendarLifecycleTests {
    static func main() {
        var failed = 0
        func check(_ ok: Bool, _ label: String) {
            if ok {
                print("ok - \(label)")
            } else {
                fputs("FAIL - \(label)\n", stderr)
                failed += 1
            }
        }

        // 1. HiddenPage.close() fires onClose once (and stays quiet on a second close).
        var reclaims = 0
        HiddenPage.onClose = { reclaims += 1 }
        let page = HiddenPage(url: "https://calendar.google.com/calendar/u/0/embed", profilePath: nil, script: "Promise.resolve('{}')") { _ in }
        check(reclaims == 0, "hidden page does not trigger reclaim before closing")
        page.close()
        check(reclaims == 1, "closing a hidden page triggers the memory-reclaim hook")
        page.close()
        check(reclaims == 1, "closing an already-closed hidden page does not trigger reclaim twice")

        // 2. LiveCalendarClient skips background polling while idle and catches up on return.
        let client = LiveCalendarClient.shared
        let favorite = "https://calendar.google.com/calendar/u/0/r"
        let sameAccount = "https://calendar.google.com/calendar/u/0/r/week"
        let other = "https://calendar.google.com/calendar/u/1/r"
        let now = Date()
        let meeting = CalendarPreview.Event(title: "Home", start: now, end: now.addingTimeInterval(600), meetingURL: "https://meet.google.com/home")
        let earlier = CalendarPreview.Event(title: "Work", start: now.addingTimeInterval(-60), end: now.addingTimeInterval(600),
                                            meetingURL: "https://meet.google.com/work")
        var favorites: [(String, String?)] = [(favorite, nil), (sameAccount, nil), (other, nil)]
        var enabled = true
        client.favoriteKeys = {
            guard enabled else { return [] }
            return Set(favorites.map { LiveCalendarClient.key(CalendarPreview.embedURL(for: $0.0)!, $0.1) })
        }
        // Seed fresh states so watch() registers the favorites without starting an immediate fetch.
        client.setDemo([meeting], favorite: favorite, profilePath: nil)
        client.setDemo([earlier], favorite: other, profilePath: nil)
        for (url, profile) in favorites { client.watch(favorite: url, profilePath: profile) }
        client.watch(favorite: favorite, profilePath: nil)  // a second window
        check(client.runningCount == 0, "watched calendar starts with no in-flight hidden page")

        let later = Date().addingTimeInterval(CalendarPreview.pollInterval + 60)
        client.pollWatchedIfDue(now: later, secondsSinceInput: CalendarPreview.idleThreshold)
        check(client.runningCount == 0, "background poll skips spawning a hidden page while idle")

        client.windowSeen = { false }
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        client.pollWatchedIfDue(now: later, secondsSinceInput: 1)
        check(client.runningCount == 0, "covered windows skip even an overdue poll")
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        check(client.runningCount == 0, "activation does not re-read fresh calendars")
        client.windowSeen = { true }
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: nil)

        // A favorite on the same account in another space keeps its watch, not the removed account's.
        favorites = [(sameAccount, nil)]
        client.pollWatchedIfDue(now: later, secondsSinceInput: 1)
        check(client.runningCount == 1, "on return only the remaining account starts a hidden page")
        check(client.nextCall(now: now) == meeting, "Join skips the removed account's earlier call")

        // 3. Join must notice a change even before another poll.
        favorites.append((other, nil))
        client.watch(favorite: other, profilePath: nil)
        check(client.nextCall(now: now) == meeting, "adding a favorite back cannot restore stale meeting details")
        client.setDemo([earlier], favorite: other, profilePath: nil)
        check(client.nextCall(now: now) == earlier, "new data for the restored favorite is eligible")
        favorites = [(sameAccount, nil), (other, "Work")]
        check(client.nextCall(now: now) == meeting, "moving profiles drops the old profile's call immediately")
        client.setDemo([earlier], favorite: other, profilePath: "Work")
        client.watch(favorite: other, profilePath: "Work")
        favorites = [(sameAccount, nil), (favorite, "Work")]
        check(client.nextCall(now: now) == meeting, "changing Google accounts drops the old account's call immediately")

        client.setDemo([earlier], favorite: favorite, profilePath: "Work")
        client.watch(favorite: favorite, profilePath: "Work")
        enabled = false
        client.pollWatchedIfDue(now: later, secondsSinceInput: 1)
        check(client.runningCount == 0 && client.nextCall(now: now) == nil, "disabled calendars close pages and do not offer Join")
        check(client.state(for: favorite, profilePath: "Work") == nil, "disabling clears previously watched data")
        enabled = true
        for (url, profile) in favorites { client.watch(favorite: url, profilePath: profile) }
        client.setDemo([earlier], favorite: favorite, profilePath: "Work")
        client.pollWatchedIfDue(now: later, secondsSinceInput: 1)
        check(client.runningCount == 2 && client.nextCall(now: now) == earlier, "re-enabling resumes both profiles without stale watches")

        client.windowSeen = { false }
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        favorites.append((other, "New"))
        client.watch(favorite: other, profilePath: "New")
        check(client.runningCount == 2, "registering a favorite off screen does not load a hidden page")
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        check(client.runningCount == 3, "activation catches up before window visibility changes")

        // Added before its window is on screen and with nobody at the Mac: its first read waits for the window only.
        favorites.append((favorite, "New"))
        client.watch(favorite: favorite, profilePath: "New")
        client.windowSeen = { true }
        client.pollWatchedIfDue(now: now, secondsSinceInput: CalendarPreview.idleThreshold)
        check(client.runningCount == 4, "a calendar never read is read once a window shows, even while idle")

        let before = reclaims
        client.cancelPreview(favorite: favorite, profilePath: "New")
        check(client.runningCount == 4 && reclaims == before, "hover dismissal preserves the independently watched calendar")
        favorites.removeAll { $0.1 == "New" }
        client.reconcileWatches(enabled: true)
        check(client.runningCount == 2 && reclaims == before + 2, "changing profiles closes only the old profile's pages")
        enabled = false
        client.reconcileWatches(enabled: false)
        check(client.runningCount == 0 && reclaims == before + 4, "disabling immediately closes all remaining watches")
        client.refresh(favorite: favorite, profilePath: "Hover")
        client.cancelPreview(favorite: favorite, profilePath: "Hover")
        check(client.runningCount == 0 && reclaims == before + 5, "a hover-only calendar closes on dismissal")

        let mail = "https://outlook.live.com/mail/1/"
        let calendar = "https://outlook.live.com/calendar/1/"
        let outlook = OutlookClient.shared
        outlook.refresh(favorite: mail, profilePath: "Work")
        outlook.refresh(favorite: calendar, profilePath: "Work")
        outlook.refresh(favorite: mail, profilePath: "Home")
        outlook.cancelPreview(favorite: calendar, profilePath: "Work")
        check(reclaims == before + 6, "Outlook mail and calendar share one page per account")
        outlook.forget(profilePath: "Work")
        check(reclaims == before + 6, "revocation in Work leaves Home open")
        outlook.forget(profilePath: "Home")
        check(reclaims == before + 7, "revocation closes Home independently")
        HiddenPage.onClose = nil
        if failed > 0 { exit(1) }
        print("LiveCalendarLifecycleTests: all passed")
    }
}
