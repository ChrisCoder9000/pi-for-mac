import Foundation
import CraCore

// Production must return before accessing statistics, enrolling an observer,
// persisting identifiers or looking up enabled extensions.
@MainActor final class SidebarStore {
    var settings = AppSettings()
    var spaces: [UUID] { fatalError("counted Spaces") }
    var profiles: [UUID] { fatalError("counted profiles") }
    func allTabs() -> [UUID] { fatalError("counted tabs") }
}

enum ExtensionStore {
    static let shared = Stub()
    struct Stub {
        var entries: [UUID] { fatalError("counted extensions") }
    }
}

final class JSONStore<T> {
    init(_ name: String) { precondition(name == "sharing.json") }
    func load(_ fallback: () -> T) -> T { fatalError("read dormant reporting state") }
    func save(_ value: T) { fatalError("stored reporting state") }
}

enum CraLog {
    static func note(_ text: String) { fatalError("reporting logger used") }
}

@MainActor func observeChanges<Value>(of read: @escaping () -> Value, _ onChange: @escaping (Value) -> Void) {
    fatalError("reporting observer registered")
}

@main @MainActor
struct Checks {
    static func main() throws {
        for send in [false, true] {
            for usage in [false, true] {
                for crash in CrashReportChoice.allCases {
                    // Simulate legacy settings restored from an earlier build.
                    let bytes = try JSONSerialization.data(withJSONObject: [
                        "sendAnonymousData": send, "shareUsageStats": usage, "crashReports": crash.rawValue
                    ])
                    let store = SidebarStore()
                    store.settings = try JSONDecoder().decode(AppSettings.self, from: bytes)
                    precondition(store.settings.sendAnonymousData == send)
                    precondition(store.settings.shareUsageStats == usage)
                    precondition(store.settings.crashReports == crash)
                    let clock = ManualScheduler()
                    let service = SharingService()
                    service.start(store: store, clock: clock)
                    precondition(!service.mayReport && clock.pendingCount == 0)
                    for seconds in [0, 30, 21600, 86400, 604800] {
                        clock.advance(by: TimeInterval(seconds))
                        service.sendStatsIfDue()
                        service.sendStatsIfDue(force: true)
                        service.sendCheckInIfDue()
                        service.sendCheckInIfDue(force: true)
                        service.checkCrashReports()
                        precondition(service.attempts == 0 && service.currentStats() == nil && clock.pendingCount == 0)
                        store.settings.sendAnonymousData.toggle()
                        store.settings.shareUsageStats.toggle()
                    }
                    var result: Bool?
                    service.testPost { result = $0 }
                    precondition(result == false && service.attempts == 1)
                }
            }
        }
        let cases = CrashReportChoice.allCases.count * 4
        print("PASS R06 \(cases) legacy settings combinations across \(cases * 5) simulated intervals")
        print("PASS R06 no reporting timers, observers, state reads or writes, statistics, crash prompts or automatic posts")
        print("PASS R06 \(cases) direct transport controls reached the disabled stub and all declined delivery")
    }
}
