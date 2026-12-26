import AppKit
import CraCore

/// Compare independent selection outcomes to the combined count-only report.
@MainActor enum Inventory {
    static func check(store: SidebarStore, root: URL, payload: PiScopePayload, plan: ImportPlan, manifest: PiScopePayload.Manifest,
                      active: [Space], picture: Data) throws {
        let decoder = JSONDecoder()
        precondition(active.count == 2 && active.map(\.id) == manifest.spaces)
        precondition(payload.files.count == 8)
        precondition(manifest.counts == ["Spaces":2,"Web pages":5,"Folders":0,"Archive entries":2,"Notes":2,
                                        "Shortcut overrides":1,"Easels":1,"Visual Boosts":1])
        precondition(manifest.sidebarItems.count == 5 && Set(manifest.sidebarItems).count == 5)
        let keyboard = try decoder.decode(KeyBindingOverrides.self, from: payload.files["Shortcuts.json"]!)
        precondition(keyboard.shortcuts.count == 1 && keyboard.shortcuts["newWindow"] == [])
        let rawNotes = try decoder.decode(PiDocumentArchive.self, from: payload.files["Notes-Default.json"]!)
        precondition(rawNotes.notes[0].pictures?["map.png"] == picture)
        let board = try decoder.decode(PiDocumentArchive.self, from: payload.files.first { $0.key.hasPrefix("Easel-") }!.value)
        let pictureKept = board.easels[0].pictures["canvas.png"] == picture
        precondition(pictureKept)
        if !payload.files.keys.contains(where: { $0.hasSuffix(".md") || $0.hasSuffix(".html") }) {
            print("GAP The selected folder has editable records but no combined Markdown, HTML bookmarks or explicit omissions inventory")
        }
        print("PASS Eight files including versioned manifest, original Note image and explicit shortcut clear. Easel original bytes retained = " + String(pictureKept))
        let records = try decoder.decode([PiScopePayload.Closed].self, from: payload.files["Archive.json"]!)
        precondition(records.count == 2)
        var source = plan
        precondition(source.spaces.count == 2 && source.spaces[0].favorites.count == 1 && source.spaces[1].favorites.isEmpty)
        // Model the extra Arc records which a portable Pi Space file does not describe.
        source.spaces[1].favorites = source.spaces[0].favorites
        for i in source.spaces.indices {
            source.spaces[i].favoritesList = "synthetic-shared"
            source.spaces[i].skipped = [.init(title:"Unsupported",url:"about:config",reason:.notAWebPage)]
        }
        let folders = ["Default","Other"]
        for i in source.spaces.indices {
            source.spaces[i].profile = ImportedProfile(folder:folders[i],name: i == 0 ? "Home" : "Travel")
            source.spaces[i].historyFolder = folders[i]
        }
        source.archive = records.map { item in
            ImportedArchiveEntry(pageTitle:item.title, url:item.url, archivedAt:item.date, reason:.manual,
                                 spaceTitle:active.first { $0.id == item.spaceID }!.title)
        }
        source.settings.sidebarWidth = 250
        source.settings.showToolbar = false
        source.settings.habits = [.init(name:"tidyTabs",isOn:false),.init(name:"instantLinks",isOn:true)]
        source.settings.siteProfiles = [.init(site:"home.test",folder:"Default"), .init(site:"away.test",folder:"Other")]
        source.settings.linkRoutes = [.init(match:.host,text:"away.test",destination:.space(title:active[1].title)),
                                      .init(match:.host,text:"lost.test",destination:.unresolved)]
        source.commandBarPicks = [.init(query:"tile",url:"https://example.test/tile",selectedAt:nil,kind:.tab)]
        let known: Set<String> = ["https://example.test/closed/0"]
        var choices = PiImportChoices()
        choices.setAll(true)
        var review = PiImportReview(targets:["Default":.create,"Other":.create])
        review.searchSelections = ["Default":.google,"Other":.duckduckgo]
        let extensions = ["Default":true,"Other":true,"Unavailable":true]
        let allMappings = review
        let both = review.filtered(source, choices:choices, spaces:[0,1], existing:[])
        let pair = PiImportInventory(plan:both,knownArchive:known)
        let removed = review.filtered(source, choices:choices, spaces:[0], existing:[])
        let one = PiImportInventory(plan:removed,knownArchive:known)
        print("Full review rows",pair.entries.count,pair.shared,pair.unsupported,pair.existingArchive)
        print("After Space deselection",one.entries.count,one.shared,one.unsupported,one.existingArchive,
              "archive",removed.archive.count,"search",removed.settings.piSearch.count,"sites",removed.settings.siteProfiles.count)
        precondition(pair.entries.count == 10 && pair.shared == 1 && pair.unsupported == 2 && pair.existingArchive == 1)
        precondition(both.report(includeArchive:true)[.favorites].copied == 1 && both.settings.habits.map(\.name) == ["tidyTabs"])
        precondition(both.settings.showToolbar == false && both.settings.sidebarWidth == 250 && both.settings.piSearch.count == 2)
        precondition(both.settings.linkRoutes.count == 1 && both.settings.siteProfiles.count == 2 && both.commandBarPicks.count == 1)
        precondition(one.entries.count == 6 && removed.archive.count == 2 && removed.settings.piSearch.count == 2 && removed.settings.siteProfiles.count == 2)
        let redacted = pair.receipt(archiveOverflow: 0)
        precondition(redacted.contains("10 rows") && redacted.contains("Selected for import · 6"))
        precondition(redacted.contains("Shared references counted elsewhere · 1"))
        precondition(redacted.contains("Unsupported link rows · 2"))
        precondition(!redacted.contains("example.test") && !redacted.contains("Default") && !redacted.contains("https"))
        precondition(pair.receipt(archiveOverflow: 1).contains("Selected for import · 5"))
        precondition(review.unrelatedProfiles(in:source,selected:[0,1]).isEmpty)
        precondition(review.unrelatedProfiles(in:source,selected:[0]) == ["Other"])
        var narrowed = review
        narrowed.limitToSelectedProfiles(in: source, selected:[0])
        let scoped = narrowed.filtered(source, choices:choices, spaces:[0], existing:[])
        precondition(scoped.archive.count == 1 && scoped.settings.piSearch.count == 1 && scoped.settings.siteProfiles.count == 1)
        precondition(narrowed.extensionSources("sample", extensions) == ["Default"])
        precondition(narrowed.targets["Other"] == .skip && narrowed.searchSelections["Other"] == nil)
        precondition(PiImportInventory(plan:scoped, knownArchive:known).entries.count == 5)
        print("PASS Reconciled 10 rows to 6 candidates, 1 shared reference, 1 existing and 2 unsupported. Independent choices retained until explicit profile narrowing reduced to 5 rows")
        precondition(one.shared == 0 && one.unsupported == 1 && removed.settings.linkRoutes.isEmpty)
        precondition(review.extensionSources("sample", extensions) == Set(folders))
        review.targets["Other"] = .skip
        let skipped = review.filtered(source,choices:choices,spaces:[0,1],existing:[])
        let filtered = PiImportInventory(plan:skipped,knownArchive:known)
        print("After profile exclusion",filtered.entries.count, "archive",skipped.archive.count,"search",skipped.settings.piSearch.count)
        precondition(filtered.entries.count == 5 && filtered.shared == 0 && filtered.unsupported == 1 && filtered.existingArchive == 1)
        precondition(skipped.settings.piSearch.count == 1 && skipped.settings.siteProfiles.count == 1 && skipped.commandBarPicks.isEmpty)
        precondition(review.extensionSources("sample", extensions) == ["Default"])
        print("PASS Two profiles, shared Favorite, four web tabs, two unsupported records, one prior archive row and one new row. Explicit profile exclusion trimmed dependent mappings")
        let bookmarks = "# Home\n- https://example.test/tile\n- file:///omitted\n# Away\n- https://example.test/travel\n"
        let portable = try PiBookmarkFile.plan(Data(bookmarks.utf8),isHTML:false)
        precondition(portable.spaces.count == 2 && portable.tabCount == 2)
        precondition(PiImportInventory(plan:portable,knownArchive:[]).unsupported == 1)
        let histories = folders.map { PiHistoryBatch.read(dataDir:root.appendingPathComponent("history"), folder:$0, kind:.chromium, parts:[.typed,.visits,.browser]) }
        for item in histories {
            print("History counts",item.typed.count,item.visits.count,item.browserCount ?? -1)
            precondition(item.readable && item.typed.count == 1 && item.visits.count == 2 && item.browserCount == 2)
        }
        let windows = PiWorkspaceFile(windows:[.init(spaceID:active[0].id),.init(spaceID:active[1].id),.init(kind:"private"),.init(kind:"blank")])
        let preview = try PiWorkspaceFile.decode(JSONEncoder().encode(windows))
        let destinations = active.map { PiWorkspaceFile.Destination(id:$0.id,name:$0.title,profile:nil,pages:[]) }
        precondition(preview.preview(destinations).map(\.status) == [.ready,.ready,.excludedPrivate,.excludedBlank])
        precondition(preview.preview([destinations[0]]).map(\.status) == [.ready,.missingSpace,.excludedPrivate,.excludedBlank])
        var media = PiMediaPlan()
        let files = root.appendingPathComponent("media")
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories:false)
        try picture.write(to:files.appendingPathComponent("chosen.png"))
        let table = #"{"downloads":[{"path":"chosen.png"},{"path":"chosen.png"},{"path":"hidden","incognito":true}],"captures":["lost.png"],"media":[{"url":"https://example.test/no"}]}"#
        try media.addRecords(Data(table.utf8))
        try media.match(in:files)
        let statuses = Set(media.states(history:[]).values.map(\.rawValue))
        precondition(media.skipped == 1 && media.rows.count == 4 && statuses.count == 4)
        print("PASS Two synthetic history databases, ordinary/private/blank window states, local, repeated, missing, remote and private media")
        try ReportChecks.run(store:store, source:source, choices:choices, review:allMappings,
            histories:histories, root:root, windows:preview.preview([destinations[0]]),
            media:media, notes:rawNotes.notes, board:board.easels[0], shortcuts:keyboard.shortcuts.count)
    }
}
