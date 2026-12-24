import AppKit

// Two synthetic profiles. The launcher compiles the browser adapter from Tests,
// and no URL is opened. Event dates are independent of the current time.
@main @MainActor enum PiMeetingReview {
    static var passed = 0
    static func check(_ condition: Bool, _ why: String) {
        precondition(condition, why)
        passed += 1
        print("PASS " + why)
    }
    static func main() {
        let now = ISO8601DateFormatter().date(from: "2026-03-19T12:00:00Z")!
        let a = "https://calendar.google.com/calendar/u/0/r"
        let b = "https://calendar.google.com/calendar/u/1/r"
        let client = LiveCalendarClient.shared
        var live = Set([LiveCalendarClient.key(CalendarPreview.embedURL(for: a)!, "MockA"),
                        LiveCalendarClient.key(CalendarPreview.embedURL(for: b)!, "MockB")])
        client.favoriteKeys = { live }
        client.windowSeen = { false }
        let first = """
        {"items":[
        {"summary":"Canceled","status":"cancelled","start":{"dateTime":"2026-03-19T12:00:00Z"},"end":{"dateTime":"2026-03-19T12:10:00Z"},"hangoutLink":"https://meet.google.com/dummy-canceled"},
        {"summary":"No link","start":{"dateTime":"2026-03-19T11:58:00Z"},"end":{"dateTime":"2026-03-19T12:15:00Z"}},
        {"summary":"Early","start":{"dateTime":"2026-03-19T14:05:00+02:00"},"end":{"dateTime":"2026-03-19T14:20:00+02:00"},"hangoutLink":"https://meet.google.com/dummy-early"}
        ]}
        """
        guard case .events(let events) = CalendarPreview.parse(first), let early = events.last else {
            fatalError("Missing parsed event")
        }
        check(events.map(\.title) == ["No link", "Early"], "canceled event excluded")
        check(early.start == now.addingTimeInterval(300), "event offset converted to absolute time")
        check(CalendarPreview.timeToNext(in: events, now: now) == "5m", "five-minute countdown")
        client.setDemo(events, favorite: a, profilePath: "MockA")
        let later = CalendarPreview.Event(title: "Overlap", start: now.addingTimeInterval(480),
                                         end: now.addingTimeInterval(1800), meetingURL: "https://meet.google.com/dummy-later")
        client.setDemo([later], favorite: b, profilePath: "MockB")
        client.watch(favorite: a, profilePath: "MockA")
        client.watch(favorite: b, profilePath: "MockB")
        check(client.nextCall(now: now) == early, "two calendars skip the missing link")
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .command], timestamp: 0,
                                  windowNumber: 0, context: nil, characters: "j", charactersIgnoringModifiers: "j",
                                  isARepeat: false, keyCode: 38)!
        let registry = KeyBindingRegistry()
        check(registry.action(for: key)?.id == "joinNextMeeting", "Control-Command-J selects Join Meeting")
        let during = now.addingTimeInterval(600)
        check(client.nextCall(now: during) == early, "overlap chooses the earlier current call")
        check(CalendarPreview.timeToNext(in: [early], now: during) == L10n.tr("Now"), "now indicator for the active meeting")
        let moved = CalendarPreview.Event(title: early.title, start: now.addingTimeInterval(900),
                                         end: now.addingTimeInterval(2100), meetingURL: early.meetingURL)
        client.setDemo([moved], favorite: a, profilePath: "MockA")
        check(client.nextCall(now: now) == later, "rescheduling changes the target immediately")
        check(client.nextCall(now: during) == later, "rescheduling removes the previous occurrence")
        live.removeAll()
        check(client.nextCall(now: now) == nil, "disabled integration has no available Join destination")
        check(client.runningCount == 0, "no hidden network page used")
        print("Pi meeting review · \(passed) checks passed")
    }
}
