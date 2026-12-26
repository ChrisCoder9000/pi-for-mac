import Foundation

// The timer methods and retry policy are compiled from the actual manager.
// Only the app lifecycle, data store and outgoing requests are substituted.
@MainActor final class LiveFolderPluginStore {
    static let shared = LiveFolderPluginStore()
    struct Entry { var presentation: LiveFolderPluginPresentation }
    var entries: [String:Entry] = [:]
    var loaded = false
    func cancelInvalidSessions() {}
}
@MainActor final class FixtureFolders {
    struct Folder { let id: UUID; var liveFolder: LiveFolderData? }
    var liveFolders: [Folder] = []
    let clock = ManualScheduler(now: Date(timeIntervalSince1970: 1_000))
    var firstGoneLiveItem: Date?
    func expireLiveItems(olderThan retention: TimeInterval) {
        if let gone = firstGoneLiveItem, clock.now.timeIntervalSince(gone) >= retention { firstGoneLiveItem = nil }
    }
}
@MainActor final class RefreshProbe {
    var signInChecks: [UUID: DispatchWorkItem] = [:]
    var pendingRefresh: Set<UUID> = []
    var inFlightRefreshes: [UUID: Task<Void, Never>] = [:]
    var checksCaches: [String: Int] = [:]
    var observers: [NSObjectProtocol] = []
    var timer: ScheduledWork?
    var expiry: (at: Date, work: ScheduledWork)?
    var consecutiveRetries: [UUID:Int] = [:]
    var store: FixtureFolders?
    var active = true
    var requests: [UUID] = []
    func isAppActive() -> Bool { active }
    func refresh(_ id: UUID) { requests.append(id) }
}

@main @MainActor enum PiLiveRefreshTests {
    static func main() {
        let folders = FixtureFolders(), probe = RefreshProbe(), clock = folders.clock
        let id = UUID()
        probe.store = folders
        probe.updateTimer()
        precondition(clock.pendingCount == 0)
        var source = LiveFolderData()
        source.refreshInterval = 600
        source.lastError = .rateLimited
        source.lastFetch = clock.now
        precondition(source.alert == .failed(.rateLimited))
        folders.liveFolders = [.init(id: id, liveFolder: source)]
        probe.updateTimer()
        probe.updateTimer()
        precondition(clock.pendingCount == 1)
        clock.advance(by: 30)
        precondition(probe.requests.isEmpty, "provider not loaded")
        LiveFolderPluginStore.shared.loaded = true
        probe.consecutiveRetries[id] = 2
        clock.advance(by: 89)
        precondition(probe.requests.isEmpty, "retry delay must double twice")
        clock.advance(by: 1)
        precondition(probe.requests == [id])
        source.lastError = .notSignedIn
        source.lastFetch = clock.now
        precondition(source.waitsForSignIn && source.alert == .failed(.notSignedIn))
        folders.liveFolders[0].liveFolder = source
        probe.active = false
        clock.advance(by: 400)
        probe.refreshStale()
        precondition(probe.requests == [id], "an inactive timer and manual stale scan must make no requests")
        folders.firstGoneLiveItem = clock.now
        probe.updateTimer()
        probe.updateTimer()
        precondition(clock.pendingCount == 1)
        clock.advance(by: 119)
        precondition(folders.firstGoneLiveItem != nil)
        clock.advance(by: 1)
        precondition(folders.firstGoneLiveItem == nil && clock.pendingCount == 0 && probe.requests == [id])
        probe.active = true
        probe.updateTimer()
        clock.advance(by: 15)
        precondition(probe.requests == [id,id])
        folders.liveFolders.removeAll()
        clock.advance(by: 90)
        probe.updateTimer()
        precondition(clock.pendingCount == 0 && probe.requests == [id,id], "removed folder still refreshed")
        folders.liveFolders = [.init(id: id, liveFolder: source)]
        probe.updateTimer()
        probe.stop()
        clock.advance(by: 600)
        precondition(clock.pendingCount == 0 && probe.requests == [id,id], "refresh after stop")
        print("PASS B27 — single timer, provider readiness, rate-limit backoff, sign-out, inactive refresh suppression, 120s local expiry, removal and shutdown")
    }
}
