import AppKit
import CryptoKit
import Foundation
import Observation

// Importers read Arc's and Dia's on-disk stores (see docs/arc-reverse-engineering.md)
// into a neutral ImportPlan that the store applies.

struct ImportedItem {
    var customTitle: String?
    var pageTitle: String = ""
    var url: String?
    /// A snapshot can specify a live web address separately from the pin's saved home.
    var piCurrentURL: String?
    var isFolder = false
    var children: [ImportedItem] = []
    var createdAt = Date()
    /// Cached favicon file in the source browser, if any.
    var faviconPath: String?
    /// A live folder's source and filter (Arc's GitHub live folder, #215): it keeps refreshing.
    var liveFolder: LiveFolderData?
    /// An imported folder's custom icon (Arc: `data.list.customInfo.iconType`).
    var folderIconPick: FolderIconPick? = nil
    var piIconWarning: String? = nil
    /// The live item a tab in a live folder stands for (Arc: `liveItemID.url`).
    var liveItemURL: String?
    /// The source's list a favorite came from, when it isn't its space's (Arc: the Top Apps
    /// container a space shows or borrows). The favorites tile counts each list once.
    var favoritesList: String?
    /// Arc's split view: `children` are its panes in pane order, and it comes over as a split (#979).
    /// `isFolder` stays true so counts and icons reach the panes like a folder's tabs.
    var split: ImportedSplit?
}

/// Arc's SidebarSplitViewData, by pane index (the panes' Arc ids don't come over).
struct ImportedSplit: Equatable {
    var orientation: SplitOrientation = .horizontal
    var icon: SpaceIcon = .none
    /// Each pane's share, in pane order; Arc keeps only the first's on a split never resized.
    var widthFactors: [Double?] = []
    /// The pane that had the keyboard (Arc: focusItemID).
    var focusIndex: Int?
}

struct ImportedSpace {
    var piSourceID: String? = nil
    var piAmbiguousFavorites = false
    var piAppearanceWarnings: [String] = []
    /// Human-readable positions, never source IDs or addresses. Counts of
    /// degraded containers stay separate from counts of omitted links.
    var piRecoveryWarnings: [String] = []
    mutating func limitWarnings(favorites: Bool, pins: Bool, today: Bool) {
        piRecoveryWarnings.removeAll {
            (!favorites && $0.hasPrefix("Favorites")) ||
            (!pins && $0.hasPrefix("Pinned")) || (!today && $0.hasPrefix("Today"))
        }
    }

    /// Recompute from the selected groups so deselected folders never trigger warnings.
    var piFolderPreviews: [(path: String, icon: FolderIconPick?, warning: String?)] {
        var result: [(String, FolderIconPick?, String?)] = []
        func visit(_ roots: [ImportedItem], _ prefix: String) {
            for item in roots where item.isFolder {
                let name = prefix + " › " + (item.customTitle ?? "Folder")
                if item.split == nil {
                    result.append((name, item.folderIconPick, item.piIconWarning))
                }
                visit(item.children, name)
            }
        }
        visit(favorites, "Favorites")
        visit(pinned, "Pinned")
        visit(today, "Today")
        return result
    }
    var title: String
    var emoji: String
    /// An SF Symbol shown instead of `emoji` (then empty): Arc's Icon-tab glyphs.
    var symbol: String? = nil
    var theme: SpaceTheme?
    /// The space's own favorites (Arc: the top apps of the space's profile).
    var favorites: [ImportedItem] = []
    var pinned: [ImportedItem] = []
    var today: [ImportedItem] = []
    /// The source browser's profile the space was on, when it is not Default (Arc, GitHub #131).
    var profile: ImportedProfile?
    /// The source's list `favorites` is, when spaces share it (Zen's Essentials, Yab's shared tiles);
    /// nil for the space's own. A favorite's own `favoritesList` comes first.
    var favoritesList: String?
    /// What the importer left out of this space, listed after the import.
    var skipped: [ImportSkip] = []
    /// The source profile folder the space's tabs come from, when `profile` doesn't say (Chrome's and
    /// Dia's spaces land on Default whatever their profile): its History's typed addresses come along (#809).
    var historyFolder: String? = nil

    /// The source profile folder whose History holds what was typed in this space.
    var historySource: String { historyFolder ?? profile?.folder ?? "Default" }
}

/// A source profile whose typed addresses an import brings (#809), and the Cra profile they go on (nil: Default).
struct ImportHistorySource: Hashable {
    var folder: String
    var profile: UUID?
}

/// A Chromium profile of the source browser: its folder under `User Data` and the name it shows.
struct ImportedProfile: Hashable {
    var folder: String
    var name: String
}

struct ImportedArchiveEntry {
    var customTitle: String?
    var pageTitle: String
    var url: String
    var archivedAt: Date
    var reason: ArchiveReason
    var spaceTitle: String?
    /// A legacy Dia archive can name its profile even when no sidebar was chosen.
    var piSourceProfile: String? = nil
    /// Cached favicon file in the source browser, if any.
    var faviconPath: String? = nil
}

/// Air Traffic Control destinations name spaces by title; ids differ between browsers.
enum ImportedLinkDestination: Hashable {
    case unresolved
    case mostRecentSpace
    case space(title: String)
    case littleWindow(spaceTitle: String?)
}

struct ImportedLinkRoute {
    var match: LinkMatchStyle
    var text: String
    var destination: ImportedLinkDestination
}

/// The profile folder picked for a site in a Little Arc.
struct ImportedSiteProfile: Equatable {
    var site: String
    var folder: String
}

struct ImportedSettings {
    var autoArchive: AutoArchiveThreshold?
    var sidebarWidth: Double?
    var showToolbar: Bool?
    var toolbarShowsFullURL: Bool?
    var linkRoutes: [ImportedLinkRoute] = []
    var defaultLinkDestination: ImportedLinkDestination?
    /// Arc's domainToProfilePreferences, by site, so two reads of one file are equal.
    var siteProfiles: [ImportedSiteProfile] = []
    /// Arc's switches it stored a value for (ArcHabitsImport, #1726), in that table's order.
    var habits: [ArcHabitsImport.Value] = []
    /// Stock provider choices only, explicitly checked in the review sheet.
    var piSearch: [String: SearchEngine] = [:]

    var isEmpty: Bool {
        autoArchive == nil && sidebarWidth == nil && showToolbar == nil && toolbarShowsFullURL == nil && linkRoutes.isEmpty && defaultLinkDestination == nil
            && siteProfiles.isEmpty && habits.isEmpty && piSearch.isEmpty
    }
}

/// Materialize a separate value for preview and apply. Nothing removed here can be
/// restored accidentally by clicking Back, hovering the preview or switching profiles.
struct PiImportChoices {
    var favorites = true
    var pins = true
    var today = true
    var appearance = true
    var archive = true
    var preferences = true
    var routing = true
    var history = false
    var ranking = false

    mutating func setAll(_ on: Bool) {
        self = PiImportChoices(favorites: on, pins: on, today: on, appearance: on, archive: on,
                               preferences: on, routing: on, history: on, ranking: on)
    }

    func space(_ source: ImportedSpace) -> ImportedSpace {
        var result = source
        result.limitWarnings(favorites: favorites, pins: pins, today: today)
        if !pins { result.pinned = [] }
        if !today { result.today = [] }
        if !favorites {
            result.favorites = []
            result.favoritesList = nil
            result.skipped.removeAll { $0.kind == .favorites }
        }
        if !pins && !today { result.skipped.removeAll { $0.kind == .tabs } }
        if !appearance {
            result.theme = nil
            result.emoji = ""
            result.symbol = nil
        }
        return result
    }

    func filter(_ source: ImportPlan, spaces: Set<Int>) -> ImportPlan {
        var result = source.selecting(spaces: spaces.intersection(source.spaces.indices), favorites: favorites)
        result.spaces = result.spaces.map(space)
        if !archive { result.archive = []; result.archiveSkipped = [] }
        if !ranking { result.commandBarPicks = [] }
        if !preferences {
            result.settings = ImportedSettings(linkRoutes: source.settings.linkRoutes,
                                              defaultLinkDestination: source.settings.defaultLinkDestination,
                                              siteProfiles: source.settings.siteProfiles)
        }
        if !routing {
            result.settings.linkRoutes = []
            result.settings.defaultLinkDestination = nil
            result.settings.siteProfiles = []
        }
        return result
    }
}

/// All names in this map are for display. Destination identity is the Chromium
/// directory, so a renamed Pi profile or another "Work" cannot redirect an import.
enum PiImportTarget: Equatable, Hashable {
    case create, existing(String), skip
}

struct PiImportReview {
    var targets: [String: PiImportTarget] = [:]
    var excluded: Set<String> = []
    var resolved: [String: ImportedLinkDestination] = [:]
    var disabledExtensions: [String: Set<String>] = [:]
    /// Independent category selections are the default. Narrowing the import is an explicit choice.
    /// A shared profile survives as long as any selected Space still uses it.
    func unrelatedProfiles(in input: ImportPlan, selected: Set<Int>) -> Set<String> {
        let linked = Set(selected.compactMap { input.spaces.indices.contains($0) ? input.spaces[$0].historySource : nil })
        return Set(targets.keys.filter { allowed($0) && !linked.contains($0) })
    }

    mutating func limitToSelectedProfiles(in input: ImportPlan, selected: Set<Int>) {
        for folder in unrelatedProfiles(in: input, selected: selected) {
            targets[folder] = .skip
            searchSelections.removeValue(forKey: folder)
        }
    }
    var searchSelections: [String: SearchEngine] = [:]

    /// Profile aliases can resolve to the same destination. Never silently choose
    /// a winner or propagate a search choice to a different mapping.
    func searchAvailable(_ folder: String) -> Bool {
        guard let target = targets[folder], target != .skip else { return false }
        if case .existing = target { return targets.values.filter { $0 == target }.count == 1 }
        return true
    }

    /// Express each source outcome without keeping a raw URL, token, template,
    /// search term or provider name. Even a familiar keyword can be customized.
    enum SearchRead {
        case builtIn(SearchEngine, substituted: Bool)
        case unknown, missing, unreadable

        var engine: SearchEngine? {
            guard case .builtIn(let engine, _) = self else { return nil }
            return engine
        }
        var label: String {
            switch self {
            case .builtIn(let engine, let substituted): return engine.label + (substituted ? " keyword" : "")
            case .unknown: return "Unsupported provider"
            case .missing: return "No saved provider"
            case .unreadable: return "Could not read preferences"
            }
        }
        var replacesTemplate: Bool {
            if case .builtIn(_, true) = self { return true }
            return false
        }
    }

    static func searchRead(root: URL, folder: String) -> SearchRead {
        guard !folder.isEmpty, !folder.contains("/"), folder != ".", folder != ".." else { return .unreadable }
        let directory = root.appendingPathComponent(folder, isDirectory: true)
        let file = directory.appendingPathComponent("Preferences")
        guard (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return .unreadable }
        do {
            let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard info.isRegularFile == true, info.isSymbolicLink == false, let size = info.fileSize, size <= 16 * 1024 * 1024 else { return .unreadable }
            let data = try Data(contentsOf: file)
            guard let value = ProfileSearchEngine.engine(inPreferencesFile: data) else {
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .unreadable }
                return object[ProfileSearchEngine.preferenceKeys[0]] == nil ? .missing : .unknown
            }
            guard let stock = SearchEngine.allCases.first(where: { ChromiumSearchEngine($0).keyword.lowercased() == value.keyword.lowercased() }) else { return .unknown }
            return .builtIn(stock, substituted: ChromiumSearchEngine(stock).url != value.url)
        } catch CocoaError.fileReadNoSuchFile { return .missing }
        catch { return .unreadable }
    }

    static func stockSearch(root: URL, folder: String) -> SearchEngine? {
        searchRead(root: root, folder: folder).engine
    }

    static let deviceOnly: Set<String> = ["instantLinks", "fiveSecondPreviews", "chatGPTInCommandBar", "notifyMe"]

    func allowed(_ folder: String) -> Bool { targets[folder] != nil && targets[folder] != .skip }

    func extensionSources(_ id: String, _ profiles: [String: Bool]) -> Set<String> {
        Set(profiles.compactMap { folder, on in
            on && allowed(folder) && !(disabledExtensions[id]?.contains(folder) ?? false) ? folder : nil
        })
    }

    func route(_ key: String, _ original: ImportedLinkDestination, originalSpaces: [ImportedSpace], chosen: [ImportedSpace]) -> ImportedLinkDestination? {
        guard !excluded.contains(key) else { return nil }
        let destination = resolved[key] ?? original
        switch destination {
        case .unresolved: return nil
        case .mostRecentSpace, .littleWindow(spaceTitle: nil): return destination
        case .space(let name), .littleWindow(spaceTitle: .some(let name)):
            let matches: (ImportedSpace) -> Bool = { $0.title.caseInsensitiveCompare(name) == .orderedSame }
            guard originalSpaces.filter(matches).count == 1, chosen.contains(where: matches) else { return nil }
            return destination
        }
    }

    func filtered(_ input: ImportPlan, choices: PiImportChoices, spaces: Set<Int>, existing: [LinkRoute]) -> ImportPlan {
        let indexes = spaces.filter { input.spaces.indices.contains($0) && allowed(input.spaces[$0].historySource) }
        var result = choices.filter(input, spaces: indexes)
        if targets["Default"] == .skip { result.favorites = [] }
        var settings = result.settings
        settings.piSearch = choices.preferences ? searchSelections.filter { searchAvailable($0.key) } : [:]
        if excluded.contains("autoArchive") { settings.autoArchive = nil }
        if excluded.contains("showToolbar") { settings.showToolbar = nil }
        if excluded.contains("toolbarShowsFullURL") { settings.toolbarShowsFullURL = nil }
        if excluded.contains("sidebarWidth") { settings.sidebarWidth = nil }
        settings.habits.removeAll { excluded.contains($0.name) || Self.deviceOnly.contains($0.name) }
        var seen = Set(existing.map { [$0.match.rawValue, $0.text.lowercased()] })
        settings.linkRoutes = settings.linkRoutes.enumerated().compactMap { i, rule in
            guard !rule.text.isEmpty, seen.insert([rule.match.rawValue, rule.text.lowercased()]).inserted,
                  let target = route("route\(i)", rule.destination, originalSpaces: input.spaces, chosen: result.spaces) else { return nil }
            return ImportedLinkRoute(match: rule.match, text: rule.text, destination: target)
        }
        settings.defaultLinkDestination = settings.defaultLinkDestination.flatMap {
            route("default", $0, originalSpaces: input.spaces, chosen: result.spaces)
        }
        settings.siteProfiles = settings.siteProfiles.filter { allowed($0.folder) && !excluded.contains("site-" + $0.site) }
        result.settings = settings
        // Unattributed data must never silently cross a skipped profile boundary.
        if targets.values.contains(.skip) {
            let omitted = Set(input.spaces.filter { !allowed($0.historySource) }.map { $0.title.lowercased() })
            result.archive.removeAll { entry in
                if let profile = entry.piSourceProfile { return !allowed(profile) }
                guard let name = entry.spaceTitle else { return true }
                return omitted.contains(name.lowercased())
            }
            result.commandBarPicks = []
            result.favorites = []
        }
        return result
    }
}

/// A snapshot of skipped settings for the local review only. Never copy raw
/// preference values, provider templates, domain maps or secret-looking names.
struct PiPreferenceAudit {
    var unknown = 0
    var invalid = 0
    var unreadable = 0
    var conflicts = 0
    private(set) var details: [String] = []
    private(set) var hidden = 0

    var notices: [String] {
        let more = unknown + invalid + unreadable + conflicts - details.count - hidden
        var rows = details
        if hidden > 0 { rows.append("Private or unrecognized names hidden · \(hidden)") }
        if more > 0 { rows.append("Additional entries omitted from this list · \(more)") }
        return rows
    }

    private mutating func record(_ description: String) {
        if details.count < 150 { details.append(description) }
    }

    private static func displayName(_ key: String) -> Bool {
        guard key.utf8.count <= 64,
              key.range(of: "^[a-zA-Z][a-zA-Z0-9_]{0,63}\\z", options: .regularExpression) != nil,
              key.range(of: "secret|token|keychain|password|credential|session|cookie|account|auth|private|api_?key|identifier|[0-9]{5}|[a-f0-9]{16}",
                        options: [.regularExpression, .caseInsensitive]) == nil else { return false }
        return true
    }

    static func boolean(_ value: Any?) -> Bool? {
        guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }

    mutating func failed(_ label: String) {
        unreadable += 1
        record("\(label) · Could not read file. Count unknown.")
    }

    mutating func rejected(_ label: String) {
        invalid += 1
        record("\(label) · Unsupported value")
    }

    mutating func inspect(_ values: [String: Any], window: Bool = false) {
        let switches = Set(ArcHabitsImport.arcKeys + ["topBarURLEnabled", "toolbarShowFullURLsEnabledPreference"])
        for key in values.keys.sorted() {
            guard let item = values[key] else { continue }
            if window {
                if key == "sidebarWidth" { continue }
            } else if switches.contains(key) {
                if Self.boolean(item) == nil { rejected(key) }
                continue
            } else if key == "autoArchiveTimeThreshold" {
                if (item as? String).flatMap(AutoArchiveThreshold.init(rawValue:)) == nil { rejected("Auto-archive") }
                continue
            } else if key == "domainToProfilePreferences" {
                if !(item is [String: String]) { rejected("Site profiles") }
                continue
            }
            unknown += 1
            guard Self.displayName(key) else { hidden += 1; continue }
            let type: String
            if let on = Self.boolean(item) { type = on ? "On" : "Off" }
            else if item is NSNumber { type = "Number" }
            else if item is String { type = "Text" }
            else if item is [Any] { type = "List" }
            else if item is [String: Any] { type = "Group" }
            else if item is Date { type = "Date" }
            else if item is Data { type = "Data" }
            else { type = "Other" }
            record((window ? "Sidebar · " : "") + key + " · " + type)
        }
        if !window, let preferred = Self.boolean(values["shiftClickModalEntryPointEnabled"]),
           let inverted = Self.boolean(values["disableShiftClickToOpenLinksInModal"]), preferred == inverted {
            conflicts += 1
            record("Shift-click Peek · Conflicting switches. The direct switch takes priority.")
        }
    }

    /// Keep the export independent of all source strings, including key names.
    var counts: String {
        "\nUnsupported preference keys \(unknown)\nInvalid preference values \(invalid)\nConflicting switches \(conflicts)\nUnreadable preference files \(unreadable)" +
        (unreadable > 0 ? "\nSettings in unreadable files unknown" : "")
    }
}

struct PiArchiveReview {
    struct Key: Hashable {
        let url: String
        let date: Date
    }
    var kept: [ImportedArchiveEntry] = []
    var overflow: [ImportedArchiveEntry] = []
    var existing = 0

    init(_ incoming: [ImportedArchiveEntry], previous: [ArchivedItem]) {
        guard !incoming.isEmpty else { return }
        var prior = Set(previous.compactMap { item in item.item.tab.map { Key(url: $0.url, date: item.archivedAt) } })
        let capacity = max(0, ArchiveLimit.kept - previous.count)
        for row in incoming.sorted(by: { $0.archivedAt > $1.archivedAt }) {
            if !prior.insert(Key(url: row.url, date: row.archivedAt)).inserted { existing += 1 }
            else if kept.count < capacity { kept.append(row) }
            else { overflow.append(row) }
        }
    }

    func exported() throws -> Data {
        let rows = overflow.map { row -> [String: String] in
            ["title": row.customTitle ?? row.pageTitle, "url": row.url,
             "archivedAt": row.archivedAt.formatted(.iso8601.time(includingFractionalSeconds: true)),
             "reason": row.reason.rawValue, "space": row.spaceTitle ?? ""]
        }
        return try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
    }
}

struct ImportPlan {
    /// Kept only in memory to revalidate the selected local snapshot at commit.
    var piSourceFile: URL?
    var piSourceHash: Data?

    var piDestinations: [String: PiImportTarget] = [:]
    var piNames: [String: String] = [:]
    var piReviewedArchive = false
    var piPreferenceAudit = PiPreferenceAudit()
    var source: String
    var spaces: [ImportedSpace] = []
    /// Favorites that belong to no imported space; they go to the focused space.
    var favorites: [ImportedItem] = []
    var archive: [ImportedArchiveEntry] = []
    var settings = ImportedSettings()
    /// What the importer left out that belongs to no space it brings, listed after the import.
    var skipped: [ImportSkip] = []
    /// Archived tabs the importer left out, listed when the archive comes over.
    var archiveSkipped: [ImportSkip] = []
    /// Arc's ⌘T memory, what was picked for each text typed in its bar (#1726). No tile: like the typed addresses
    /// (#809), it comes with the import, and the log says how many.
    var commandBarPicks: [ImportedCommandBarPicks.Pick] = []

    var hasRouting: Bool {
        !settings.linkRoutes.isEmpty || !settings.siteProfiles.isEmpty || settings.defaultLinkDestination != nil
    }
    var hasPreferences: Bool {
        settings.autoArchive != nil || settings.sidebarWidth != nil || settings.showToolbar != nil ||
        settings.toolbarShowsFullURL != nil || !settings.habits.isEmpty || !settings.piSearch.isEmpty
    }

    var tabCount: Int {
        func count(_ items: [ImportedItem]) -> Int { items.reduce(0) { $0 + ($1.isFolder ? count($1.children) : 1) } }
        return spaces.reduce(count(favorites)) { $0 + count($1.favorites) + count($1.pinned) + count($1.today) }
    }
    var folderCount: Int {
        func count(_ items: [ImportedItem]) -> Int { items.reduce(0) { $0 + ($1.isFolder ? ($1.split == nil ? 1 : 0) + count($1.children) : 0) } }
        return spaces.reduce(count(favorites)) { $0 + count($1.favorites) + count($1.pinned) + count($1.today) }
    }

    /// The plan restricted to what the user picked.
    func selecting(spaces: Set<Int>, favorites: Bool) -> ImportPlan {
        var p = self
        p.spaces = spaces.sorted().compactMap { $0 < self.spaces.count ? self.spaces[$0] : nil }
        if !favorites {
            p.favorites = []
            // What was left out of the favorites of no space goes with them.
            p.skipped.removeAll { $0.kind == .favorites }
        }
        return p
    }

    /// What the import counts and lists, a tile each: the spaces' pinned and Today tabs, the
    /// favorites, the archive when it comes over, and the skips that go with them. Favorites of no
    /// space are a list of their own ("").
    func report(includeArchive: Bool) -> ImportReports {
        func urls(_ items: [ImportedItem]) -> [String] { items.flatMap { $0.isFolder ? urls($0.children) : [$0.url].compactMap { $0 } } }
        let lists = spaces.enumerated().map { i, sp in sp.favoritesList.map { "list " + $0 } ?? "space \(i)" }
        let favorites = urls(favorites).map { (list: "", url: $0) } + spaces.indices.flatMap { i in
            spaces[i].favorites.flatMap { item in urls([item]).map { (list: item.favoritesList.map { "list " + $0 } ?? lists[i], url: $0) } }
        }
        let skips = spaces.indices.flatMap { i in spaces[i].skipped.map { (list: $0.favoritesList.map { "list " + $0 } ?? lists[i], skip: $0) } }
            + (skipped + (includeArchive ? archiveSkipped : [])).map { (list: "", skip: $0) }
        return ImportReports(tabs: spaces.reduce(0) { $0 + $1.itemCount }, favorites: favorites, archive: includeArchive ? archive.count : 0, skipped: skips)
    }
}

extension ImportedSpace {
    var itemCount: Int {
        func count(_ items: [ImportedItem]) -> Int { items.reduce(0) { $0 + ($1.isFolder ? count($1.children) : 1) } }
        return count(pinned) + count(today)
    }
}

enum ImportError: LocalizedError {
    case notFound(String)
    case unreadableSpaces(String)
    case unreadableSpacesAndTabs(String)
    case unreadableSidebar(String)
    var errorDescription: String? {
        switch self {
        case .notFound(let s): return L10n.tr("\(s) data was not found on this Mac.")
        case .unreadableSpaces(let s): return L10n.tr("Could not read \(s)'s spaces.")
        case .unreadableSpacesAndTabs(let s): return L10n.tr("Could not read \(s)'s spaces and tabs.")
        case .unreadableSidebar(let s): return L10n.tr("Could not read \(s)'s sidebar.")
        }
    }
}

private func refDate(_ v: Any?) -> Date {
    if let d = v as? Double { return Date(timeIntervalSinceReferenceDate: d) }
    return Date()
}

/// Arc stores `[id, object, id, object…]` for ordered dictionaries.
private func pairs(_ list: Any?) -> [(String, [String: Any])] {
    guard let arr = list as? [Any] else { return [] }
    var out: [(String, [String: Any])] = []
    var i = 0
    while i + 1 < arr.count {
        if let id = arr[i] as? String, let obj = arr[i + 1] as? [String: Any] { out.append((id, obj)); i += 2 }
        else { i += 1 }
    }
    return out
}

/// Arc wraps an enum case's value as `{case: {_0: value}}`.
private func tagged<T>(_ value: Any?, _ key: String) -> T? {
    ((value as? [String: Any])?[key] as? [String: Any])?["_0"] as? T
}

// MARK: - Arc

enum ArcImporter {
    /// CRA_ARC_DIR points a test instance at a made-up profile (Tests/Fixtures/Arc).
    static let supportDir = ProcessInfo.processInfo.environment["CRA_ARC_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Arc", isDirectory: true)

    static var isAvailable: Bool { FileManager.default.fileExists(atPath: supportDir.appendingPathComponent("StorableSidebar.json").path) }

    /// Arc's Chromium profiles: Default and "Profile <n>", one per profile a space can be on.
    static var userData: URL { supportDir.appendingPathComponent("User Data", isDirectory: true) }

    /// Arc's View ▸ Show Toolbar (topBarURLEnabled, off by default); nil when Arc never stored it.
    static var showsToolbar: Bool? {
        storedSwitch("topBarURLEnabled")
    }

    /// Arc's "Show Full URL" on the toolbar address (off by default); nil when Arc never stored it.
    static var showsFullURL: Bool? {
        storedSwitch("toolbarShowFullURLsEnabledPreference")
    }

    /// One source read for all Arc settings. Under CRA_ARC_DIR no system
    /// defaults, including the archive threshold, may leak into the fixture.
    static func preferenceSnapshot() -> [String: Any]? {
        if ProcessInfo.processInfo.environment["CRA_ARC_DIR"] != nil {
            let file = supportDir.appendingPathComponent("company.thebrowser.Browser.plist")
            guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
            guard let metadata = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  metadata.isRegularFile == true, metadata.isSymbolicLink != true,
                  let size = metadata.fileSize, size <= 16 * 1024 * 1024,
                  let data = try? Data(contentsOf: file) else { return nil }
            return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        }
        return UserDefaults.standard.persistentDomain(forName: "company.thebrowser.Browser") ?? [:]
    }

    static var storedPreferences: [String: Any] { preferenceSnapshot() ?? [:] }

    private static func storedSwitch(_ key: String) -> Bool? {
        PiPreferenceAudit.boolean(storedPreferences[key])
    }

    static var siteProfileFolders: [String: String] {
        storedPreferences["domainToProfilePreferences"] as? [String: String] ?? [:]
    }

    static var habitPreferences: [String: Any] {
        let snapshot = storedPreferences
        return ArcHabitsImport.arcKeys.reduce(into: [:]) { out, key in out[key] = snapshot[key] }
    }

    private static func applyPreferences(to plan: inout ImportPlan, preview: PiArcPreview) {
        guard preview.preferences || preview.routing else { return }
        let windowFile = supportDir.appendingPathComponent("StorableWindows.json")
        if preview.preferences, FileManager.default.fileExists(atPath: windowFile.path) {
            if let info = try? windowFile.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
               info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize, size <= 64 * 1024 * 1024,
               let data = try? Data(contentsOf: windowFile),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let sidebar = root["sidebarViewPreferences"] as? [String: Any] {
                    plan.piPreferenceAudit.inspect(sidebar, window: true)
                    if let width = sidebar["sidebarWidth"] {
                        if PiPreferenceAudit.boolean(width) == nil, let points = width as? Double, points.isFinite, points > 0 {
                            plan.settings.sidebarWidth = points
                        } else { plan.piPreferenceAudit.rejected("Sidebar width") }
                    }
                } else if root["sidebarViewPreferences"] != nil { plan.piPreferenceAudit.rejected("Sidebar preferences") }
            } else { plan.piPreferenceAudit.failed("Window preferences") }
        }
        guard let prefs = preferenceSnapshot() else {
            plan.piPreferenceAudit.failed("Arc preferences")
            return
        }
        // Site destinations and behavior switches share one preferences file.
        // Only materialize the requested fields, including in the audit.
        let siteKey = "domainToProfilePreferences"
        if preview.routing {
            let sites = prefs[siteKey] as? [String: String] ?? [:]
            plan.settings.siteProfiles = sites.sorted { $0.key < $1.key }.map { ImportedSiteProfile(site: $0.key, folder: $0.value) }
        }
        plan.piPreferenceAudit.inspect(prefs.filter { $0.key == siteKey ? preview.routing : preview.preferences })
        guard preview.preferences else { return }
        plan.settings.autoArchive = (prefs["autoArchiveTimeThreshold"] as? String).flatMap(AutoArchiveThreshold.init(rawValue:))
        plan.settings.showToolbar = PiPreferenceAudit.boolean(prefs["topBarURLEnabled"])
        plan.settings.toolbarShowsFullURL = PiPreferenceAudit.boolean(prefs["toolbarShowFullURLsEnabledPreference"])
        plan.settings.habits = ArcHabitsImport.values(in: prefs)
    }

    /// The editor's pad for a space imported from Arc (#1330): the dots Arc's own editor shows, from its file; nil for
    /// a theme with its own pad, or when Arc isn't here or none of its spaces has these colours. Read when Edit Theme
    /// Color… opens, so a launch never reads Arc's file for it.
    static func pad(for theme: SpaceTheme) -> ThemePad? {
        guard theme.key == nil, !theme.solid,
              let data = try? Data(contentsOf: supportDir.appendingPathComponent("StorableSidebar.json")) else { return nil }
        return ArcThemeImport.pad(for: theme, inSidebar: data)
    }

    /// With `favicons` (a User Data folder, for an import), a tab Arc's caches have no icon for takes its
    /// host's from the Favicons databases there. Rebuild from Arc reads only the spaces and skips them.
    static func plan(favicons userData: URL? = nil, preview: PiArcPreview = .all) throws -> ImportPlan {
        let url = supportDir.appendingPathComponent("StorableSidebar.json")
        guard let data = try? Data(contentsOf: url) else { throw ImportError.notFound("Arc") }
        var plan = try plan(sidebar: data, preview: preview)
        plan.piSourceFile = url
        plan.piSourceHash = Data(SHA256.hash(data: data))
        for i in plan.spaces.indices {
            plan.spaces[i].piSourceID = "\(plan.piSourceHash!.base64EncodedString()).\(i)"
        }
        if preview.icons, let userData {
            if preview.profileFolders != nil {
                for profile in preview.profiles(in: userData) {
                    ImportFavicons.attach(to: &plan, folder: "cra-arc-favicons",
                                          from: PiChromiumPreview(profiles: [profile]).iconStores(), profile: profile.id)
                }
            } else {
                ImportFavicons.attach(to: &plan, folder: "cra-arc-favicons", from: ImportSource.Kind.arc.iconStores(dataDir: userData))
            }
        }
        return plan
    }

    /// Delay both optional file reads until the sidebar is valid and the preview
    /// allows them. A standalone sidebar never inherits local Arc data.
    static func plan(sidebar data: Data,
                     archive: @autoclosure () throws -> Data? = try? Data(contentsOf: supportDir.appendingPathComponent("StorableArchiveItems.json")),
                     ranking: @autoclosure () throws -> Data? = try? Data(contentsOf: supportDir.appendingPathComponent("StorableCommandBarAdditionalRanking.json")),
                     sidebarOnly: Bool = false, preview: PiArcPreview = .all) throws -> ImportPlan {
        let preview = sidebarOnly ? PiArcPreview() : preview
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sidebar = root["sidebar"] as? [String: Any],
              let containers = sidebar["containers"] as? [[String: Any]] else { throw ImportError.unreadableSidebar("Arc") }
        var plan = ImportPlan(source: "Arc")
        // ⌘T's picks (#1726), whatever the sidebar holds; a file that is missing or damaged brings none.
        if preview.ranking { plan.commandBarPicks = try ranking().map(ImportedCommandBarPicks.picks(fromArcRanking:)) ?? [] }
        // A file can hold an older spaces container ahead of the real one, one untitled space with an
        // empty Today (#749): take the one holding the most items, the first of equals.
        guard let main = containers.filter({ $0["spaces"] != nil })
            .max(by: { pairs($0["items"]).count < pairs($1["items"]).count }) else { return plan }
        // A damaged file can list an id twice: the later entry wins, as when Arc decodes it.
        let items = Dictionary(pairs(main["items"]), uniquingKeysWith: { _, later in later })
        var spaceTitleByID: [String: String] = [:]
        var iconSpaces = Set<String>()
        var readItemIcons = false
        func allowsIcons(_ value: Any?) -> Bool {
            preview.icons && preview.profileFolders?.contains(ImportProfileMap.arcProfileFolder(value) ?? "Default") != false
        }
        // What `convert` leaves out, taken by the list being converted.
        var refused: [ImportSkip] = []

        // A missing icon is intentional. Keep a warning only when a source icon
        // was supplied and Pi must substitute a different glyph or a default.
        func iconWarning(_ object: [String: Any], symbol: String?, fallback: String?) -> String? {
            guard let raw = (object["customInfo"] as? [String: Any])?["iconType"], !(raw is NSNull) else { return nil }
            let type = raw as? [String: Any]
            let name = type?["icon"] as? String
            if let fallback {
                let label = name ?? (type?["symbol"] as? String) ?? "unknown"
                return "Unmapped icon “\(label)” uses \(fallback)."
            }
            if let name, let symbol, name != symbol {
                return "Icon “\(name)” is approximated with “\(symbol)”."
            }
            return nil
        }

        func readIcon(of object: [String: Any]) -> SpaceIcon {
            let type = (object["customInfo"] as? [String: Any])?["iconType"] as? [String: Any]
            return ArcSpaceIcon.icon(type, symbolExists: { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil })
        }

        // A sidebar is a tree of IDs. A damaged backup can point back to an ancestor or
        // repeat entire branches. Visit each ID once per root and bound the call stack.
        var visited = Set<String>()
        var depth = 0
        var warnings: [String] = []
        func contents(of container: [String: Any], in section: String) -> [ImportedItem] {
            visited.removeAll(keepingCapacity: true)
            return children(container["childrenIds"] as? [String] ?? [], in: section)
        }
        func children(_ ids: [String], in parent: String) -> [ImportedItem] {
            var result: [ImportedItem] = []
            for (index, id) in ids.enumerated() {
                if let item = convert(id, at: parent + " › " + String(index + 1)) { result.append(item) }
            }
            return result
        }
        var ancestors = Set<String>()
        func damaged(_ what: String) -> ImportedItem? {
            refused.append(ImportSkip(title: what, url: "", reason: .unreadable, kind: .tabs))
            return nil
        }
        func convert(_ id: String, at path: String) -> ImportedItem? {
            guard depth < 32 else { return damaged("Folder nesting exceeds 32 levels") }
            guard !ancestors.contains(id) else { return damaged("Folder cycle") }
            guard visited.insert(id).inserted else { return damaged("Repeated item reference") }
            guard let it = items[id], let dataDict = it["data"] as? [String: Any] else {
                warnings.append(path + " · Missing " + (path.hasPrefix("Pinned") ? "pin or pane" : "item") + ". Skipped.")
                return damaged("Missing sidebar item")
            }
            ancestors.insert(id)
            defer { ancestors.remove(id) }
            depth += 1
            defer { depth -= 1 }
            let custom = it["title"] as? String
            let created = refDate(it["createdAt"])
            let childIDs = it["childrenIds"] as? [String] ?? []
            if let tab = dataDict["tab"] as? [String: Any] {
                return readPage(tab, id: id, path: path, custom: custom, created: created)
            }
            if let list = dataDict["list"] as? [String: Any] {
                let children = children(childIDs, in: path)
                return readFolder(list, path: path, custom: custom, created: created, children: children)
            }
            if dataDict["splitView"] != nil || dataDict["tabGroup"] != nil {
                var panes: [(id: String, item: ImportedItem)] = []
                for (index, cid) in childIDs.enumerated() {
                    if let item = convert(cid, at: path + " › Pane " + String(index + 1)) { panes.append((cid, item)) }
                }
                return readSplit(dataDict, childIDs: childIDs, path: path, custom: custom, created: created, panes: panes)
            }
            return nil
        }

        // Keep parsing work outside the recursive walk. An import can run on a
        // small background stack even for a deep but valid source tree.
        func readPage(_ tab: [String: Any], id: String, path: String, custom: String?, created: Date) -> ImportedItem? {
            guard let u = tab["savedURL"] as? String, ImportedAddress.keeps(u) else {
                if (tab["savedURL"] as? String ?? "").isEmpty {
                    warnings.append(path + " · Missing saved address. Skipped.")
                }
                ImportSkip.leftOut(tab["savedURL"] as? String, title: custom ?? tab["savedTitle"] as? String ?? "").map { refused.append($0) }
                return nil
            }
            if sidebarOnly {
                // A snapshot may have come from somewhere other than this Mac.
                guard let page = URLComponents(string: u),
                      let scheme = page.scheme?.lowercased(), ["https", "http"].contains(scheme),
                      let host = page.host, !host.isEmpty, page.user == nil, page.password == nil else {
                    refused.append(ImportSkip(title: custom ?? "", url: u, reason: .notAWebPage, kind: .tabs))
                    return nil
                }
            }
            var item = ImportedItem(customTitle: custom, pageTitle: tab["savedTitle"] as? String ?? "", url: u, createdAt: created,
                                    faviconPath: readItemIcons ? faviconFile(forItemID: id) : nil, liveItemURL: tagged(tab["liveItemID"], "url"))
            if let current = tab["currentURL"] as? String, current != u, !current.isEmpty {
                if let parts = URLComponents(string: current), let scheme = parts.scheme?.lowercased(),
                   ["http", "https"].contains(scheme), parts.host?.isEmpty == false,
                   parts.user == nil, parts.password == nil, !current.contains("\\") {
                    item.piCurrentURL = current
                } else {
                    refused.append(ImportSkip(title: "Current address omitted", url: "", reason: .notAWebPage, kind: .tabs))
                }
            }
            return item
        }

        func readFolder(_ list: [String: Any], path: String, custom: String?, created: Date, children: [ImportedItem]) -> ImportedItem {
            let iconType = (list["customInfo"] as? [String: Any])?["iconType"] as? [String: Any]
            let folderIcon = FolderIconPick.fromArcIconType(iconType, symbolExists: { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil })
            let mapped: String?
            if case .system(let name) = folderIcon { mapped = name } else { mapped = nil }
            let warning = iconWarning(list, symbol: mapped, fallback: folderIcon == nil ? "the default folder" : nil)
            if let live = list["automaticLiveFolderData"], !(live is NSNull), sidebarOnly || liveFolder(live) == nil {
                warnings.append(path + " · Live Folder becomes an offline folder. Available children are kept.")
            }
            return ImportedItem(customTitle: custom, pageTitle: custom ?? "Folder", url: nil, isFolder: true,
                                children: children, createdAt: created,
                                liveFolder: sidebarOnly ? nil : liveFolder(list["automaticLiveFolderData"]), folderIconPick: folderIcon, piIconWarning: warning)
        }

        func readSplit(_ dataDict: [String: Any], childIDs: [String], path: String, custom: String?, created: Date,
                       panes: [(id: String, item: ImportedItem)]) -> ImportedItem? {
            if panes.contains(where: { $0.item.isFolder }) {
                warnings.append(path + " · Nested split or folder. Recovered available children as a folder.")
                return ImportedItem(customTitle: custom ?? "Recovered split", isFolder: true,
                                    children: panes.map(\.item), createdAt: created)
            }
            if panes.count < 2 || panes.count != childIDs.count {
                let result = panes.isEmpty ? "Skipped." : (panes.count == 1 ? "Restored as one tab." : "Remaining panes stay together.")
                warnings.append(path + " · Split with \(panes.count) of \(childIDs.count) panes. " + result)
            }
            guard panes.count > 1 else { return panes.first?.item }
            var split = ImportedSplit(widthFactors: Array(repeating: nil, count: panes.count))
            if let sv = dataDict["splitView"] as? [String: Any] {
                split.icon = readIcon(of: sv)
                if sv["layoutOrientation"] as? String == "vertical" { split.orientation = .vertical }
                if let orientation = sv["layoutOrientation"] as? String, !["horizontal", "vertical"].contains(orientation) {
                    warnings.append(path + " · Unknown split direction. Using horizontal.")
                }
                let factors = sv["itemWidthFactors"] as? [Any] ?? []
                var invalid = factors.count % 2 == 1
                var i = 0
                while i + 1 < factors.count {
                    if let pid = factors[i] as? String, let f = (factors[i + 1] as? NSNumber)?.doubleValue,
                       f.isFinite, f > 0, let at = panes.firstIndex(where: { $0.id == pid }) { split.widthFactors[at] = f }
                    else { invalid = true }
                    i += 2
                }
                if invalid { warnings.append(path + " · Some pane widths could not be restored.") }
                split.focusIndex = (sv["focusItemID"] as? String).flatMap { f in panes.firstIndex { $0.id == f } }
                if sv["focusItemID"] is String && split.focusIndex == nil {
                    warnings.append(path + " · Focused pane unavailable. Using the default pane.")
                }
            }
            return ImportedItem(customTitle: custom, pageTitle: "Split View", url: nil, isFolder: true,
                                children: panes.map(\.item), createdAt: created, split: split)
        }

        // Each space is on a Chromium profile in User Data, named as Arc's space menu shows it.
        let profileNames = preview.needsProfiles ? ChromiumImporter.profileNames(userData: userData) : [:]

        // Favorites (topApps): one container per profile, shared by that profile's spaces.
        var favoritesByProfile: [(profile: NSDictionary, id: String, items: [ImportedItem])] = []
        var allFavorites: [ImportedItem] = [], favoritesSkipped: [String: [ImportSkip]] = [:]
        var favoriteWarnings: [String: [String]] = [:]
        for (id, it) in items {
            guard let d = it["data"] as? [String: Any], let c = d["itemContainer"] as? [String: Any],
                  let type = c["containerType"] as? [String: Any], let top = type["topApps"] as? [String: Any] else { continue }
            readItemIcons = allowsIcons(top["_0"])
            let favs = contents(of: it, in: "Favorites").map { var f = $0; f.favoritesList = id; return f }
            // A favorite left out goes with every space that shows its list, and is listed once.
            favoritesSkipped[id] = refused.map { var s = $0; s.kind = .favorites; s.favoritesList = id; return s }
            refused = []
            favoriteWarnings[id] = warnings
            warnings = []
            allFavorites += favs
            if let profile = top["_0"] as? NSDictionary { favoritesByProfile.append((profile, id, favs)) }
        }

        for (sid, space) in pairs(main["spaces"]) {
            let title = space["title"] as? String ?? "Space"
            spaceTitleByID[sid] = title
            readItemIcons = allowsIcons(space["profile"])
            if readItemIcons { iconSpaces.insert(sid) }
            // An emoji, an Icon-tab glyph as Cra's symbol in that slot, or no icon (a dot, #252).
            let icon = readIcon(of: space)
            var pinnedID: String?, todayID: String?
            if let ids = space["containerIDs"] as? [Any] {
                var i = 0
                while i + 1 < ids.count {
                    if let k = ids[i] as? String, let v = ids[i + 1] as? String {
                        if k == "pinned" { pinnedID = v } else if k == "unpinned" { todayID = v }
                    }
                    i += 2
                }
            }
            // Some sidebars have only the newer, tagged form for one or both roots. Keep a
            // working legacy reference when both exist, and ignore dangling container IDs.
            if let ids = space["newContainerIDs"] as? [Any] {
                for i in stride(from: 1, to: ids.count, by: 2) {
                    guard let tag = ids[i - 1] as? [String: Any], let id = ids[i] as? String, items[id] != nil else { continue }
                    if tag["pinned"] != nil, pinnedID.flatMap({ items[$0] }) == nil { pinnedID = id }
                    if tag["unpinned"] != nil, todayID.flatMap({ items[$0] }) == nil { todayID = id }
                }
            }
            // A space without a theme is Arc's default dark purple, close to Ink. Not the next
            // preset: that shifted every later space onto another colour (issue #30).
            let theme = ArcThemeImport.theme(from: space)
            var sp = ImportedSpace(title: title, emoji: icon.emoji, symbol: icon.symbol, theme: theme ?? SpaceTheme.presets[0])
            let info = space["customInfo"] as? [String: Any]
            let type = info?["iconType"] as? [String: Any]
            let validEmoji = (type?["emoji_v2"] as? String)?.isEmpty == false ||
                (type?["emoji"] as? Int).flatMap { UnicodeScalar($0) } != nil
            let fallback = icon.symbol == nil && !validEmoji ? (icon.emoji.isEmpty ? "the default dot" : icon.emoji) : nil
            if let warning = iconWarning(space, symbol: icon.symbol, fallback: fallback) {
                sp.piAppearanceWarnings.append("Space · " + warning)
            }
            if theme == nil {
                sp.piAppearanceWarnings.append(info?["windowTheme"] == nil
                    ? "The default Arc theme is approximated with Ink."
                    : "Unsupported theme. Pi will use Ink.")
            } else if let window = info?["windowTheme"] as? [String: Any],
                      let bg = window["background"] as? [String: Any],
                      bg["appearanceBased"] != nil, theme?.followsSystem == false {
                sp.piAppearanceWarnings.append("Only the \(theme?.appearance ?? "available") theme could be read. Both appearances will use it.")
            }
            let profile = space["profile"] as? NSDictionary
            let own = favoritesByProfile.first { $0.profile.isEqual(profile) }
            // Do not pool unrelated profile tiles into an unmatched Arc Space.
            sp.piAmbiguousFavorites = own == nil && favoritesByProfile.count > 1
            sp.favorites = own?.items ?? (sp.piAmbiguousFavorites ? [] : allFavorites)
            sp.piRecoveryWarnings = own.map { favoriteWarnings[$0.id] ?? [] } ??
                (sp.piAmbiguousFavorites ? ["Favorites · Profile could not be matched. Favorites left out."] :
                    favoriteWarnings.keys.sorted().flatMap { favoriteWarnings[$0] ?? [] })
            sp.skipped = own.map { favoritesSkipped[$0.id] ?? [] } ?? favoritesSkipped.keys.sorted().flatMap { favoritesSkipped[$0] ?? [] }
            sp.profile = ImportProfileMap.arcProfileFolder(space["profile"]).map { ImportedProfile(folder: $0, name: profileNames[$0] ?? $0) }
            if let p = pinnedID {
                if let c = items[p] { sp.pinned = contents(of: c, in: "Pinned") }
                else { warnings.append("Pinned · Missing list. Skipped."); _ = damaged("Missing Pinned list") }
            }
            if let t = todayID {
                if let c = items[t] { sp.today = contents(of: c, in: "Today") }
                else { warnings.append("Today · Missing list. Skipped."); _ = damaged("Missing Today list") }
            }
            sp.piRecoveryWarnings += warnings
            warnings = []
            sp.skipped += refused
            refused = []
            plan.spaces.append(sp)
        }

        // A standalone snapshot must not inherit anything from another installation.
        if sidebarOnly { return plan }

        // Archive
        if preview.archive, let adata = try archive(),
           let aroot = try? JSONSerialization.jsonObject(with: adata) as? [String: Any],
           let aitems = aroot["items"] as? [Any] {
            for case let e as [String: Any] in aitems {
                guard let si = e["sidebarItem"] as? [String: Any], let d = si["data"] as? [String: Any],
                      let tab = d["tab"] as? [String: Any] else { continue }
                guard let u = tab["savedURL"] as? String, ImportedAddress.keeps(u) else {
                    let title = si["title"] as? String ?? tab["savedTitle"] as? String ?? ""
                    ImportSkip.leftOut(tab["savedURL"] as? String, title: title, kind: .archive).map { plan.archiveSkipped.append($0) }
                    continue
                }
                let reason = (e["reason"] as? String) == "auto" ? ArchiveReason.auto : .manual
                var spaceTitle: String?
                var readArchiveIcon = preview.icons && preview.profileFolders == nil
                if let src = e["source"] as? [String: Any], let sp = src["space"] as? [String: Any], let id = sp["_0"] as? String {
                    spaceTitle = spaceTitleByID[id]
                    if preview.profileFolders != nil { readArchiveIcon = iconSpaces.contains(id) }
                }
                plan.archive.append(ImportedArchiveEntry(customTitle: si["title"] as? String, pageTitle: tab["savedTitle"] as? String ?? "",
                                                         url: u, archivedAt: refDate(e["archivedAt"]), reason: reason, spaceTitle: spaceTitle,
                                                         faviconPath: readArchiveIcon ? (si["id"] as? String).flatMap { faviconFile(forItemID: $0, in: "ArchiveItemsFaviconCache") } : nil))
            }
            plan.archive.sort { $0.archivedAt > $1.archivedAt }
            // As many as Cra's archive keeps (#614), as the Crest import takes; the older ones are listed as left out.
            if plan.archive.count > ArchiveLimit.kept {
                plan.archiveSkipped += plan.archive[ArchiveLimit.kept...].map {
                    ImportSkip(title: $0.customTitle ?? $0.pageTitle, url: $0.url, reason: .olderArchive(limit: ArchiveLimit.kept), kind: .archive)
                }
                plan.archive.removeLast(plan.archive.count - ArchiveLimit.kept)
            }
        }

        applyPreferences(to: &plan, preview: preview)
        if preview.routing, let ldata = try? Data(contentsOf: supportDir.appendingPathComponent("StorableLinkRouting.json")),
           let lroot = try? JSONSerialization.jsonObject(with: ldata) as? [String: Any] {
            plan.settings.defaultLinkDestination = linkDestination(lroot["defaultDestination"], spaceTitles: spaceTitleByID)
            plan.settings.linkRoutes = (lroot["rules"] as? [[String: Any]] ?? []).compactMap { linkRoute($0, spaceTitles: spaceTitleByID) }
        }
        return plan
    }

    /// Arc's `automaticLiveFolderData` for a GitHub folder: `dataSource {github: {}}`, `filter
    /// {github: {_0: {attributes, hiddenRepositories [{owner, name}]}}}`, `hiddenItems [{url: {_0}}]`.
    /// Its `lastFetch` stays behind, so the folder refreshes as soon as Cra runs (#215).
    static func liveFolder(_ value: Any?) -> LiveFolderData? {
        guard let data = value as? [String: Any], (data["dataSource"] as? [String: Any])?["github"] != nil else { return nil }
        var live = LiveFolderData()
        if let filter: [String: Any] = tagged(data["filter"], "github") {
            if let bits = filter["attributes"] as? Int { live.filter.attributes = GitHubLiveFilter.Attributes(rawValue: bits).intersection(.all) }
            live.filter.hiddenRepositories = (filter["hiddenRepositories"] as? [[String: Any]] ?? []).compactMap { r in
                guard let owner = r["owner"] as? String, let name = r["name"] as? String else { return nil }
                return "\(owner)/\(name)"
            }
        }
        live.hiddenItems = (data["hiddenItems"] as? [Any] ?? []).compactMap { tagged($0, "url") }
        return live
    }

    /// One Air Traffic Control rule: `sourceComponents[0].componentType.urlMatch` is
    /// `{_0: {contains: {}} | {matches: {}}, _1: text}`.
    private static func linkRoute(_ rule: [String: Any], spaceTitles: [String: String]) -> ImportedLinkRoute? {
        guard let dest = linkDestination(rule["destination"], spaceTitles: spaceTitles),
              let component = (rule["sourceComponents"] as? [[String: Any]])?.first,
              let type = component["componentType"] as? [String: Any],
              let urlMatch = type["urlMatch"] as? [String: Any],
              let text = urlMatch["_1"] as? String else { return nil }
        guard let match = urlMatch["_0"] as? [String: Any] else { return nil }
        let style: LinkMatchStyle
        if match["matches"] != nil { style = .equals }
        else if match["contains"] != nil { style = .contains }
        else if match["host"] != nil { style = .host }
        else { return nil }
        return ImportedLinkRoute(match: style, text: text, destination: dest)
    }

    /// `{littleArc: {_0: <profile>}}` or `{space: {_0: {mostRecent: {}}}}`; a specific
    /// space is recognised by its id anywhere inside either. Arc's editor never wrote a
    /// Little Arc with a space, but one written by hand loaded in that space's profile;
    /// Cra's Little Window route can name the space (#258).
    private static func linkDestination(_ value: Any?, spaceTitles: [String: String]) -> ImportedLinkDestination? {
        guard let d = value as? [String: Any] else { return nil }
        func title(_ v: Any) -> String? {
            if let s = v as? String { return spaceTitles[s] }
            if let o = v as? [String: Any] { return o.values.lazy.compactMap(title).first }
            if let a = v as? [Any] { return a.lazy.compactMap(title).first }
            return nil
        }
        func recent(_ data: Any) -> Bool {
            guard let object = data as? [String: Any] else { return false }
            return object["mostRecent"] != nil || object["_0"].map(recent) == true
        }
        if let little = d["littleArc"] {
            if let name = title(little) { return .littleWindow(spaceTitle: name) }
            return recent(little) ? .littleWindow(spaceTitle: nil) : .unresolved
        }
        guard let space = d["space"] else { return nil }
        if let name = title(space) { return .space(title: name) }
        return recent(space) ? .mostRecentSpace : .unresolved
    }

    /// Arc caches favicons as 32x32 PNGs named md5(item id): the sidebar's in SidebarItemsFaviconCache,
    /// archived tabs' in ArchiveItemsFaviconCache.
    static func faviconFile(forItemID id: String, in cache: String = "SidebarItemsFaviconCache") -> String? {
        let digest = Insecure.MD5.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        let path = supportDir.appendingPathComponent("\(cache)/\(digest)").path
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }
}

// MARK: - Dia

enum DiaImporter {
    /// CRA_DIA_DIR points a test instance at a made-up profile (Tests/Fixtures/Dia).
    static let supportDir = ProcessInfo.processInfo.environment["CRA_DIA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dia", isDirectory: true)
    static var userData: URL { supportDir.appendingPathComponent("User Data", isDirectory: true) }

    static var isAvailable: Bool {
        FileManager.default.fileExists(atPath: supportDir.appendingPathComponent("StorableProfileContainers.json").path) || hasEncryptedSidebar
    }

    /// Dia 1.55 and later: the sidebar is in encrypted tabs.db files, read with the Keychain secret.
    static var hasEncryptedSidebar: Bool { hasEncryptedSidebar(userData: userData) }
    static func hasEncryptedSidebar(userData: URL, preview: PiChromiumPreview? = nil) -> Bool {
        preview?.tabs != false && !DiaSidebar.databases(userData: userData, folders: preview?.folders).isEmpty
    }

    /// With the "Dia Safe Storage" secret the spaces come from Dia's sidebar database; without
    /// it (or from an older Dia) from the files Dia kept before 1.55, which no longer follow
    /// the sidebar: the open tabs as of then and the bookmarks bar. A secret that opens no
    /// sidebar database throws rather than fall back to those stale files. The sidebar database and
    /// favicons come from `userData`, the older files and the archive from `dir`.
    static func plan(secret: String? = nil, supportDir dir: URL = DiaImporter.supportDir, userData: URL = DiaImporter.userData,
                     preview: PiChromiumPreview? = nil) throws -> ImportPlan {
        guard preview != nil || isAvailable else { throw ImportError.notFound("Dia") }
        var plan = ImportPlan(source: "Dia")
        let current = hasEncryptedSidebar(userData: userData, preview: preview)
        if let secret, current {
            plan.spaces = DiaSidebar.spaces(userData: userData, rootKey: ChromiumCrypto.key(fromSecret: secret), folders: preview?.folders)
            if plan.spaces.isEmpty { throw ImportError.unreadableSpacesAndTabs("Dia") }
        }
        // A current sidebar waits for explicit unlock. Never open stale
        // containers as a temporary substitute in the scoped preview.
        if preview != nil || secret == nil || !current {
            addLegacySidebar(to: &plan, supportDir: dir, userData: userData, preview: preview,
                             readTabs: preview == nil || (!current && preview?.tabs == true))
        }
        if preview?.archive != false, mayReadLegacy(preview) {
            addArchive(to: &plan, supportDir: dir, preview: preview)
        }
        if let preview {
            if preview.icons {
                for profile in preview.profiles {
                    ImportFavicons.attach(to: &plan, folder: "cra-dia-favicons",
                                          from: PiChromiumPreview(profiles: [profile]).iconStores(), profile: profile.id)
                }
            }
        } else {
            ImportFavicons.attach(to: &plan, folder: "cra-dia-favicons", from: ImportSource.Kind.dia.iconStores(dataDir: userData))
        }
        return plan
    }

    /// Shared exports must be ordinary files inside the selected source.
    /// In particular, never follow an archive alias to a different profile.
    private static func legacyData(_ url: URL) -> Data? {
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink != true else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func mayReadLegacy(_ preview: PiChromiumPreview?) -> Bool {
        guard let preview else { return true }
        return !preview.profiles.isEmpty || preview.diaUnassigned
    }

    /// The shared file has to be opened as a unit. Check ownership before
    /// extracting a URL, title, skip notice or icon host. Owner hints never
    /// supply a path. Unknown, contradictory or malformed hints fail closed.
    private enum LegacyOwner: Hashable {
        case excluded, unassigned, selected(ChromiumProfile)

        var profile: ChromiumProfile? {
            if case .selected(let p) = self { return p }
            return nil
        }

        static func resolve(_ nodes: [[String: Any]], preview: PiChromiumPreview?) -> LegacyOwner {
            guard let preview else { return .unassigned }
            func identifier(_ value: Any) -> String? {
                if let name = value as? String { return name }
                guard let object = value as? [String: Any] else { return nil }
                let keys = ["_0", "folder", "directoryName", "profileDirectory", "id", "rawValue"]
                let values = keys.compactMap { object[$0] }
                guard values.count == 1 else { return nil }
                return identifier(values[0])
            }
            var owner: ChromiumProfile?
            for node in nodes {
                let id = node["id"] as? [String: Any] ?? [:]
                let kind = id["container"] as? [String: Any] ?? [:]
                let nested = [kind["window"], kind["favorites"]].compactMap { $0 as? [String: Any] }
                for object in [node, id, kind] + nested {
                    for (key, value) in object where key.lowercased().hasPrefix("profile") {
                        guard let folder = identifier(value), let p = preview.profiles.first(where: { $0.id == folder }),
                              owner == nil || owner == p else { return .excluded }
                        owner = p
                    }
                }
            }
            if let owner { return .selected(owner) }
            return preview.diaUnassigned ? .unassigned : .excluded
        }
    }

    private static func addLegacySidebar(to plan: inout ImportPlan, supportDir: URL, userData: URL,
                                         preview: PiChromiumPreview?, readTabs: Bool) {
        let readFavorites = preview?.diaLegacyFavorites ?? readTabs
        if (readTabs || readFavorites), mayReadLegacy(preview),
           let data = legacyData(supportDir.appendingPathComponent("StorableProfileContainers.json")),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let containers = root["containers"] as? [[String: Any]] {
            var groups: [LegacyOwner: ImportedSpace] = [:]
            var order: [LegacyOwner] = []
            for c in containers {
                let idInfo = c["id"] as? [String: Any]
                let kind = idInfo?["container"] as? [String: Any]
                let isFavorites = kind?["favorites"] != nil
                guard isFavorites ? readFavorites : readTabs else { continue }
                for tab in c["tabs"] as? [[String: Any]] ?? [] {
                    guard let contents = tab["contents"] as? [[String: Any]] else { continue }
                    for content in contents {
                        guard let variant = content["variant"] as? [String: Any], let web = variant["webContent"] as? [String: Any],
                              let w = web["_0"] as? [String: Any] else { continue }
                        let owner = LegacyOwner.resolve([c, tab, content, w], preview: preview)
                        guard owner != .excluded, let url = w["url"] as? String else { continue }
                        if groups[owner] == nil {
                            let profile = owner.profile.map { ImportedProfile(folder: $0.id, name: $0.name) }
                            let title = profile.map { "Dia · " + $0.name } ?? (preview == nil ? "Dia" : "Dia · Unassigned")
                            groups[owner] = ImportedSpace(title: title, emoji: "🌀", theme: nil, profile: profile)
                            order.append(owner)
                        }
                        guard ImportedAddress.keeps(url) else {
                            if let skip = ImportSkip.leftOut(url, title: w["title"] as? String ?? "", kind: isFavorites ? .favorites : .tabs) {
                                if isFavorites && owner == .unassigned { plan.skipped.append(skip) }
                                else { groups[owner]?.skipped.append(skip) }
                            }
                            continue
                        }
                        let item = ImportedItem(pageTitle: w["title"] as? String ?? "", url: url, createdAt: refDate(tab["creationDate"]))
                        if !isFavorites { groups[owner]?.today.append(item) }
                        else if owner == .unassigned { plan.favorites.append(item) }
                        else { groups[owner]?.favorites.append(item) }
                    }
                }
            }
            for owner in order {
                guard let space = groups[owner] else { continue }
                if space.today.isEmpty && space.favorites.isEmpty { plan.skipped += space.skipped }
                else { plan.spaces.append(space) }
            }
        }

        // Bookmarks: Dia keeps imported Arc spaces as folders on the bookmarks bar.
        guard preview?.bookmarks != false else { return }
        let profiles = preview?.profiles.map(\.id) ?? (try? FileManager.default.contentsOfDirectory(atPath: userData.path)) ?? []
        for prof in profiles where prof == "Default" || prof.hasPrefix("Profile ") {
            let start = preview == nil ? 0 : plan.spaces.count
            let favoriteStart = plan.favorites.count
            let profileDir = userData.appendingPathComponent(prof, isDirectory: true)
            guard !prof.contains("/"),
                  (try? profileDir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { continue }
            let bm = profileDir.appendingPathComponent("Bookmarks")
            guard let data = legacyData(bm), let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let roots = root["roots"] as? [String: Any], let bar = roots["bookmark_bar"] as? [String: Any] else { continue }
            // The tile a bookmark left out is listed on: favorites for the bar's own and its Favorites folder's.
            var kind = ImportKind.tabs, refused: [ImportSkip] = []
            func convert(_ node: [String: Any]) -> ImportedItem? {
                let name = node["name"] as? String ?? ""
                if node["type"] as? String == "url", let u = node["url"] as? String, ImportedAddress.keeps(u) {
                    return ImportedItem(customTitle: name.isEmpty ? nil : name, pageTitle: name, url: u)
                }
                if node["type"] as? String == "url" { ImportSkip.leftOut(node["url"] as? String, title: name, kind: kind).map { refused.append($0) } }
                if node["type"] as? String == "folder" {
                    let kids = (node["children"] as? [[String: Any]] ?? []).compactMap(convert)
                    return ImportedItem(customTitle: name, pageTitle: name, url: nil, isFolder: true, children: kids)
                }
                return nil
            }
            // A row goes with the space its bookmark's folder becomes, else with the plan.
            func file(_ skips: [ImportSkip], in space: String?) {
                if let i = space.flatMap({ t in plan.spaces[start...].firstIndex { $0.title == t } }) { plan.spaces[i].skipped += skips } else { plan.skipped += skips }
            }
            for child in bar["children"] as? [[String: Any]] ?? [] {
                kind = child["type"] as? String == "url" || (child["name"] as? String)?.lowercased() == "favorites" ? .favorites : .tabs
                refused = []
                guard let item = convert(child) else { file(refused, in: nil); continue }
                if item.isFolder {
                    if item.pageTitle.lowercased() == "favorites" { plan.favorites.append(contentsOf: item.children.filter { !$0.isFolder }) }
                    else if !item.children.isEmpty {
                        if let i = plan.spaces[start...].firstIndex(where: { $0.title == item.pageTitle }) { plan.spaces[i].pinned.append(contentsOf: item.children) }
                        else { plan.spaces.append(ImportedSpace(title: item.pageTitle, emoji: "📁", theme: nil, pinned: item.children)) }
                    }
                    file(refused, in: kind == .favorites || item.children.isEmpty ? nil : item.pageTitle)
                } else {
                    plan.favorites.append(item)
                    file(refused, in: nil)
                }
            }
            kind = .tabs
            refused = []
            if let other = roots["other"] as? [String: Any], let kids = (other["children"] as? [[String: Any]])?.compactMap(convert), !kids.isEmpty {
                plan.spaces.append(ImportedSpace(title: L10n.tr("Other Bookmarks"), emoji: "🔖", theme: nil, pinned: kids))
                file(refused, in: L10n.tr("Other Bookmarks"))
            } else {
                file(refused, in: nil)
            }
            if let profile = preview?.profiles.first(where: { $0.id == prof }) {
                // Bar favorites belong to this profile, never to the focused
                // Pi profile or another selected profile with the same name.
                if plan.favorites.count > favoriteStart {
                    let favorites = Array(plan.favorites[favoriteStart...])
                    plan.favorites.removeSubrange(favoriteStart...)
                    if let i = plan.spaces.firstIndex(where: { $0.profile?.folder == prof }) {
                        plan.spaces[i].favorites += favorites
                    } else {
                        plan.spaces.append(ImportedSpace(title: "Dia · " + profile.name, emoji: "🌀", theme: nil, favorites: favorites))
                    }
                }
                for i in start..<plan.spaces.count {
                    plan.spaces[i].historyFolder = profile.id
                    plan.spaces[i].profile = ImportedProfile(folder: profile.id, name: profile.name)
                }
            }
        }
    }

    private static func addArchive(to plan: inout ImportPlan, supportDir: URL, preview: PiChromiumPreview?) {
        // Auto-archive store (best effort; shape varies between Dia versions).
        if let data = legacyData(supportDir.appendingPathComponent("StorableAutoArchive.json")),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let containers = root["containers"] as? [[String: Any]] {
            for c in containers {
                for t in c["archivedTabs"] as? [[String: Any]] ?? [] {
                    let owner = LegacyOwner.resolve([c, t, t["tab"] as? [String: Any] ?? [:]], preview: preview)
                    guard owner != .excluded else { continue }
                    if let (url, title) = firstURL(in: t) {
                        plan.archive.append(ImportedArchiveEntry(customTitle: nil, pageTitle: title, url: url,
                                                                 archivedAt: refDate(t["archivedAt"] ?? t["archiveDate"] ?? t["date"]), reason: .auto,
                                                                 spaceTitle: owner.profile.map { "Dia · " + $0.name } ?? "Dia",
                                                                 piSourceProfile: owner.profile?.id))
                    } else if let (url, title) = anyURL(in: t), let skip = ImportSkip.notAWebPage(url, title: title, kind: .archive) {
                        plan.archiveSkipped.append(skip)
                    }
                }
            }
        }
    }

    private static func firstURL(in obj: Any) -> (String, String)? {
        if let d = obj as? [String: Any] {
            if let u = d["url"] as? String, u.hasPrefix("http") { return (u, d["title"] as? String ?? "") }
            for v in d.values { if let r = firstURL(in: v) { return r } }
        } else if let a = obj as? [Any] {
            for v in a { if let r = firstURL(in: v) { return r } }
        }
        return nil
    }

    /// The first address of any scheme, for an archived tab `firstURL` finds none in.
    private static func anyURL(in obj: Any) -> (String, String)? {
        if let d = obj as? [String: Any] {
            if let u = d["url"] as? String { return (u, d["title"] as? String ?? "") }
            return d.values.lazy.compactMap(anyURL).first
        }
        return (obj as? [Any])?.lazy.compactMap(anyURL).first
    }
}

// MARK: - Applying

extension SidebarStore {
    struct ImportResult {
        var spaces = 0; var tabs = 0; var folders = 0; var archived = 0; var spaceIDs: [UUID] = []
        /// The Cra profile each source profile of an imported space landed in.
        var profiles = ImportProfileMap()
        /// The source profiles of the imported spaces, each with the Cra profile its typed addresses go on (#809).
        var historySources: [ImportHistorySource] = []
        /// How much of the plan is in Cra, and what was left out, a tile each.
        var report = ImportReports(tabs: 0, favorites: [], archive: 0, skipped: [])
        /// How many of Cra's switches took Arc's value (#1726); none when they already had it.
        var habits = 0
    }

    /// Add a plan to the sidebar. Like Dia, every imported space is a new one (importing
    /// twice gives two of each), so people pick what to keep; a taken title gets a number
    /// ("JYSK 2"). Favorites on the current space skip URLs it already has. `replacing`
    /// spaces (a fresh install's empty one) are deleted afterwards and don't take titles.
    @discardableResult
    func apply(_ plan: ImportPlan, includeArchive: Bool, includeSettings: Bool, replacing: [UUID] = []) -> ImportResult {
        var result = ImportResult()
        // A tab or favorite Cra already has (an earlier import, the same address twice here) counts as copied.
        result.report = plan.report(includeArchive: includeArchive)

        // A pinned tab that has navigated still counts as present via its home URL.
        func existingURLs(under container: UUID) -> Set<String> {
            Set(tabs(under: container).flatMap { [$0.tab?.url, $0.tab?.savedURL].compactMap { $0 } })
        }

        // Each host's favicon first, for every item (also ones skipped as duplicates): what
        // suggestions and a tab imported with no icon show.
        func file(_ key: String) -> URL { AppPaths.favicons.appendingPathComponent(FaviconCache.fileName(key)) }
        func copyFavicon(_ src: String?, url: String?) {
            guard let src, let key = url.flatMap(FaviconKey.key(for:)) else { return }
            let dst = file(key)
            if !FileManager.default.fileExists(atPath: dst.path) {
                try? FileManager.default.copyItem(atPath: src, toPath: dst.path)
            }
        }
        func copyFavicons(_ items: [ImportedItem]) {
            for it in items {
                if it.isFolder { copyFavicons(it.children) } else { copyFavicon(it.faviconPath, url: it.url) }
            }
        }
        copyFavicons(plan.favorites)
        for sp in plan.spaces { copyFavicons(sp.favorites); copyFavicons(sp.pinned); copyFavicons(sp.today) }
        if includeArchive { for e in plan.archive { copyFavicon(e.faviconPath, url: e.url) } }

        // The icon the other browser had for this very tab, under the tab's own key (FaviconKey, #211).
        // Arc keeps one per sidebar item, so a Google Doc and a Sheet come with different ones; under
        // the host alone they all showed one icon, and that of whichever page there loaded last (#673).
        func ownIconKey(_ src: String?, url: String?, tabID: UUID) -> String? {
            guard let src, let site = url.flatMap(FaviconKey.key(for:)) else { return nil }
            let key = FaviconKey.key(site: site, tabID: tabID)
            let dst = file(key)
            return (try? FileManager.default.copyItem(atPath: src, toPath: dst.path)) != nil ? key : nil
        }

        func insert(_ items: [ImportedItem], into parent: UUID, skip: Set<String>, pinned: Bool, keepRepeats: Bool = false) {
            var seen = skip
            for it in items {
                if let live = it.liveFolder {
                    insertLiveFolder(it, live, into: parent, pinned: pinned)
                } else if let layout = it.split {
                    // Arc's split (#979): its panes as tabs, then one split of them in their place. Panes
                    // already here (an earlier import) stay where they are. Two panes in this
                    // import can deliberately show the same page, each with its own width and title.
                    var ids: [UUID: Int] = [:]
                    for (i, pane) in it.children.enumerated() {
                        guard let url = pane.url, !skip.contains(url) else { continue }
                        seen.insert(url)
                        ids[insertTab(pane, into: parent, pinned: pinned)] = i
                    }
                    let order = ids.sorted { $0.value < $1.value }.map(\.key)
                    guard order.count > 1, let split = createSplit(with: order, inPlace: true) else { continue }
                    if it.customTitle != nil { rename(split.id, to: it.customTitle) }
                    if var item = self.items[split.id], var data = item.split {
                        data.orientation = layout.orientation
                        data.icon = layout.icon
                        data.widthFactors = Dictionary(uniqueKeysWithValues: ids.compactMap { id, i in
                            layout.widthFactors.indices.contains(i) ? layout.widthFactors[i].map { (id, $0) } : nil
                        })
                        if let f = layout.focusIndex, let id = ids.first(where: { $0.value == f })?.key { data.focusTabID = id }
                        item.data = .split(data)
                        self.items[split.id] = item
                    }
                } else if it.isFolder {
                    let name = it.customTitle ?? it.pageTitle
                    // Re-importing must not duplicate folders: reuse one with the same name.
                    let folder: SidebarItem
                    if !keepRepeats, let existing = children(of: parent).first(where: { $0.isFolder && ($0.title ?? "") == name }) {
                        folder = existing
                    } else {
                        folder = createFolder(named: name, in: parent, open: false)
                        result.folders += 1
                    }
                    if let pick = it.folderIconPick, self.items[folder.id]?.folderIconPick == nil {
                        self.items[folder.id]?.folderIconPick = pick
                    }
                    insert(it.children, into: folder.id, skip: existingURLs(under: folder.id), pinned: pinned, keepRepeats: keepRepeats)
                } else if let url = it.url, !(keepRepeats ? skip : seen).contains(url) {
                    seen.insert(url)
                    insertTab(it, into: parent, pinned: pinned)
                }
            }
        }

        @discardableResult
        func insertTab(_ it: ImportedItem, into parent: UUID, pinned: Bool) -> UUID {
            var tab = SidebarItem.tab(it.url ?? "", title: it.pageTitle, parent: parent)
            tab.title = it.customTitle
            tab.createdAt = it.createdAt
            // An open tab was alive in the other browser: auto-archive counts from the import,
            // not from when the tab was made (Dia keeps tabs for weeks with auto-clean off).
            if var t = tab.tab {
                if let current = it.piCurrentURL { t.url = current }
                t.timeLastActiveAt = pinned ? it.createdAt : clock.now
                if self.items[parent]?.isLiveFolder == true { t.liveItemURL = it.liveItemURL }
                if let key = ownIconKey(it.faviconPath, url: it.url, tabID: tab.id) { t.faviconKey = key }
                tab.data = .tab(t)
            }
            insertItem(tab, into: parent, at: nil)
            result.tabs += 1
            return tab.id
        }

        // A space has one GitHub live folder: importing again fills the one it has.
        func insertLiveFolder(_ it: ImportedItem, _ live: LiveFolderData, into parent: UUID, pinned: Bool) {
            guard let sid = self.spaceID(ofItem: parent), !isIncognito(space: sid) else { return }
            let folder: SidebarItem
            if let existing = self.liveFolder(live.source, inSpace: sid) {
                folder = existing
            } else {
                folder = createFolder(named: it.customTitle ?? it.pageTitle, in: parent, open: false)
                self.items[folder.id]?.liveFolder = live
                result.folders += 1
            }
            // A child that stands for no live item stays out, a folder with every tab in it.
            func tabs(_ item: ImportedItem) -> [ImportedItem] { item.isFolder ? item.children.flatMap(tabs) : [item] }
            for tab in it.children.filter({ $0.liveItemURL == nil }).flatMap(tabs) {
                result.report[.tabs].copied -= 1
                if let url = tab.url { result.report[.tabs].skipped.append(ImportSkip(title: tab.customTitle ?? tab.pageTitle, url: url, reason: .notALiveItem)) }
            }
            insert(it.children.filter { $0.liveItemURL != nil }, into: folder.id, skip: existingURLs(under: folder.id), pinned: pinned)
        }

        let current = focusedSpace.favoritesContainerID
        insert(plan.favorites, into: current, skip: existingURLs(under: current), pinned: true)

        // Archive entries and link routes name spaces by title: point them at this import's spaces.
        var imported: [String: UUID] = [:]
        func spaceID(titled title: String) -> UUID? {
            imported[title.lowercased()] ?? orderedSpaces.first { $0.title.caseInsensitiveCompare(title) == .orderedSame }?.id
        }
        func freeTitle(_ title: String) -> String {
            let taken = Set(orderedSpaces.filter { !replacing.contains($0.id) }.map { $0.title.lowercased() })
            guard taken.contains(title.lowercased()) else { return title }
            var n = 2
            while taken.contains("\(title) \(n)".lowercased()) { n += 1 }
            return "\(title) \(n)"
        }

        for key in plan.piDestinations.keys.sorted() {
            switch plan.piDestinations[key] {
            case .create:
                let name = plan.piNames[key] ?? key
                result.profiles.folders[key] = createProfile(name: name).directoryName
            case .existing(let directory) where directory == "Default" || profiles.contains(where: { $0.directoryName == directory }):
                result.profiles.folders[key] = directory
            default: break
            }
        }
        for sp in plan.spaces {
            if !plan.piDestinations.isEmpty && result.profiles.folders[sp.historySource] == nil { continue }
            let space = createSpace(title: freeTitle(sp.title), emoji: sp.emoji, symbol: sp.symbol, theme: sp.theme, focus: false)
            if let mapped = result.profiles.folders[sp.historySource] {
                if let profile = profiles.first(where: { $0.directoryName == mapped }) { setProfile(profile.id, forSpace: space.id) }
            } else if let source = sp.profile {
                let folder = result.profiles.folders[source.folder] ?? importedProfile(named: source.name).directoryName
                result.profiles.folders[source.folder] = folder
                if let p = profiles.first(where: { $0.directoryName == folder }) { setProfile(p.id, forSpace: space.id) }
            } else {
                result.profiles.folders["Default"] = "Default"
            }
            let history = ImportHistorySource(folder: sp.historySource, profile: self.space(space.id)?.profileID)
            if !result.historySources.contains(history) { result.historySources.append(history) }
            result.spaces += 1
            result.spaceIDs.append(space.id)
            if imported[sp.title.lowercased()] == nil { imported[sp.title.lowercased()] = space.id }
            // With shared favorites (#154) the profile picks which list the space shows.
            let favorites = self.space(space.id)?.favoritesContainerID ?? space.favoritesContainerID
            insert(sp.favorites, into: favorites, skip: existingURLs(under: favorites), pinned: true)
            // New, reviewed Spaces own their tabs. Two distinct records may
            // deliberately show the same page. Shared Favorites still deduplicate.
            let keepRepeats = plan.piSourceFile != nil || plan.piReviewedArchive
            insert(sp.pinned, into: space.pinnedContainerID, skip: existingURLs(under: space.pinnedContainerID), pinned: true, keepRepeats: keepRepeats)
            insert(sp.today, into: space.todayContainerID, skip: existingURLs(under: space.todayContainerID), pinned: false, keepRepeats: keepRepeats)
        }
        for id in replacing { deleteSpace(id) }

        if includeArchive {
            let known = Set(archive.compactMap { $0.item.tab?.url })
            var entries: [ArchivedItem] = []
            for e in plan.archive where plan.piReviewedArchive || !known.contains(e.url) {
                var item = SidebarItem.tab(e.url, title: e.pageTitle, parent: nil)
                item.title = e.customTitle
                if var t = item.tab, let key = ownIconKey(e.faviconPath, url: e.url, tabID: item.id) {
                    t.faviconKey = key
                    item.data = .tab(t)
                }
                let sid = e.spaceTitle.flatMap(spaceID(titled:))
                entries.append(ArchivedItem(archivedAt: e.archivedAt, reason: e.reason, sourceSpaceID: sid, wasPinned: false, item: item))
            }
            appendArchived(contentsOf: entries)
            result.archived += entries.count
        }

        if includeSettings {
            if let a = plan.settings.autoArchive { settings.autoArchive = a }
            if let w = plan.settings.sidebarWidth { prefs.sidebarWidth = SidebarWidth.clamped(w) }
            if let t = plan.settings.showToolbar { settings.showToolbar = t }
            if let f = plan.settings.toolbarShowsFullURL { settings.toolbarShowsFullURL = f }
            // Arc's switches (#1726), on a copy: setting `settings` saves it and runs its hooks, so only when one changed.
            var switches = settings
            result.habits = ArcHabitsImport.applyLocal(plan.settings.habits, to: &switches)
            if result.habits > 0 {
                settings = switches
                CraLog.note("import: \(result.habits) of Arc's switches")
            }
            // Air Traffic Control, pointed at the spaces of the same name.
            func destination(_ d: ImportedLinkDestination) -> LinkDestination? {
                switch d {
                case .unresolved: return nil
                case .mostRecentSpace: return .mostRecentSpace
                case .littleWindow(nil): return .littleWindow(space: nil)
                case .space(let title), .littleWindow(.some(let title)):
                    guard plan.spaces.filter({ $0.title.caseInsensitiveCompare(title) == .orderedSame }).count == 1,
                          let id = imported[title.lowercased()] else { return nil }
                    if case .space = d { return .space(id) }
                    return .littleWindow(space: id)
                }
            }
            if let d = plan.settings.defaultLinkDestination, let target = destination(d) { settings.defaultLinkDestination = target }
            for r in plan.settings.linkRoutes where !settings.linkRoutes.contains(where: { $0.match == r.match && $0.text == r.text }) {
                if let target = destination(r.destination) { settings.linkRoutes.append(LinkRoute(match: r.match, text: r.text, destination: target)) }
            }
            // Little Arc's profile per site, on the Cra profile its folder became; a folder no imported
            // space is on has no Cra profile, and its sites follow the window used last.
            func profile(folder: String) -> RememberedProfile? {
                if result.profiles.folders[folder] == "Default" || (plan.piDestinations.isEmpty && folder == "Default") { return RememberedProfile(id: nil) }
                return result.profiles.folders[folder].flatMap { dir in profiles.first { $0.directoryName == dir } }.map { RememberedProfile(id: $0.id) }
            }
            prefs.siteProfiles.adopt(Dictionary(plan.settings.siteProfiles.compactMap { pick in profile(folder: pick.folder).map { (pick.site, $0) } },
                                                uniquingKeysWith: { a, _ in a }))
        }
        // Arc's ⌘T memory (#1726) joins what Cra's bar learned; importing again adds nothing.
        let picks = adoptCommandBarPicks(plan.commandBarPicks)
        if picks > 0 { CraLog.note("import: \(picks) command bar picks") }
        touchAfterImport()
        return result
    }

    /// After an import (#809): what was typed in the source browser's profiles (Chromium History's typed
    /// counts, Firefox's and Zen's typed visits, #1341) goes into history.json on the Cra profiles their
    /// spaces landed on, so ⌘T completes a site's name as it did there; the pages visited there last go with them,
    /// without a typed count, so ⌘T's history rows know them as the other browser's did (ImportedVisitHistory, #1761).
    /// The Histories are read off the main thread; `done` hears how many entries changed.
    func importTypedHistory(userData: URL, sources: [ImportHistorySource], kind: ImportSource.Kind = .chromium,
                            done: (@MainActor (Int) -> Void)? = nil) {
        // A folder name read from the other browser's files is only ever one folder under `userData`.
        let sources = sources.filter { !$0.folder.isEmpty && !$0.folder.contains("/") && $0.folder != "." && $0.folder != ".." }
        guard !sources.isEmpty else { done?(0); return }
        Self.wholeHistory.copying += 1
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let rows = sources.map { (source: $0, rows: kind.history(dataDir: userData, folder: $0.folder)) }
            defer {
                // Then the whole history, for the profiles' Chromium history (#1726): after `done`, so nothing about the
                // import waits for it, a file per source profile that the engine takes in on its history thread.
                let folder = AppPaths.file(WholeHistoryImport.folder)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var copied = 0
                for source in sources {
                    let job = WholeHistoryImport.Job(profile: source.profile)
                    if kind.copyWholeHistory(dataDir: userData, folder: source.folder, to: folder.appendingPathComponent(job.fileName)) { copied += 1 }
                }
                // A history the browser keeps of its own (Yab's, #2108) goes to the first space's profile.
                if let first = sources.first {
                    let job = WholeHistoryImport.Job(profile: first.profile)
                    if kind.copyOwnHistory(dataDir: userData, to: folder.appendingPathComponent(job.fileName)) { copied += 1 }
                }
                // Done copying before the engine is handed a file, in the same block: a launch's clean-up between the two
                // took the next half-written copy for one still being written and left it.
                DispatchQueue.main.async { [weak self] in
                    Self.wholeHistory.copying -= 1
                    if copied > 0 { self?.takeWholeHistory() }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                // Merged into Cra's own history, so that is read first.
                self.waitForSecondaryLoad()
                var changed = 0, visited = 0
                for (source, rows) in rows {
                    let entries = ImportedTypedHistory.merging(rows.typed, into: self.history, profile: source.profile)
                    self.adoptHistory(entries)
                    changed += entries.count
                    // After the typed ones, so a page both typed and visited keeps its typed count.
                    let pages = ImportedVisitHistory.merging(rows.visited, into: self.history, profile: source.profile)
                    self.adoptHistory(pages)
                    visited += pages.count
                }
                if changed > 0 { CraLog.note("import: \(changed) typed addresses into history") }
                if visited > 0 { CraLog.note("import: \(visited) visited pages into history") }
                changed += visited
                done?(changed)
            }
        }
    }

    /// Discover interrupted jobs even when the engine is not available yet.
    /// The chooser can show them before the automatic launch retry.
    func refreshBrowserHistoryQueue(atLaunch: Bool = false) {
        let handoff = Self.wholeHistory
        let fm = FileManager.default
        let folder = AppPaths.file(WholeHistoryImport.folder)
        var names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        // A callback certifies that Chromium accepted the rows. Its SQLite
        // transaction can still roll back on a crash. Recover only files from
        // an earlier process, never requeue this session’s acknowledgements.
        for name in names {
            guard let job = WholeHistoryHandoff.uncommittedJob(name), !handoff.accepted.contains(job) else { continue }
            do {
                try fm.moveItem(at: folder.appendingPathComponent(name), to: folder.appendingPathComponent(job.fileName))
                names.append(job.fileName)
            } catch { CraLog.note("import: could not recover an interrupted history handoff") }
        }
        if atLaunch {
            handoff.deferred.removeAll()
            if handoff.copying == 0 {
                for name in names where name.hasSuffix(".part") { try? fm.removeItem(at: folder.appendingPathComponent(name)) }
            }
        }
        let jobs = WholeHistoryImport.jobs(fileNames: names, knownProfiles: Set(profiles.map(\.id)))
        for name in jobs.drop where name != handoff.active?.fileName {
            try? fm.removeItem(at: folder.appendingPathComponent(name))
            handoff.reviewedJobs.removeValue(forKey: name)?(-1)
        }
        var revoked = false
        let waiting = jobs.run.filter { job in
            guard let rules = handoff.erasures[job] else { return true }
            let file = folder.appendingPathComponent(job.fileName)
            let delivering = job == handoff.active && handoff.delivery != nil
            let keep = delivering ? PiHistoryErasure.scrubActive(file, rules: rules)
                : job != handoff.active && rules.allSatisfy({ $0.keep(file) })
            if keep {
                handoff.erasures[job] = nil
                return true
            }
            if delivering {
                handoff.revokeDelivery()
                revoked = true
            }
            do { try fm.removeItem(at: file) }
            catch {
                handoff.deferred.insert(job)
                CraLog.note("import: could not remove a pending history file after deletion")
                return true
            }
            handoff.erasures[job] = nil
            handoff.deferred.remove(job)
            handoff.partial[job] = nil
            if job == handoff.active { handoff.retired = job; return true }
            handoff.reviewedJobs.removeValue(forKey: job.fileName)?(delivering ? WholeHistoryHandoff.revoked : WholeHistoryHandoff.stopped)
            return false
        }
        if handoff.queue != waiting { handoff.queue = waiting }
        if revoked { DispatchQueue.main.async { [weak self] in self?.takeWholeHistory() } }
    }

    /// Revoke this file and all its remaining batches. An engine statement
    /// already reading the file may finish. Never delete URLs by coincidence.
    @discardableResult
    func stopBrowserHistory(_ job: WholeHistoryImport.Job) -> Bool {
        let handoff = Self.wholeHistory
        guard handoff.canStop(job) else { return false }
        let file = AppPaths.file(WholeHistoryImport.folder).appendingPathComponent(job.fileName)
        do { try FileManager.default.removeItem(at: file) } catch { return false }
        let delivering = job == handoff.active
        if delivering { handoff.revokeDelivery() }
        let started = delivering || handoff.partial[job] != nil
        handoff.partial[job] = nil
        handoff.erasures[job] = nil
        handoff.deferred.remove(job)
        handoff.queue.removeAll { $0 == job }
        handoff.reviewedJobs.removeValue(forKey: job.fileName)?(started ? WholeHistoryHandoff.revoked : WholeHistoryHandoff.stopped)
        if delivering { takeWholeHistory() }
        return true
    }

    /// Retry this file only. A second delayed profile stays deferred until its
    /// own retry or the next launch.
    func retryBrowserHistory(_ job: WholeHistoryImport.Job) {
        let handoff = Self.wholeHistory
        guard !handoff.taking, handoff.queue.contains(job), handoff.engine != nil else { return }
        handoff.deferred.remove(job)
        takeWholeHistory(preferred: job)
    }

    func takeWholeHistory(atLaunch: Bool = false, preferred: WholeHistoryImport.Job? = nil) {
        let handoff = Self.wholeHistory
        refreshBrowserHistoryQueue(atLaunch: atLaunch)
        guard !handoff.taking, let engine = handoff.engine,
              let job = handoff.queue.first(where: { !handoff.deferred.contains($0) && (preferred == nil || preferred == $0) }) else { return }
        handoff.active = job
        let token = UUID()
        handoff.attempt = token
        let file = AppPaths.file(WholeHistoryImport.folder).appendingPathComponent(job.fileName)
        engine(file, WholeHistoryImport.engineQuery, profilePath(profile: job.profile)) { [weak self] answer in
            guard handoff.attempt == token else { return }
            // A retry can add zero rows because the first attempt has them in
            // Chromium's still-uncommitted transaction. Retain the recovery
            // file until shutdown in that case too.
            let prior = handoff.partial[job] ?? 0
            let added = answer >= 0 ? prior + answer : answer
            let confirmed = prior + (handoff.delivery?.added ?? 0)
            handoff.delivery = nil
            handoff.attempt = nil
            handoff.active = nil
            guard let self else { return }
            if handoff.retired == job {
                handoff.retired = nil
                handoff.reviewedJobs.removeValue(forKey: job.fileName)?(added >= 0 ? added : -1)
            } else if !WholeHistoryImport.finished(engineAnswer: added) || (added < 0 && confirmed > 0) {
                // A failed handoff must not block other profiles or immediately
                // resubmit this job in a tight loop.
                if confirmed > 0 { handoff.partial[job] = confirmed }
                handoff.deferred.insert(job)
                CraLog.note("import: whole history deferred for retry or next launch")
            } else {
                handoff.partial[job] = nil
                do {
                    if added > 0 { try handoff.accept(job, file: file) }
                    else { try FileManager.default.removeItem(at: file) }
                } catch { handoff.deferred.insert(job) }
                handoff.reviewedJobs.removeValue(forKey: job.fileName)?(added)
                CraLog.note(added >= 0 ? "import: \(added) pages into the profile's Chromium history" : "import: a whole history the engine couldn't read")
            }
            self.takeWholeHistory()
        }
    }

    /// What hands whole-history files to the engine, held here and not in the store's @Observable body.
    static let wholeHistory = WholeHistoryHandoff()

    /// The Cra profile a source profile becomes: one already there of the same name is reused, so
    /// importing again (or rebuilding from Arc) doesn't add "Work" twice.
    func piHistoryProfile(named name: String) -> UUID { importedProfile(named: name).id }

    private func importedProfile(named name: String) -> BrowserProfile {
        profiles.first { $0.name == name } ?? createProfile(name: name)
    }

    // MARK: Rebuild from Arc (GitHub #131)

    /// Spaces an import from before Cra kept Arc's profiles left on Default, that Arc has on a
    /// profile of their own (matched by name).
    func arcProfileMoves(_ plan: ImportPlan) -> [ArcProfileRebuild.Move] {
        let cra = orderedSpaces.map { ArcProfileRebuild.CraSpace(id: $0.id, title: $0.title, movable: $0.profileID == nil && !isIncognito(space: $0.id)) }
        let arc = plan.spaces.map { ArcProfileRebuild.ArcSpace(title: $0.title, folder: $0.profile?.folder, name: $0.profile?.name ?? "Default") }
        return ArcProfileRebuild.moves(cra: cra, arc: arc)
    }

    /// Puts each space on the Cra profile its Arc profile becomes; what Arc's profiles map to.
    @discardableResult
    func applyArcProfileMoves(_ moves: [ArcProfileRebuild.Move]) -> ImportProfileMap {
        var map = ImportProfileMap(folders: ["Default": "Default"])
        for m in moves where spaces[m.spaceID] != nil {
            let profile = map.folders[m.folder].flatMap { f in profiles.first { $0.directoryName == f } } ?? importedProfile(named: m.profileName)
            map.folders[m.folder] = profile.directoryName
            setProfile(profile.id, forSpace: m.spaceID)
        }
        return map
    }
}

/// The engine's side of WholeHistoryImport (#1726), for SidebarStore.takeWholeHistory.
@MainActor @Observable
final class WholeHistoryHandoff {
    /// Imports a whole-history file into a profile's Chromium history (CraEngineRuntime.importHistory): the file, the
    /// query to read it with, the profile's path, and what the engine answers. Set by the app; the store tests stand in.
    typealias Engine = (_ file: URL, _ query: String, _ profilePath: String?, _ done: @escaping @MainActor (Int) -> Void) -> Void
    var engine: Engine?
    var delivery: PiHistoryDelivery?
    var partial: [WholeHistoryImport.Job: Int] = [:]
    /// Local result distinct from the engine's success and failure codes.
    static let stopped = -3
    static let revoked = -4
    var queue: [WholeHistoryImport.Job] = []
    var deferred = Set<WholeHistoryImport.Job>()
    var active: WholeHistoryImport.Job?
    /// The original spool file, renamed rather than copied. On a clean exit
    /// ChromeMain closes History before the shell retires these acknowledgements.
    var accepted = Set<WholeHistoryImport.Job>()
    static func uncommittedJob(_ name: String) -> WholeHistoryImport.Job? {
        let suffix = ".uncommitted"
        guard name.hasSuffix(suffix) else { return nil }
        return WholeHistoryImport.Job(fileName: String(name.dropLast(suffix.count)))
    }
    func acceptedFile(_ job: WholeHistoryImport.Job) -> URL {
        AppPaths.file(WholeHistoryImport.folder).appendingPathComponent(job.fileName).appendingPathExtension("uncommitted")
    }
    func accept(_ job: WholeHistoryImport.Job, file: URL) throws {
        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try fm.moveItem(at: file, to: acceptedFile(job))
        accepted.insert(job)
    }
    func discardAccepted(_ job: WholeHistoryImport.Job) {
        let file = acceptedFile(job)
        if unlink(file.path) == 0 || errno == ENOENT { accepted.remove(job) }
        else { CraLog.note("import: could not retire a delivered history file") }
    }
    func didShutDownEngine() {
        // A partial job stays in its original file. Recovery starts at the
        // newest page and Chromium skips URLs that have already committed.
        if delivery != nil { revokeDelivery() }
        partial.removeAll()
        for job in accepted { discardAccepted(job) }
    }
    var retired: WholeHistoryImport.Job?
    var erasures: [WholeHistoryImport.Job: [PiHistoryErasure]] = [:]
    var attempt: UUID?
    var taking: Bool { active != nil }
    var reviewedJobs: [String: @MainActor (Int) -> Void] = [:]
    /// Imports still writing their copies.
    var copying = 0
}
