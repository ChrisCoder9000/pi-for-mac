import AppKit
import Foundation
import CraCore

@main @MainActor private enum PiImportReviewTests {
    static var count = 0
    static func check(_ ok: Bool, _ why: String) {
        precondition(ok, why)
        count += 1
    }
    static func main() throws {
        let clock = ManualScheduler()
        let store = AppComposition(clock: clock).store
        let first = store.createProfile(name: "Work")
        let second = store.createProfile(name: "Work")
        var plan = ImportPlan(source: "Mock")
        for (index, label) in ["Design", "Engineering", "Skip"].enumerated() {
            let item = ImportedItem(pageTitle: "Page", url: "https://example.test/\(index)")
            let profile = ImportedProfile(folder: "Profile \(index)", name: "Work")
            plan.spaces.append(ImportedSpace(title: label, emoji: "", theme: nil, today: [item], profile: profile))
        }
        let targets: [String: PiImportTarget] = [
            "Profile 0": .existing(first.directoryName), "Profile 1": .existing(second.directoryName),
            "Profile 2": .skip, "Unused": .create
        ]
        var review = PiImportReview(targets: targets)
        plan.settings.showToolbar = false
        plan.settings.toolbarShowsFullURL = false
        plan.settings.sidebarWidth = 339
        plan.settings.autoArchive = .sevenDays
        plan.settings.habits = [.init(name: "tidyTabs", isOn: false), .init(name: "instantLinks", isOn: true)]
        plan.settings.linkRoutes = [
            .init(match: .host, text: "example.test", destination: .space(title: "Design")),
            .init(match: .contains, text: "work", destination: .space(title: "Skip")),
            .init(match: .contains, text: "recent", destination: .mostRecentSpace),
            .init(match: .equals, text: "missing", destination: .unresolved),
            .init(match: .contains, text: "taken", destination: .space(title: "Engineering"))
        ]
        plan.settings.siteProfiles = [.init(site: "example.test", folder: "Profile 1"), .init(site: "skip.test", folder: "Profile 2")]
        plan.settings.defaultLinkDestination = .space(title: "Missing")
        review.excluded = ["toolbarShowsFullURL"]
        let original = [LinkRoute(match: .contains, text: "taken")]
        var approved = review.filtered(plan, choices: PiImportChoices(), spaces: [0,1,2], existing: original)
        check(approved.spaces.map(\.title) == ["Design","Engineering"], "skip removes only mapped Space")
        check(approved.settings.showToolbar == false && approved.settings.toolbarShowsFullURL == nil, "explicit false survives, omitted override absent")
        check(approved.settings.habits.count == 1 && approved.settings.habits[0].name == "tidyTabs", "network consent excluded")
        check(approved.settings.linkRoutes.map(\.text) == ["example.test", "recent"], "omitted, missing and conflicting routes stay pending")
        check(approved.settings.defaultLinkDestination == nil && approved.settings.siteProfiles.map(\.site) == ["example.test"], "unresolved default never becomes recent")
        var excluded = review
        excluded.excluded.insert("route0")
        var duplicateRule = plan
        duplicateRule.settings.linkRoutes.append(.init(match: .host, text: "EXAMPLE.TEST", destination: .mostRecentSpace))
        let excludedRules = excluded.filtered(duplicateRule, choices: PiImportChoices(), spaces: [0,1,2], existing: original)
        check(excludedRules.settings.linkRoutes.map(\.text) == ["recent"], "excluding the first route cannot activate a duplicate")
        let duplicate = [plan.spaces[0], plan.spaces[0]]
        check(review.route("r", .space(title: "Design"), originalSpaces: duplicate, chosen: duplicate) == nil, "ambiguous destination not guessed")
        review.resolved["r"] = .mostRecentSpace
        check(review.route("r", .unresolved, originalSpaces: duplicate, chosen: duplicate) == .mostRecentSpace, "explicit recent works")
        let enabled = ["Profile 0": true, "Profile 1": false, "Profile 2": true, "Missing": true]
        check(review.extensionSources("mock", enabled) == ["Profile 0"], "disabled, skipped and unmapped sources never leak into scope")
        review.disabledExtensions["mock"] = ["Profile 0"]
        check(review.extensionSources("mock", enabled).isEmpty, "empty selection stays empty")
        approved.piDestinations = targets
        approved.piNames = ["Unused": "New"]
        store.settings.showToolbar = true
        store.settings.toolbarShowsFullURL = true
        store.settings.instantLinks = false
        store.settings.linkRoutes = original
        let result = store.apply(approved, includeArchive: false, includeSettings: true)
        check(result.spaceIDs.count == 2, "two Spaces applied")
        check(result.spaceIDs.compactMap { store.space($0)?.profileID } == [first.id, second.id], "same names do not merge identities")
        check(result.profiles.folders["Unused"] != nil && result.profiles.folders["Profile 2"] == nil, "standalone profile created and omitted one excluded")
        check(!store.settings.showToolbar && store.settings.toolbarShowsFullURL && store.prefs.sidebarWidth == 339, "field-level overrides")
        check(!store.settings.instantLinks && !store.settings.tidyTabs && store.settings.autoArchive == .sevenDays, "local behavior changes only")
        check(store.settings.linkRoutes.map(\.text) == ["taken", "example.test", "recent"], "existing routing order preserved")
        check(store.settings.linkRoutes[1].destination == .space(result.spaceIDs[0]), "route points to new Space identity")
        check(store.settings.linkRoutes[2].destination == .mostRecentSpace, "explicit recent survives apply")
        check(store.integrityProblems().isEmpty, "valid sidebar")
        let url = "https://example.test/repeat"
        let date = Date(timeIntervalSince1970: 100)
        let old = ArchivedItem(archivedAt: date, reason: .manual, sourceSpaceID: nil, wasPinned: false, item: .tab(url, title: "Kept", parent: nil))
        let rows = (0...10000).map { offset in
            ImportedArchiveEntry(pageTitle: "A", url: url, archivedAt: date.addingTimeInterval(Double(offset)), reason: .auto, spaceTitle: "Design")
        }
        let archive = PiArchiveReview(rows, previous: [old])
        let repeated = PiArchiveReview([rows[1], rows[1], rows[2]], previous: [])
        check(repeated.kept.count == 2 && repeated.existing == 1, "same address and timestamp in one source count once")
        check(archive.kept.count == 9999 && archive.existing == 1 && archive.overflow.count == 1, "10,001 entries classified without displacing Pi history")
        check(archive.kept.first?.archivedAt == date.addingTimeInterval(10000), "newest incoming record first")
        let exported = try JSONSerialization.jsonObject(with: archive.exported()) as? [[String:String]]
        check(exported?.count == 1 && exported?.first?["space"] == "Design" && exported?.first?["reason"] == "auto", "local overflow export contains the expected record")
        print("PASS — \(count) profile, settings, routing, extension scope and archive checks")
    }
}
