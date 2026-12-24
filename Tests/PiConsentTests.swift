import Foundation
import CraCore

@main
struct PiConsentTests {
    static func main() throws {
        let localOnly: [WritableKeyPath<AppSettings, Bool>] = [
            \.sendAnonymousData, \.shareUsageStats, \.fiveSecondPreviews, \.instantLinks,
            \.chatGPTInCommandBar, \.notifyMe, \.searchSuggestions, \.allowAppleEventsJavaScript,
            \.loadPinnedTabsOnLaunch, \.shareThemeWithWebsites, \.liveCalendar, \.favoritePreviews,
            \.recentPagesPreviews, \.outlookMailPreviews, \.outlookCalendarPreviews, \.notionCalendarPreviews,
            \.pullRequestPreviews, \.boostsEnabled, \.siteSearchHistory
        ]
        for value in [true, false] {
            var local = AppSettings()
            var remote = AppSettings()
            for field in localOnly {
                local[keyPath: field] = value
                remote[keyPath: field] = !value
            }
            remote.tidyTabs = !local.tidyTabs
            let redacted = local.forSync()
            let applied = local.applyingSynced(remote)
            for field in localOnly {
                precondition(!redacted[keyPath: field])
                precondition(applied[keyPath: field] == value)
            }
            precondition(applied.tidyTabs == remote.tidyTabs)
            ArcHabitsImport.applyLocal([
                .init(name: "instantLinks", isOn: !value), .init(name: "fiveSecondPreviews", isOn: !value),
                .init(name: "tidyTabs", isOn: !local.tidyTabs)
            ], to: &local)
            precondition(local.instantLinks == value && local.fiveSecondPreviews == value)
            precondition(local.tidyTabs == remote.tidyTabs)
        }
        let old = SyncState(location: .folder("/fixture"), cloudKit: true)
        let decoded = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(old))
        precondition(decoded.authorized(on: "Mac-A") == SyncState())
        var approved = old
        approved.approvedDeviceID = "Mac-A"
        let saved = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(approved))
        precondition(saved.authorized(on: "Mac-A") == approved)
        precondition(saved.authorized(on: "Mac-B") == SyncState())
        precondition(saved.authorized(on: "") == SyncState())
        precondition(SettingsSync.folderName == "Pi")
        print("PASS — \(localOnly.count) local settings, both directions, Arc import and per-Mac sync approval")
    }
}
