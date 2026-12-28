import AppKit
import CraCore

enum PiPreviewTrace {
    static var files: Set<String> = []
    static var profileReads: Set<String> = []

    static func record(_ url: URL) {
        let root = ArcImporter.supportDir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        precondition(url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root))
        let relative = url.resolvingSymlinksInPath().standardizedFileURL.path.dropFirst(root.count).split(separator: "/")
        if relative.count > 2 && relative[0] == "User Data" {
            profileReads.insert("\(relative[1])/\(url.lastPathComponent)")
        }
        files.insert(url.lastPathComponent)
    }

    static func read(contentsOf url: URL, options: Data.ReadingOptions = []) throws -> Data {
        record(url)
        return try Data(contentsOf: url, options: options)
    }

    static func snapshot(copying url: URL) -> SQLiteSnapshot? {
        record(url)
        return SQLiteSnapshot(copying: url)
    }
}

@main @MainActor private enum Check {
    static func discover(_ scope: PiArcPreview) throws -> ImportPlan {
        PiPreviewTrace.files = []
        let source = PiSourcePreview(source: .arc, arc: scope)
        precondition(!source.needsFullDiskAccess)
        precondition(source.credentialProfiles.count == (scope.signIns ? 2 : 0))
        precondition(source.extensions.count == (scope.extensions ? 3 : 0))
        let plan = try source.plan()
        var expected: Set<String> = ["StorableSidebar.json"]
        if scope.archive { expected.insert("StorableArchiveItems.json") }
        if scope.ranking { expected.insert("StorableCommandBarAdditionalRanking.json") }
        if scope.preferences { expected.insert("StorableWindows.json") }
        if scope.routing { expected.insert("StorableLinkRouting.json") }
        if scope.preferences || scope.routing { expected.insert("company.thebrowser.Browser.plist") }
        if scope.icons || scope.extensions || scope.signIns { expected.insert("Local State") }
        if scope.extensions { expected.formUnion(["Preferences", "Secure Preferences", "manifest.json"]) }
        if scope.icons {
            expected.formUnion(["SidebarItemsFaviconCache", "Favicons"])
            if scope.archive { expected.insert("ArchiveItemsFaviconCache") }
        }
        precondition(PiPreviewTrace.files == expected, "Unexpected file access \(PiPreviewTrace.files.symmetricDifference(expected))")
        precondition(plan.spaces.count == 2 && plan.piSourceFile != nil && plan.piSourceHash != nil)
        precondition(plan.archive.count == (scope.archive ? 2 : 0))
        precondition(plan.commandBarPicks.isEmpty != scope.ranking)
        precondition(plan.hasPreferences == scope.preferences && plan.hasRouting == scope.routing)
        precondition(plan.settings.siteProfiles.isEmpty != scope.routing)
        return plan
    }

    static func checkProfiles() throws {
        for folder in ["Default", "Profile 2"] {
            for mask in 0..<8 {
                let scope = PiArcPreview(icons: mask & 1 != 0, extensions: mask & 2 != 0,
                                         signIns: mask & 4 != 0, profileFolders: [folder])
                let source = PiSourcePreview(source: .arc, arc: scope)
                PiPreviewTrace.files = []
                PiPreviewTrace.profileReads = []
                precondition(source.credentialProfiles.map(\.id) == (scope.signIns ? [folder] : []))
                let packages = source.extensions
                precondition(packages.isEmpty != scope.extensions)
                precondition(packages.allSatisfy { Set($0.profiles.keys) == [folder] && Set($0.profileFolders.keys) == [folder] })
                let plan = try source.plan()
                precondition(plan.spaces.count == 2, "Profile options must not hide the shared sidebar")
                var expected = Set<String>()
                if scope.icons { expected.insert(folder + "/Favicons") }
                if scope.extensions {
                    expected.formUnion(["Preferences", "Secure Preferences", "manifest.json"].map { folder + "/" + $0 })
                }
                precondition(PiPreviewTrace.profileReads == expected, "Unexpected profile reads for \(folder), mask \(mask): \(PiPreviewTrace.profileReads.symmetricDifference(expected))")
                precondition(PiPreviewTrace.files.isDisjoint(with: ["Login Data", "Cookies", "History", "StorableArchiveItems.json"]))
            }
        }
        print("PASS 16 Arc profile and category combinations, no excluded icon or extension reads, no password or cookie reads")
    }

    static func main() throws {
        precondition(ProcessInfo.processInfo.environment["CRA_ARC_DIR"] != nil)
        for mask in 0..<16 {
            _ = try discover(PiArcPreview(archive: mask & 1 != 0, preferences: mask & 2 != 0,
                                          routing: mask & 4 != 0, ranking: mask & 8 != 0))
        }
        _ = try discover(PiArcPreview(icons: true))
        _ = try discover(PiArcPreview(extensions: true))
        _ = try discover(PiArcPreview(signIns: true))
        _ = try discover(.all)
        print("PASS 16 Arc file combinations, independent icons, extensions and profile lookup, plus full discovery")

        try checkProfiles()
        let sidebar = try discover(PiArcPreview())
        let first = sidebar.spaces[0]
        var choices = PiImportChoices()
        choices.setAll(false)
        choices.pins = true
        var review = PiImportReview()
        for space in sidebar.spaces { review.targets[space.historySource] = .create }
        review.limitToSelectedProfiles(in: sidebar, selected: [0])
        let picked = review.filtered(sidebar, choices: choices, spaces: [0], existing: [])
        precondition(picked.spaces.count == 1 && picked.spaces.first?.title == first.title)
        precondition(picked.spaces[0].pinned.count == first.pinned.count && !first.pinned.isEmpty)
        precondition(picked.spaces[0].today.isEmpty && picked.spaces[0].favorites.isEmpty)
        precondition(review.allowed(first.historySource) && !review.allowed(sidebar.spaces[1].historySource))
        precondition(PiPreviewTrace.files == ["StorableSidebar.json"])
        print("PASS full preview followed by a single Space, pins only, uses the sidebar alone")

        let data = try Data(contentsOf: ArcImporter.supportDir.appendingPathComponent("StorableSidebar.json"))
        PiPreviewTrace.files = []
        let standalone = try ArcImporter.plan(sidebar: data, sidebarOnly: true)
        precondition(standalone.spaces.count == 2 && PiPreviewTrace.files.isEmpty)
        print("PASS standalone sidebar ignores optional default files")

        let row = ImportedTypedHistory.Row(url: "https://example.test/a", title: "Test", typedCount: 0, visitCount: 4, lastVisit: Date())
        let typed = PiHistoryBatch(typed: [row], browserCount: 4)
        let hidden = PiHistoryBatch(visits: [row], readable: false)
        precondition(PiHistoryBatch.pinSuggestions([typed, hidden]).isEmpty)
        let sites = PiHistoryBatch.pinSuggestions([typed, hidden, PiHistoryBatch(visits: [row, row])])
        precondition(sites.count == 1 && sites[0].host == "example.test" && sites[0].visits == 8)
        precondition(PiPreviewTrace.files.isEmpty)
        print("PASS onboarding suggestions use reviewed recent pages without reopening browser databases")
    }
}
