import AppKit
import CraCore

@main @MainActor private enum Acceptance {
    typealias Record = [String: Any]
    static var checks = 0
    static func check(_ condition: Bool, _ why: String) {
        precondition(condition, why)
        checks += 1
    }
    static func synthetic() throws -> Data {
        var items: [Any] = []
        func add(_ id: String, _ node: Record) { items += [id, node] }
        func tab(_ id: String) {
            add(id, ["data": ["tab": ["savedURL":"https://example.test/" + id]], "title": id])
        }
        let space: Record = ["title":"Reading","containerIDs":["pinned","pins","unpinned","today"]]
        add("pins", ["childrenIds":["triple","reduced","gone","live","empty","wide"]])
        add("today", ["childrenIds":["nest0","today-missing"]])
        let attrs: Record = ["layoutOrientation":"vertical", "focusItemID":"b",
                             "itemWidthFactors":["b", 0.3, "a", 0.2, "c", 0.5] as [Any]]
        add("triple", ["data":["splitView":attrs], "childrenIds":["a","b","c"]])
        add("reduced", ["data":["splitView":Record()], "childrenIds":["d","missing"]])
        add("empty", ["data":["splitView":Record()], "childrenIds":[String]()])
        let damaged: Record = ["focusItemID":"other","layoutOrientation":"invalid","itemWidthFactors":["f",-1] as [Any]]
        add("wide", ["data":["splitView":damaged], "childrenIds":["f","g","other"]])
        let account: Record = ["automaticLiveFolderData":["dataSource":["github":Record()]]]
        add("live", ["data":["list":account], "childrenIds":["e"]])
        for name in ["a","b","c","d","e","f","g"] { tab(name) }
        // Exactly 32 levels before missing children. Mixed split and folder
        // records stress the worker's stack and preserve siblings after damage.
        for n in 0..<33 {
            let kind = n % 2 == 0 ? "list" : "splitView"
            add("nest\(n)", ["data":[kind:Record()], "childrenIds":["nest\(n+1)", "leaf\(n)"]])
            tab("leaf\(n)")
        }
        let main: Record = ["spaces":["r",space] as [Any],"items":items]
        return try JSONSerialization.data(withJSONObject:["sidebar":["containers":[main]]])
    }

    static func recover(_ store: SidebarStore) async throws {
        let data = try synthetic()
        let plan = try await Task.detached {
            try ArcImporter.plan(sidebar:data, archive:nil, ranking:nil, sidebarOnly:true)
        }.value
        let space = plan.spaces[0]
        check(space.skipped.contains { $0.title == "Folder nesting exceeds 32 levels" }, "depth guard")
        check(space.today.count == 1, "real sibling retained")
        check(space.pinned.count == 4, "intact, fallback, offline, reduced")
        let warnings = space.piRecoveryWarnings
        check(warnings.contains("Pinned › 2 · Split with 1 of 2 panes. Restored as one tab."), "one pane")
        check(warnings.contains("Pinned › 3 · Missing pin or pane. Skipped."), "pin address")
        check(warnings.contains("Pinned › 5 · Split with 0 of 0 panes. Skipped."), "empty split")
        check(warnings.contains("Pinned › 6 › Pane 3 · Missing pin or pane. Skipped."), "listed absent pane")
        check(warnings.filter { $0.hasPrefix("Pinned › 6 ·") }.count == 4, "count, direction, width, focus")
        check(warnings.filter { $0.contains("Live Folder") }.count == 1, "offline warning")
        check(warnings.allSatisfy { !$0.contains("example.test") }, "no addresses in warnings")
        var pick = PiImportChoices()
        pick.today = false
        let onlyPins = pick.space(space)
        check(onlyPins.piRecoveryWarnings.allSatisfy { $0.hasPrefix("Pinned") }, "warning scope")
        pick.today = true
        pick.pins = false
        check(pick.space(space).piRecoveryWarnings.allSatisfy { $0.hasPrefix("Today") }, "exclude pins")
        let result = store.apply(ImportPlan(source:"Fixture",spaces:[onlyPins]), includeArchive:false, includeSettings:false)
        let roots = store.children(of:store.space(result.spaceIDs[0])!.pinnedContainerID)
        check(roots.count == 4, "imported tree")
        let pages = store.children(of:roots[0].id), split = roots[0].split!
        check(pages.map(\.title) == ["a","b","c"], "pane order")
        check(split.focusTabID == pages[1].id && split.orientation == .vertical, "split orientation and focus")
        check(pages.map { split.widthFactors[$0.id] } == [0.2,0.3,0.5], "pane widths by identity")
        check(roots[1].tab?.url == "https://example.test/d", "fallback address")
        check(roots[2].isFolder && !roots[2].isLiveFolder, "no provider")
        check(store.children(of:roots[2].id).first?.tab?.url == "https://example.test/e", "offline child")
        check(store.children(of:roots[3].id).map(\.title) == ["f","g"], "remaining order")
        check(store.integrityProblems().isEmpty, "valid sidebar")
        print("PASS M18 ·", checks, "mixed sidebar, visibility and integrity assertions")
    }

    static func settings(_ store: SidebarStore) throws {
        let start = checks
        let root = ArcImporter.userData
        try FileManager.default.createDirectory(at:root, withIntermediateDirectories:true)
        func source(_ name: String, _ engine: ChromiumSearchEngine) throws {
            let folder = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true)
            let prefs: Record = ["default_search_provider_data":["template_url_data": engine.templateURLData]]
            try JSONSerialization.data(withJSONObject:prefs).write(to:folder.appendingPathComponent("Preferences"))
        }
        try source("Default", ChromiumSearchEngine(.duckduckgo))
        try source("Profile 1", ChromiumSearchEngine(.bing))
        try source("Unrecognized", ChromiumSearchEngine(name:"Foreign",keyword:"custom",url:"https://example.test/?q={searchTerms}"))
        let plist: Record = ["topBarURLEnabled":false, "toolbarShowFullURLsEnabledPreference":true, "weirdSetting":false,
                             "unknownText":"private", "authToken":true, "unknownNumber":1, "secretName":true,
                             "instantLinksEnabled":true, "hoverCardsEnabled":true]
        try PropertyListSerialization.data(fromPropertyList:plist,format:.xml,options:0)
            .write(to:ArcImporter.supportDir.appendingPathComponent("company.thebrowser.Browser.plist"))
        let profile = store.createProfile(name:"Studio")
        let view = Review(store)
        view.review.targets = ["Default":.existing("Default"), "Profile 1":.existing(profile.directoryName)]
        view.reviewProviders()
        check(view.didReadProviders && view.searchSources == ["Default":.duckduckgo,"Profile 1":.bing], "source provider")
        check(view.existingSearch("Default") == SearchEngine.google.label, "current default")
        check(view.existingSearch("Profile 1") == SearchEngine.brave.label, "existing destination")
        var audit = PiPreferenceAudit()
        audit.inspect(ArcImporter.storedPreferences)
        check(audit.notices.contains("weirdSetting · Off"), "unknown boolean")
        check(audit.notices.contains("unknownText · Text") && audit.notices.contains("unknownNumber · Number"), "unknown scalar types")
        check(audit.hidden == 2 && audit.unknown == 5 && !audit.notices.joined().contains("authToken") && !audit.notices.joined().contains("private"), "unsafe fields hidden")
        check(view.review.searchSelections.isEmpty, "opt-in")
        check(ArcImporter.showsToolbar == false && ArcImporter.showsFullURL == true, "stored false")
        check(PiImportReview.stockSearch(root:root,folder:"Unrecognized") == nil, "custom endpoint")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Alias"), withDestinationURL:root.appendingPathComponent("Default"))
        for key in ["Alias","../Default",".","", "absent"] {
            check(PiImportReview.stockSearch(root:root,folder:key) == nil,"bad reference")
        }
        view.review.searchSelections = view.searchSources
        var input = ImportPlan(source:"Synthetic")
        input.settings.showToolbar = ArcImporter.showsToolbar
        input.settings.toolbarShowsFullURL = ArcImporter.showsFullURL
        input.settings.sidebarWidth = 339
        input.settings.autoArchive = .sevenDays
        input.settings.habits = ArcHabitsImport.values(in:ArcImporter.habitPreferences)
        view.review.excluded = ["toolbarShowsFullURL"]
        func selected(_ on: Bool = true) -> ImportPlan {
            view.review.filtered(input, choices:PiImportChoices(preferences:on), spaces:[], existing:[])
        }
        check(selected(false).settings.isEmpty,"disable all preferences")
        view.review.targets["Profile 1"] = .existing("Default")
        check(selected().settings.piSearch.isEmpty,"conflicting aliases")
        view.review.targets["Profile 1"] = .skip
        check(selected().settings.piSearch == ["Default":.duckduckgo], "profile omitted")
        view.review.targets["Profile 1"] = .existing(profile.directoryName)
        store.settings.showToolbar = true
        store.settings.toolbarShowsFullURL = false
        store.settings.instantLinks = false
        store.settings.fiveSecondPreviews = false
        var plan = selected()
        plan.piDestinations = view.review.targets
        check(plan.settings.habits.isEmpty, "network approval cannot come from file")
        let result = store.apply(plan,includeArchive:false,includeSettings:true)
        view.apply(plan,result:result)
        let expected = ["Default":"duckduckgo.com",profile.id.uuidString:"bing.com"]
        check(SearchEngines.shared.picked == expected,"exact profile write scope")
        check(view.failures.isEmpty, "successful request")
        SearchEngines.shared.ownerBlocks = true
        view.apply(plan,result:result)
        check(view.failures.count == 2, "extension blocker reported")
        view.reviewProviders()
        check(view.review.searchSelections.isEmpty,"refresh clears grants")
        for key in ["chatGPTInCommandBar","notifyMe","allowAppleEventsJavaScript","sitePermissions","syncEnabled","externalAppsEnabled"] {
            let values = [ArcHabitsImport.Value(name:key,isOn:true)]
            var sample = AppSettings()
            sample.chatGPTInCommandBar = false
            sample.notifyMe = false
            sample.allowAppleEventsJavaScript = false
            check(ArcHabitsImport.applyLocal(values,to:&sample) == 0, "unsupported approval")
        }
        store.flushSaves()
        print("PASS M20 ·", checks - start, "provider, opt-in and preference assertions with a recording engine adapter")
    }

    static func reviewedSettings(_ store: SidebarStore) throws {
        let start = checks
        let src = ArcImporter.supportDir
        let file = src.appendingPathComponent("company.thebrowser.Browser.plist")
        let windows = src.appendingPathComponent("StorableWindows.json")
        let sidebar = try synthetic()
        func load() throws -> ImportPlan {
            try ArcImporter.plan(sidebar: sidebar, archive: nil, ranking: nil)
        }
        let hidden = "pi-hidden-test-marker"
        let values: Record = [
            "topBarURLEnabled": false, "toolbarShowFullURLsEnabledPreference": true,
            "autoArchiveTimeThreshold": "sevenDays", "modalEnabled": false,
            "shiftClickModalEntryPointEnabled": false, "disableShiftClickToOpenLinksInModal": false,
            "domainToProfilePreferences":["work.example":"Default"],
            "hoverCardsEnabled":true, "instantLinksEnabled":true,
            "globalLittleBrowserHotkeyEnabled":1, "unknownFlag":false, "numberSetting":101,
            "labelSetting":hidden, "groupSetting":["nested":hidden], "listSetting":[hidden],
            "objectBlob":Data(hidden.utf8), "dateSetting":Date(timeIntervalSince1970:0),
            "tokenName":hidden, "sessionAuthorized":true, "app.site":hidden, "ABCDEF0123456789":true,
            "externalAppsEnabled":true
        ]
        let payload = try PropertyListSerialization.data(fromPropertyList:values,format:.binary,options:0)
        try payload.write(to:file)
        try JSONSerialization.data(withJSONObject:["sidebarViewPreferences":["sidebarWidth":339, "extraFlag":false] as Record])
            .write(to:windows)
        let plan = try load()
        let settings = plan.settings
        check(settings.sidebarWidth == 339 && settings.autoArchive == .sevenDays, "reads layout and synthetic threshold")
        check(settings.showToolbar == false && settings.toolbarShowsFullURL == true, "boolean values remain explicit")
        check(settings.habits.first { $0.name == "peekOnShiftClick" }?.isOn == false, "direct setting wins the conflict")
        check(settings.habits.first { $0.name == "littleWindowShortcutEverywhere" } == nil, "numeric impostor omitted")
        check(settings.siteProfiles.count == 1, "site routing is handled separately")
        let audit = plan.piPreferenceAudit
        let notices = audit.notices.joined(separator:"\n")
        check(audit.unknown == 13 && audit.invalid == 1 && audit.hidden == 4 && audit.conflicts == 1, "all keys counted independently")
        for kind in ["Number","Text","List","Group","Data","Date","Off","On","Unsupported value","Conflicting switches"] {
            check(notices.contains(kind), "missing kind " + kind)
        }
        for marker in [hidden,"sessionAuthorized","tokenName","app.site","ABCDEF0123456789","work.example","101"] {
            check(!notices.contains(marker), "no disclosure of private names or unsupported payloads")
        }
        let review = Review(store)
        review.review.targets = ["Default":.existing("Default"),"Profile 1":.skip]
        review.review.excluded = ["toolbarShowsFullURL","peekOnShiftClick"]
        var choices = PiImportChoices()
        choices.setAll(false)
        choices.preferences = true
        let selected = review.review.filtered(plan, choices:choices, spaces:[], existing:[])
        check(selected.settings.habits.map(\.name) == ["peekLinksToOtherSites"], "only allowed non-excluded switches")
        check(selected.settings.siteProfiles.isEmpty && selected.settings.toolbarShowsFullURL == nil, "routing and one preference omitted")
        let before = review.preferenceCounts(plan, picked:selected)
        for marker in ["Unsupported preference keys 13","Invalid preference values 1","Conflicting switches 1","Excluded settings 2","Device approvals not inherited 2","Profile search choices not reviewed"] {
            check(before.contains(marker), "redacted counts include " + marker)
        }
        for marker in [hidden,"unknownFlag","modalEnabled","work.example","Studio","Default","Label","/Users/","http"] {
            check(!before.contains(marker), "counts only")
        }
        check(review.searchReads.isEmpty, "no provider payload read during default review")
        review.reviewProviders()
        check(Set(review.searchReads.keys) == ["Default"], "no provider for skipped Work profile")
        check(review.preferenceCounts(plan, picked:selected).contains("Search choices excluded 1"), "opt-in count")
        let privateChoice = ChromiumSearchEngine(name:hidden,keyword:"duckduckgo.com",url:"https://private.invalid/?x={searchTerms}")
        let test = ArcImporter.userData.appendingPathComponent("Test")
        try FileManager.default.createDirectory(at:test,withIntermediateDirectories:true)
        let provider = test.appendingPathComponent("Preferences")
        let template: Record = ["default_search_provider_data":["template_url_data":privateChoice.templateURLData]]
        try JSONSerialization.data(withJSONObject:template).write(to:provider)
        func read() -> PiImportReview.SearchRead {
            PiImportReview.searchRead(root:ArcImporter.userData,folder:"Test")
        }
        check(read().engine == .duckduckgo && read().replacesTemplate, "explicit keyword substitution")
        check(!read().label.contains(hidden) && !read().label.contains("private.invalid"), "no custom provider strings")
        try Data("damaged".utf8).write(to:provider)
        check(read().label.contains("Could not read"), "unreadable preferences")
        try Data("{}".utf8).write(to:provider)
        check(read().label == "No saved provider", "absent preference")
        try FileManager.default.removeItem(at:provider)
        check(read().label == "No saved provider", "absent file")
        try FileManager.default.createSymbolicLink(at:provider,withDestinationURL:file)
        check(read().label.contains("Could not read"), "refuse provider file alias")
        try Data("damaged".utf8).write(to:file)
        try Data("damaged".utf8).write(to:windows)
        let bad = try load()
        check(bad.piPreferenceAudit.unreadable == 2 && bad.settings.isEmpty && bad.piPreferenceAudit.counts.contains("unknown"), "damaged files recorded without made-up totals")
        let justSidebar = try ArcImporter.plan(sidebar:sidebar,archive:nil,ranking:nil,sidebarOnly:true)
        check(justSidebar.piPreferenceAudit.notices.isEmpty && justSidebar.settings.isEmpty, "sidebar-only read bypassed preference files")
        check(plan.piPreferenceAudit.notices == audit.notices && plan.settings.showToolbar == false, "review does not drift with source edits")
        try JSONSerialization.data(withJSONObject:["sidebarViewPreferences":["sidebarWidth":true]]).write(to:windows)
        try PropertyListSerialization.data(fromPropertyList:["autoArchiveTimeThreshold":"broken","topBarURLEnabled":1] as Record,
                                           format:.xml,options:0).write(to:file)
        let invalid = try load()
        check(invalid.settings.isEmpty && invalid.piPreferenceAudit.invalid == 3, "invalid typed preferences skipped")
        var many = PiPreferenceAudit()
        many.inspect(Dictionary(uniqueKeysWithValues: (1...175).map { ("unknown\($0)",$0) }))
        check(many.unknown == 175 && many.notices.count == 151 && many.notices.last?.hasSuffix("25") == true, "bounded display, exact count")
        print("PASS M20, M11 and M12 ·",checks - start,"typed settings, redacted counts, skipped provider, malformed sources, partial selection and conflicting values")
    }

    static func main() async throws {
        let store = AppComposition(clock:ManualScheduler()).store
        if CommandLine.arguments.last == "first" {
            try await recover(store)
            try settings(store)
            try reviewedSettings(store)
        }
        check(!store.settings.showToolbar && !store.settings.toolbarShowsFullURL, "toolbar and excluded setting")
        check(!store.settings.instantLinks && !store.settings.fiveSecondPreviews, "no grants")
        check(store.prefs.sidebarWidth == 339, "sidebar width persisted")
        check(store.settings.autoArchive == .sevenDays, "archive persisted")
        print("PASS M20 · 4 persisted preference checks ·", CommandLine.arguments.last!)
    }
}
