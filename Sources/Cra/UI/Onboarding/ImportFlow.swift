import AppKit
import Observation
import SwiftUI

// The onboarding and import flow, after Dia 1.54's Onboarding module (see
// docs/arc-reverse-engineering.md, "Dia import onboarding" and "Dia onboarding
// steps"). First launch runs Dia's order: cover page, default browser, privacy,
// import (browser → Safari export / unlock passwords → spaces → extensions →
// progress → passwords result), pinned tabs, personalization, outro. Import
// from the menu runs only the import part.

enum ImportStep: Int, Comparable {
    case cover, defaultBrowser, privacy
    case source, safariExport, passwordsFile, unlock, spaces, extensions, progress, credentialsResult
    case pinnedTabs, personalization, outro
    static func < (a: ImportStep, b: ImportStep) -> Bool { a.rawValue < b.rawValue }
}

/// One tile on the progress step (Dia's CategoryItemView).
struct ImportCategory: Identifiable {
    enum State { case waiting, working, done, failed }
    let id: String
    let title: String
    let symbol: String
    var detail: String
    var state: State = .waiting
    /// The tile's count of what came over; its skipped items open from the tile.
    var report: ImportReport?
}

extension ImportPlan {
    var isEmpty: Bool { spaces.isEmpty && favorites.isEmpty && archive.isEmpty }
}

/// What the app does once the flow ends: focus the first imported space and,
/// when extensions or passwords and cookies came in, relaunch so Chromium
/// loads them.
struct ImportOutcome {
    var focusSpaceID: UUID?
    var extensionsImported = 0
    var credentialsStaged = false
    var skipped = false
    var needsRelaunch: Bool { extensionsImported > 0 || credentialsStaged }
}

/// A site offered on the pinned tabs step (Dia's PinnedTabButton).
struct PinCandidate: Identifiable, Hashable {
    var id: String { host }
    let host: String
    let name: String
    let url: String
}

@MainActor
@Observable
final class ImportFlowModel {
    /// Browsers with something to bring over; only these can be picked.
    let sources = ImportSource.allCases.filter(\.isAvailable)

    var step: ImportStep

    /// Direction of the last step change, for the slide transition.
    var forward = true

    private(set) var source: ImportSource?
    private(set) var arcPreview = PiArcPreview()

    private(set) var plan: ImportPlan?

    private(set) var loadError: String?

    /// Reads the picked browser's plan; a later pick drops an earlier one's.
    private let planLoader = ImportPlanLoader()

    /// macOS won't let Cra read the picked browser's folder until Cra has Full Disk Access.
    private(set) var needsFullDiskAccess = false

    var selectedSpaces: Set<Int> = []

    // A previous file can finish after a switch, including A → B → A.
    // Invalidate the completion even if the new selection has the same source ID.
    private var sourceRequest = UUID()

    var choices = PiImportChoices()
    private var reviewedRevision: Data?
    var reviewing = false {
        didSet {
            if reviewing && !oldValue {
                reviewedRevision = PiSidebarHistory.revision(in: store)
                prepareHistory()
            } else if !reviewing {
                historyRequest = UUID()
                reviewingHistory = false
                historyBatches.removeAll()
                historySummaries.removeAll()
            }
        }
    }
    var keepPasswords = true
    var keepSignIns = true

    var review = PiImportReview()
    var detailedReview = false
    var installPins = false
    var profileNameMap: [String: String] = [:]
    var extensionInfo: [String: PiExtensionDetails] = [:]
    private var reviewedPins: [String: [String]] = [:]
    var installedByImport: Set<String> = []
    private var extensionBatch = UUID()
    private(set) var extensionImports: [ExtensionStore.ImportBatch] = []
    private(set) var extensionRecoveryMessage: String?
    private(set) var recoveringExtensions = false

    func refreshExtensionImports() {
        do { extensionImports = try ExtensionStore.importBatches() }
        catch { extensionRecoveryMessage = "Pi couldn’t read extension undo records. Packages were left in place." }
    }

    func recoverExtensions(_ batch: UUID, forget: Bool) async {
        guard !recoveringExtensions else { return }
        recoveringExtensions = true
        defer { recoveringExtensions = false; refreshExtensionImports() }
        do {
            if forget {
                try ExtensionStore.forgetImport(batch)
                extensionRecoveryMessage = "Forgot this undo record. Installed extensions are unchanged."
            } else {
                let result = try await ExtensionStore.shared.undoImport(batch)
                extensionRecoveryMessage = "Removed \(result.removed). Kept \(result.kept) changed or missing copies."
                    + (result.failed > 0 ? " Couldn’t finish \(result.failed). Try undo again." : "")
                    + (result.removed > 0 ? " Restart Pi to unload extensions." : "")
            }
        } catch { extensionRecoveryMessage = "Pi couldn’t finish extension recovery. Check the data folder and retry." }
    }
    var importStore: SidebarStore { store }
    private var profileKey: String { source?.rawValue ?? "File" }

    var searchSources: [String: SearchEngine] = [:]
    private(set) var chromiumPreview: PiChromiumPreview?
    var searchReads: [String: PiImportReview.SearchRead] = [:]
    var didReadProviders = false

    var canReviewProviders: Bool {
        source?.kind.keepsChromiumHistory == true && (source?.kind != .arc || arcPreview.preferences)
    }

    func reviewProviders() {
        guard let source, canReviewProviders else { return }
        searchSources = [:]
        searchReads = [:]
        review.searchSelections = [:]
        let folders = chromiumPreview?.folders
        for folder in profileNameMap.keys where review.allowed(folder) && folders?.contains(folder) != false {
            let read = PiImportReview.searchRead(root: source.dataDir, folder: folder)
            searchReads[folder] = read
            searchSources[folder] = read.engine
        }
        didReadProviders = true
    }

    /// Counts only, with each recognized field classified once. A missing
    /// value in the source is distinct from a decision to leave it behind.
    func preferenceOutcomes(_ original: ImportPlan, picked: ImportPlan) -> (Int, Int, Int, Int) {
        var kept = 0, changed = 0, omitted = 0, blocked = 0
        let before = original.settings
        let after = picked.settings
        func field<T: Equatable>(_ source: T?, _ selected: T?, _ current: T) {
            guard source != nil else { return }
            guard let selected else { omitted += 1; return }
            if selected == current { kept += 1 } else { changed += 1 }
        }
        field(before.showToolbar, after.showToolbar, store.settings.showToolbar)
        field(before.toolbarShowsFullURL, after.toolbarShowsFullURL, store.settings.toolbarShowsFullURL)
        field(before.autoArchive, after.autoArchive, store.settings.autoArchive)
        field(before.sidebarWidth, after.sidebarWidth.map { SidebarWidth.clamped($0) }, store.prefs.sidebarWidth)
        for row in before.habits {
            if PiImportReview.deviceOnly.contains(row.name) { blocked += 1; continue }
            guard let habit = ArcHabitsImport.all.first(where: { $0.name == row.name }) else { omitted += 1; continue }
            field(row.isOn, after.habits.first { $0.name == row.name }?.isOn, store.settings[keyPath: habit.setting])
        }
        return (kept, changed, omitted, blocked)
    }

    func preferenceCounts(_ original: ImportPlan, picked: ImportPlan) -> String {
        let (kept, changed, omitted, blocked) = preferenceOutcomes(original, picked: picked)
        let after = picked.settings
        var text = "\nLayout and behavior changes \(changed)\nAlready matching \(kept)\nExcluded settings \(omitted)\nDevice approvals not inherited \(blocked)"
        text += original.piPreferenceAudit.counts
        guard canReviewProviders else { return text }
        guard didReadProviders else { return text + "\nProfile search choices not reviewed" }
        var missing = 0, unsupported = 0, unreadable = 0, substituted = 0
        for read in searchReads.values {
            switch read {
            case .missing: missing += 1
            case .unknown: unsupported += 1
            case .unreadable: unreadable += 1
            case .builtIn(_, let replaced): if replaced { substituted += 1 }
            }
        }
        text += "\nProfile search choices selected \(after.piSearch.count)\nSearch choices excluded \(max(0, searchSources.count - after.piSearch.count))"
        text += "\nNo stored provider \(missing)\nUnsupported providers \(unsupported)\nUnreadable provider files \(unreadable)\nDifferent templates excluded \(substituted)"
        return text
    }

    func existingSearch(_ folder: String) -> String {
        guard case .existing(let directory) = review.targets[folder] else {
            return review.allowed(folder) ? "New profile" : "Skipped"
        }
        let id = store.profiles.first(where: { $0.directoryName == directory })?.id
        if id == nil && directory != "Default" { return "Unavailable" }
        let value = SearchEngines.shared.importPreview(profilePath: store.profilePath(profile: id), legacy: store.settings.searchEngine)
        return SearchEngine.allCases.first { ChromiumSearchEngine($0).keyword == value.keyword }?.label ?? "Custom provider"
    }

    private func applySearch(_ selected: [String: SearchEngine], folders: [String: String]) {
        for folder in selected.keys.sorted() {
            guard let choice = selected[folder], let directory = folders[folder] else {
                failures.append("Unmapped search provider skipped.")
                continue
            }
            let id = store.profiles.first(where: { $0.directoryName == directory })?.id
            guard directory == "Default" || id != nil else {
                failures.append("Destination profile unavailable. Search engine skipped.")
                continue
            }
            let current = SearchEngines.shared.importPreview(profilePath: store.profilePath(profile: id), legacy: store.settings.searchEngine)
            if SearchEngines.shared.pick(ChromiumSearchEngine(choice), current: current.keyword, profileID: id, store: store) != nil {
                failures.append("An extension controls search. Its provider was kept.")
            }
        }
    }

    func setupMapping() {
        searchSources = [:]
        searchReads = [:]
        didReadProviders = false
        review = PiImportReview()
        installPins = false
        installedByImport = []
        var labels: [String: String] = [:]
        for profile in credentialProfiles { labels[profile.id] = profile.name }
        for space in plan?.spaces ?? [] {
            labels[space.historySource] = space.profile?.name ?? labels[space.historySource] ?? space.historySource
        }
        for profile in historyProfiles { labels[profile.folder] = profile.name }
        for e in extensions { for name in e.profiles.keys where labels[name] == nil { labels[name] = name } }
        if labels.isEmpty || plan?.favorites.isEmpty == false { labels["Default"] = "Default" }
        profileNameMap = labels
        let current = Set(store.profiles.map(\.directoryName))
        let saved = PiImportProfileMemory.destinations(for: profileKey, available: current)
        for folder in labels.keys {
            // A deleted target must be reviewed again. Never drop a source Space
            // merely because an earlier migration used a now-missing folder.
            if let dir = saved[folder] { review.targets[folder] = .existing(dir) }
            else { review.targets[folder] = folder == "Default" ? .existing("Default") : .create }
        }
        extensionInfo = [:]
        reviewedPins = [:]
        if let source {
            var pinned: [String: Set<String>] = [:]
            for folder in Set(extensions.flatMap { $0.profiles.keys }) where !folder.contains("/") && folder != "." && folder != ".." {
                let ids = ExtensionImporter.pinnedIDs(inProfile: source.dataDir.appendingPathComponent(folder)) ?? []
                reviewedPins[folder] = ids
                pinned[folder] = Set(ids)
            }
            for item in extensions { extensionInfo[item.id] = PiExtensionDetails(item, pinned: pinned) }
        }
    }

    var proposedNames: [String: String] {
        var used = Set(([store.profileName(nil)] + store.profiles.map(\.name)).map { $0.lowercased() })
        var names: [String: String] = [:]
        for key in profileNameMap.keys.sorted() {
            switch review.targets[key] {
            case .create:
                let base = profileNameMap[key]?.isEmpty == false ? profileNameMap[key]! : key
                var name = base, n = 2
                while used.contains(name.lowercased()) { name = base + " " + String(n); n += 1 }
                used.insert(name.lowercased())
                names[key] = name
            case .existing(let directory):
                names[key] = directory == "Default" ? store.profileName(nil) : store.profiles.first { $0.directoryName == directory }?.name
            default: break
            }
        }
        return names
    }
    func eligible(_ ext: ImportableExtension) -> Bool {
        guard let info = extensionInfo[ext.id], info.compatible, info.installed == nil else { return false }
        let sources = review.extensionSources(ext.id, ext.profiles)
        return !sources.isEmpty && sources.allSatisfy { proposedNames[$0] != nil }
    }
    var selectedPackages: [ImportableExtension] { extensions.filter { selectedExtensions.contains($0.id) && eligible($0) } }
    func reconcileExtensions() { selectedExtensions = Set(selectedPackages.map(\.id)) }

    var reviewedPlan: ImportPlan {
        guard let plan else { return ImportPlan(source: source?.name ?? "") }
        var result = review.filtered(plan, choices: choices, spaces: selectedSpaces, existing: store.settings.linkRoutes)
        result.settings.siteProfiles.removeAll { store.prefs.siteProfiles.profile(for: "https://" + $0.site) != nil }
        return result
    }
    var archiveReview: PiArchiveReview { PiArchiveReview(reviewedPlan.archive, previous: store.archive) }
    var selection: ImportPlan {
        var result = reviewedPlan
        result.archive = PiArchiveReview(result.archive, previous: store.archive).kept
        result.piReviewedArchive = true
        let readableHistory = selectedHistory.filter { historyBatches[$0.folder]?.readable != false }
        var required = Set(result.spaces.map(\.historySource) + readableHistory.map(\.folder) + result.settings.siteProfiles.map(\.folder))
        required.formUnion(result.settings.piSearch.keys)
        for ext in selectedPackages { required.formUnion(review.extensionSources(ext.id, ext.profiles)) }
        if passwordCount + signInCount > 0 { required.formUnion(selectedProfiles) }
        result.piDestinations = review.targets.filter { required.contains($0.key) && review.allowed($0.key) }
        result.piNames = proposedNames
        return result
    }

    func exportOverflow(_ rows: PiArchiveReview) -> Bool {
        let save = NSSavePanel()
        save.nameFieldStringValue = "Pi Archive Overflow.json"
        save.message = "This file includes private URLs, titles, timestamps and Space names."
        guard save.runModal() == .OK, let url = save.url else { return false }
        do { try rows.exported().write(to: url, options: .atomic); return true }
        catch { NSAlert(error: error).runModal(); return false }
    }

    private func confirmCapacity() -> Bool {
        let rows = archiveReview
        guard !rows.overflow.isEmpty else { return true }
        let box = NSAlert()
        box.messageText = "The active archive holds 10,000 entries"
        box.informativeText = "Keep all existing Pi records and add \(rows.kept.count) entries. \(rows.overflow.count) older incoming entries will be left out. Export them first or explicitly skip them."
        box.addButton(withTitle: "Cancel")
        box.addButton(withTitle: "Export and Continue…")
        box.addButton(withTitle: "Skip Overflow")
        switch box.runModal() {
        case .alertSecondButtonReturn: return exportOverflow(rows)
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    /// Handled independently of sidebar creation. A user can bring over just
    /// history and see exactly which source profiles it will come from.
    private(set) var chosenHistoryParts: Set<PiHistoryPart> = []
    private var omittedHistory: [PiHistoryPart: Set<String>] = [:]
    private var historyRequest = UUID()
    private(set) var reviewingHistory = false
    private var historyBatches: [String: PiHistoryBatch] = [:]
    func browserPreview(_ folder: String) -> PiBrowserHistory? {
        guard !reviewingHistory, historyParts(for: folder).contains(.browser),
              selectedHistory.contains(where: { $0.folder == folder }) else { return nil }
        return historyBatches[folder]?.browserSnapshot
    }
    private(set) var historySummaries: [String: String] = [:]
    private(set) var canUndoLearning = PiLearningImport.available
    private(set) var undoLearningMessage: String?
    private(set) var browserPending = 0
    private(set) var browserOutcomes: [String] = []
    private(set) var browserQueueWarning: String?
    var browserQueue: WholeHistoryHandoff { SidebarStore.wholeHistory }
    func refreshBrowserQueue() { store.refreshBrowserHistoryQueue() }
    func browserTarget(_ profile: UUID?) -> String {
        guard let profile else { return "Default" }
        return store.profiles.first(where: { $0.id == profile })?.name ?? "Unavailable profile"
    }
    func retryBrowserJob(_ job: WholeHistoryImport.Job) {
        browserQueueWarning = nil
        store.retryBrowserHistory(job)
    }
    func stopBrowserJob(_ job: WholeHistoryImport.Job) {
        browserQueueWarning = store.stopBrowserHistory(job) ? nil : "Could not stop this import. It may have finished, or Pi could not remove its queued file."
    }

    private var historyTileState: ImportCategory.State {
        if browserPending > 0 || readingVisits { return .working }
        return browserFailed > 0 || visitsFailed ? .failed : .done
    }
    private var readingVisits = false
    private var visitsFailed = false
    private(set) var browserAdded = 0
    private(set) var browserFailed = 0
    var browserStatus: String {
        if browserPending > 0 { return "Waiting for Chromium to confirm history for \(browserPending) profiles." }
        if browserFailed > 0 { return "Chromium confirmed \(browserAdded) pages. \(browserFailed) files could not be imported." }
        return browserAdded > 0 ? "Chromium confirmed \(browserAdded) pages." : "Review the results below."
    }

    func undoLearning() {
        do {
            let result = try PiLearningImport.undo(in: store)
            undoLearningMessage = "Restored \(result.restored) records. Kept \(result.kept) later edits."
        } catch { undoLearningMessage = "Could not undo local suggestions. Check the Pi data folder." }
        canUndoLearning = PiLearningImport.available
    }

    func historyParts(for folder: String) -> Set<PiHistoryPart> {
        guard review.allowed(folder) else { return [] }
        return chosenHistoryParts.filter { !(omittedHistory[$0]?.contains(folder) ?? false) }
    }
    func chooseHistoryPart(_ part: PiHistoryPart, enabled: Bool, folder: String? = nil) {
        if let folder {
            if enabled { omittedHistory[part]?.remove(folder) }
            else { omittedHistory[part, default: []].insert(folder) }
        } else {
            if enabled { chosenHistoryParts.insert(part) } else { chosenHistoryParts.remove(part) }
            omittedHistory[part] = nil
        }
        choices.history = !chosenHistoryParts.isEmpty
    }

    private func prepareHistory() {
        historyRequest = UUID()
        let token = historyRequest
        // The review sheet can change destination profiles while a read is in flight.
        // Never reuse a previous profile's counts, rows or readiness after those choices change.
        historyBatches.removeAll()
        historySummaries.removeAll()
        reviewingHistory = false
        guard let source, historySelected else { return }
        let requests = selectedHistory.map { ($0.folder, historyParts(for: $0.folder)) }
        let kind = source.kind, root = source.dataDir
        reviewingHistory = true
        Task { [weak self] in
            let rows = await Task.detached(priority: .userInitiated) {
                requests.map { folder, parts in
                    let batch = PiHistoryBatch.read(dataDir: root, folder: folder, kind: kind, parts: parts)
                    return (folder, batch, batch.summary(parts))
                }
            }.value
            guard let self, self.historyRequest == token, self.reviewing else { return }
            for (folder, batch, summary) in rows {
                self.historyBatches[folder] = batch
                self.historySummaries[folder] = summary
            }
            self.reviewingHistory = false
        }
    }

    var historyProfiles: [ImportedProfile] {
        guard source?.kind.keepsTypedHistory == true else { return [] }
        if let chromiumPreview {
            return chromiumPreview.profiles.map { ImportedProfile(folder: $0.id, name: $0.name) }
        }
        var entries: [ImportedProfile] = []
        var seen = Set<String>()
        for space in plan?.spaces ?? [] where seen.insert(space.historySource).inserted {
            entries.append(ImportedProfile(folder: space.historySource, name: space.profile?.name ?? space.historySource))
        }
        if source?.kind == .chromium {
            for p in credentialProfiles where seen.insert(p.id).inserted {
                entries.append(ImportedProfile(folder: p.id, name: p.name))
            }
        }
        if entries.isEmpty { entries.append(ImportedProfile(folder: "Default", name: "Default")) }
        return entries
    }
    func historyDestination(_ profile: ImportedProfile) -> ImportedProfile? {
        proposedNames[profile.folder].map { ImportedProfile(folder: profile.folder, name: $0) }
    }
    var selectedHistory: [ImportedProfile] {
        choices.history ? historyProfiles.filter { !historyParts(for: $0.folder).isEmpty && proposedNames[$0.folder] != nil } : []
    }
    var historySelected: Bool { !selectedHistory.isEmpty }
    var readyToImport: Bool {
        guard !reviewingHistory, hasAnythingSelected else { return false }
        if !historySelected || historyBatches.values.contains(where: \.readable) { return true }
        let rest = selection
        return !rest.isEmpty || !rest.settings.isEmpty || !rest.commandBarPicks.isEmpty ||
            !selectedPackages.isEmpty || passwordCount + signInCount > 0
    }
    func chooseHistory(_ on: Bool) {
        choices.history = on
        chosenHistoryParts = on ? Set(PiHistoryPart.allCases) : []
        omittedHistory.removeAll()
    }
    func selectAll(_ on: Bool) {
        choices.setAll(on)
        chooseHistory(on)
        selectedSpaces = on ? Set(plan?.spaces.indices.map { $0 } ?? []) : []
        selectAllExtensions(on)
        // Protected data is authorized separately. Clear All can also discard it.
        if !on { keepPasswords = false; keepSignIns = false; review.searchSelections = [:] }
    }
    func selectAllExtensions(_ on: Bool) {
        selectedExtensions = on ? Set(extensions.filter(eligible).map(\.id)) : []
    }
    var passwordCount: Int {
        keepPasswords ? credentials.logins.lazy.filter { self.review.allowed($0.sourceProfile ?? "Default") }.count : 0
    }
    var signInCount: Int {
        keepSignIns ? credentials.cookies.lazy.filter { self.review.allowed($0.sourceProfile ?? "Default") }.count : 0
    }

    func destinationsChanged() {
        reconcileExtensions()
        if reviewing { prepareHistory() }
    }

    func limitToSelectedProfiles() {
        guard let plan, !selectedSpaces.isEmpty else { return }
        review.limitToSelectedProfiles(in: plan, selected: selectedSpaces)
        destinationsChanged()
    }

    /// The space the preview shows: the last one hovered or toggled.
    var previewSpace: Int? {
        didSet { if previewSpace != oldValue { openPreviewFolders = [] } }
    }

    /// The folders open in the preview (ImportPreviewRow.id). Another space starts with its own closed.
    private(set) var openPreviewFolders: Set<[Int]> = []

    private(set) var extensions: [ImportableExtension] = []

    var selectedExtensions: Set<String> = []

    private(set) var categories: [ImportCategory] = []

    private(set) var failures: [String] = []

    private(set) var finished = false

    private(set) var importedExtensionCount = 0

    private var importedSpaceID: UUID?

    /// The Cra profiles the import put the source's profiles on (Arc, GitHub #131).
    private var importedProfiles = ImportProfileMap()

    // Default browser step: Dia's NewDefaultBrowserViewModel options.
    var setAsDefault = false

    var launchAtLogin = LoginItemChoice()

    private(set) var applyingSystemOptions = false

    private(set) var systemError: String?

    let system = SystemIntegration.shared

    // Unlock step (Dia's ImportProfilePickerView): profiles whose passwords and cookies come over.
    private(set) var credentialProfiles: [ChromiumProfile] = []

    var selectedProfiles: Set<String> = []

    private(set) var unlocking = false

    /// Read and decrypted, staged for the next launch once the import runs.
    private(set) var credentials = ImportedCredentials()

    private(set) var credentialError: String?

    /// Dia's sidebar could not be unlocked or read; the unlock step says so and offers a retry.
    private(set) var unlockError: String?

    private(set) var credentialsAttempted = false

    private(set) var credentialsStaged = false

    // Safari export / Firefox passwords file.
    private(set) var exportFileName: String?

    private(set) var exportError: String?

    private(set) var readingExport = false

    private var reviewedTopSites: [TopSite] = []

    // Pinned tabs step.
    private(set) var pinCandidates: [PinCandidate] = []

    private(set) var pinIcons: [String: NSImage] = [:]

    var selectedPins: Set<String> = []

    private var pinsLoaded = false

    // Personalization step.
    private(set) var chosenTheme: Int?

    private var faviconCache: [String: NSImage] = [:]

    private let store: SidebarStore

    private let favicons: FaviconCache

    /// First launch: the flow is the onboarding, so it cannot be closed, only skipped or finished.
    let firstRun: Bool

    /// The first launch's intro over the cover (#1877), while it plays.
    private(set) var intro: FirstLaunchIntroPlayer?

    let onClose: () -> Void

    private let onFinish: (ImportOutcome) -> Void

    init(store: SidebarStore, favicons: FaviconCache, firstRun: Bool, onClose: @escaping () -> Void,
         onFinish: @escaping (ImportOutcome) -> Void) {
        self.store = store
        self.favicons = favicons
        self.firstRun = firstRun
        self.onClose = onClose
        self.onFinish = onFinish
        step = firstRun ? .cover : .source
        setAsDefault = false
        if firstRun { startIntro() }
    }

    /// Once per Mac, before the cover; never with Reduce Motion on.
    private func startIntro() {
        let start = FirstLaunchIntro.start(firstRun: firstRun, played: store.settings.introPlayed,
                                           reduceMotion: ReduceMotion.isOn)
        switch start {
        case .plays: CraLog.note("first launch intro: plays")
        case .notFirstLaunch: return
        case .alreadyPlayed: CraLog.note("first launch intro: not shown, played before")
        case .reduceMotion: CraLog.note("first launch intro: not shown, Reduce motion is on")
        }
        guard start == .plays else { return }
        store.settings.introPlayed = true
        intro = FirstLaunchIntroPlayer { [weak self] _ in self?.intro = nil }
    }
}

extension ImportFlowModel {
    /// What the browser step shows: every browser Cra imports from in ImportSourceList's order, the ones this Mac
    /// has something to bring over from first and the rest after them, dimmed (#1917).
    var listedSources: [ImportSource] {
        let byID = Dictionary(uniqueKeysWithValues: ImportSource.allCases.map { ($0.id, $0) })
        return ImportSourceList.ordered(ImportSource.allCases.map(\.id), importable: Set(sources.map(\.id))).compactMap { byID[$0] }
    }

    /// For scenarios (#1917): the browser step's cards in order, "*" after the ones that can be imported.
    var debugListedSources: String { listedSources.map { $0.id + (sources.contains($0) ? "*" : "") }.joined(separator: ",") }

    /// Nothing to offer once Cra already opens links.
    static var offersDefaultBrowserStep: Bool {
        let s = SystemIntegration.shared
        s.refreshDefaultBrowser()
        return !s.isDefaultBrowser
    }

    func finish() {
        invalidateSource()
        onFinish(ImportOutcome(focusSpaceID: importedSpaceID, extensionsImported: importedExtensionCount,
                               credentialsStaged: credentialsStaged))
    }

    func go(_ s: ImportStep) {
        forward = s > step
        withAnimation(.easeInOut(duration: 0.28)) { step = s }
    }

    // MARK: Onboarding steps

    func continueFromCover() { go(Self.offersDefaultBrowserStep ? .defaultBrowser : .privacy) }

    /// Applies the ticked options in Dia's order (the default browser prompt first, then the login item), then moves on.
    /// Dia's "Add to Dock" row isn't here: it rewrote the Dock's preferences and restarted the Dock, which on macOS 26
    /// could leave the Mac with no Dock, wallpaper or ⌘Tab (#1962). Cra is in the Dock while it runs, and the Dock's
    /// own Options ▸ Keep in Dock keeps it there.
    func continueFromDefaultBrowser(applying: Bool = true) {
        guard !applyingSystemOptions else { return }
        Task { @MainActor in
            // After a refusal has been shown, Continue moves on instead of asking again.
            if applying && systemError == nil {
                applyingSystemOptions = true
                systemError = nil
                if setAsDefault && !system.isDefaultBrowser { await system.makeDefaultBrowser() }
                if let on = launchAtLogin.change(current: system.launchesAtLogin), let err = system.setLaunchAtLogin(on) { systemError = err }
                applyingSystemOptions = false
                // A refusal is worth reading before the step goes away.
                if systemError != nil { return }
            }
            go(.privacy)
        }
    }

    var adAwayEnabled: Bool {
        get { store.settings.adAwayEnabled }
        set { store.settings.adAwayEnabled = newValue }
    }

    var anudeepEnabled: Bool {
        get { store.settings.anudeepEnabled }
        set { store.settings.anudeepEnabled = newValue }
    }

    /// Dia's disclosure step, its other checkbox ("Help improve Dia by sharing content data"):
    /// usage stats and crash reports together, off until ticked (CraCore Sharing).
    var sharesToImproveCra: Bool {
        get { store.settings.sharesToImproveCra }
        set { store.settings.setSharesToImproveCra(newValue) }
    }

    /// Ticked or not, the row was the question: the sidebar's sharing card doesn't ask again.
    func continueFromPrivacy() {
        store.settings.askedToShare = true
        go(.source)
    }

    /// Skipping the import on first launch still shows the rest of the onboarding.
    func skipImport() {
        reviewedTopSites = []
        if firstRun { goToOnboardingTail() } else { onClose() }
    }

    private func goToOnboardingTail() {
        go(offersPinnedTabs ? .pinnedTabs : .personalization)
    }

    /// Ends the import part: the rest of the onboarding, or close.
    func afterImport() {
        if firstRun { goToOnboardingTail() } else { finish() }
    }

    // MARK: Source

    func select(_ s: ImportSource, arc: PiArcPreview = PiArcPreview(), chromium: PiChromiumPreview? = nil) {
        // Only a browser with something to bring over; the others are listed dimmed (ImportSourceList).
        guard sources.contains(s), s != source || (s.kind == .arc && arc != arcPreview) ||
              chromium != chromiumPreview || loadError != nil else { return }
        arcPreview = s.kind == .arc ? arc : PiArcPreview()
        chromiumPreview = chromium
        load(s)
    }

    /// Back from System Settings: read the browser again once Full Disk Access is on.
    func recheckFullDiskAccess() {
        guard needsFullDiskAccess, let source, !PiSourcePreview(source: source, arc: arcPreview).needsFullDiskAccess else { return }
        load(source)
    }

    static let fullDiskAccessSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    func openFullDiskAccessSettings() { NSWorkspace.shared.open(Self.fullDiskAccessSettings) }

    private func invalidateSource() {
        sourceRequest = UUID()
        readingExport = false
        unlocking = false
        planLoader.cancel()
    }

    private func load(_ s: ImportSource) {
        invalidateSource()
        source = s
        reviewing = false
        keepPasswords = true
        keepSignIns = true
        choices = PiImportChoices()
        chooseHistory(false)
        loadError = nil
        let preview = PiSourcePreview(source: s, arc: arcPreview, chromium: chromiumPreview)
        needsFullDiskAccess = preview.needsFullDiskAccess
        credentials = ImportedCredentials()
        credentialError = nil
        unlockError = nil
        credentialsAttempted = false
        exportFileName = nil
        exportError = nil
        reviewedTopSites = []
        faviconCache.removeAll()
        plan = nil
        let discover = !s.needsExportedFile && !needsFullDiskAccess
        credentialProfiles = discover ? preview.credentialProfiles : []
        selectedProfiles = []
        extensions = discover ? preview.extensions : []
        selectedExtensions = []
        guard discover else { return }
        planLoader.load({ try preview.plan() }) { result in
            switch result {
            case .success(let p): self.setPlan(p)
            case .failure(let error): self.loadError = error.localizedDescription
            }
        }
    }

    private func setPlan(_ p: ImportPlan) {
        var p = p
        // The UI can show the destination before confirming. Avoid merging separate
        // Chromium identities into Default when more than one profile is present.
        if source?.kind == .chromium {
            for i in p.spaces.indices {
                let folder = p.spaces[i].historySource
                if folder != "Default", let profile = (chromiumPreview?.profiles ?? credentialProfiles).first(where: { $0.id == folder }) {
                    p.spaces[i].profile = ImportedProfile(folder: folder, name: profile.name)
                }
            }
        }
        plan = p
        setupMapping()
        selectedSpaces = Set(p.spaces.indices)
        previewSpace = p.spaces.isEmpty ? nil : 0
        choices = PiImportChoices()
        chooseHistory(false)
        reviewing = false
    }

    var canContinueFromSource: Bool { source != nil && (plan != nil || source?.needsExportedFile == true) }

    func continueFromSource() {
        guard canContinueFromSource, let source else { return }
        switch source.kind {
        case .safari, .bookmarksFile: go(.safariExport)
        case .firefox, .zen: go(.passwordsFile)
        case .arc, .dia, .yab, .ardia, .phi, .crest, .chromium: credentialProfiles.isEmpty && !unlockReadsSidebar ? goToSpaces() : go(.unlock)
        }
    }

    /// Even a source with no sidebar still needs review, e.g. an extensions-only import.
    func goToSpaces() {
        reviewing = false
        go(.spaces)
    }

    func toggleSpace(_ i: Int) {
        if selectedSpaces.contains(i) { selectedSpaces.remove(i) } else { selectedSpaces.insert(i) }
        previewSpace = i
    }

    func toggleExtension(_ id: String) {
        if selectedExtensions.contains(id) { selectedExtensions.remove(id) } else { selectedExtensions.insert(id) }
    }

    var hasAnythingSelected: Bool {
        if !selectedPackages.isEmpty || passwordCount + signInCount > 0 || historySelected { return true }
        let filtered = selection
        if !filtered.spaces.isEmpty { return true }
        return !filtered.favorites.isEmpty || !filtered.archive.isEmpty || !filtered.settings.isEmpty ||
            !filtered.commandBarPicks.isEmpty
    }

    func continueFromSpaces() {
        if extensions.isEmpty { reviewing = true } else { go(.extensions) }
    }

    func profileNames(of e: ImportableExtension) -> [String]? {
        let labels = proposedNames
        return review.extensionSources(e.id, e.profiles).sorted().compactMap { labels[$0] }
    }

    // MARK: Passwords and cookies

    func toggleProfile(_ id: String) {
        if selectedProfiles.contains(id) { selectedProfiles.remove(id) } else { selectedProfiles.insert(id) }
    }

    /// Dia 1.55 encrypts its sidebar with the same Keychain secret as passwords and cookies.
    var unlockReadsSidebar: Bool {
        source?.kind == .dia && DiaImporter.hasEncryptedSidebar(userData: DiaImporter.userData, preview: chromiumPreview)
    }

    /// Reads the Keychain secret (macOS asks for the login password) and
    /// decrypts the picked profiles' passwords and cookies, then moves on.
    func unlock() { unlock(profiles: credentialProfiles.filter { selectedProfiles.contains($0.id) }) }

    private func unlock(profiles: [ChromiumProfile]) {
        guard let source, let service = source.keychainService, let account = source.keychainAccount, !unlocking else { return }
        let readsSidebar = unlockReadsSidebar
        let preview = chromiumPreview
        guard !profiles.isEmpty || readsSidebar else { goToSpaces(); return }
        let request = sourceRequest
        unlocking = true
        credentialError = nil
        unlockError = nil
        Task { @MainActor in
            let (result, sidebar) = await Task.detached(priority: .userInitiated) { () -> (Result<ImportedCredentials, Error>, Result<ImportPlan, Error>?) in
                guard let secret = ChromiumCrypto.keychainSecret(service: service, account: account) else {
                    CraLog.note("import: no Keychain secret for \(service)")
                    let denied = CredentialImportError.keychainDenied(source.name)
                    return (.failure(denied), readsSidebar ? .failure(denied) : nil)
                }
                CraLog.note("import: unlocked \(service)\(readsSidebar ? ", reading the sidebar" : "")")
                let credentials = profiles.isEmpty ? .success(ImportedCredentials()) : Result {
                    try ChromiumImporter.credentials(browser: source.name, profiles: profiles, secret: secret, cookies: true, passwords: true)
                }
                return (credentials, readsSidebar ? Result { try DiaImporter.plan(secret: secret, preview: preview) } : nil)
            }.value
            guard request == sourceRequest else { return }
            unlocking = false
            switch sidebar {
            case .success(let plan)?: setPlan(plan)
            case .failure(let error)?:
                // Dia's older files no longer match its sidebar: stay here rather than import them.
                unlockError = error is CredentialImportError
                    ? L10n.tr("macOS didn't unlock Dia's data. Dia encrypts your spaces and tabs, so Cra needs your computer password to bring them over.")
                    : L10n.tr("Cra couldn't read your Dia spaces and tabs. This version of Dia may store them differently.")
                return
            case nil: break
            }
            guard !profiles.isEmpty else { goToSpaces(); return }
            credentialsAttempted = true
            switch result {
            case .success(let c): credentials = c
            case .failure(let e): credentials = ImportedCredentials(); credentialError = e.localizedDescription
            }
            goToSpaces()
        }
    }

    func skipCredentials() {
        credentials = ImportedCredentials()
        credentialsAttempted = false
        if unlockReadsSidebar { unlock(profiles: []) } else { goToSpaces() }
    }

    /// Safari's exported .zip or folder (bookmarks, history, passwords) or
    /// Firefox's (or Zen's) exported passwords CSV.
    func readExport(_ url: URL) {
        guard let source, !readingExport else { return }
        let request = sourceRequest
        readingExport = true
        exportError = nil
        let kind = source.kind
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<SafariExport, Error> in
                Result {
                    if kind == .safari { return try SafariImporter.read(url) }
                    if kind == .bookmarksFile { return try BookmarksFileImporter.read(url) }
                    guard url.pathExtension.lowercased() == "csv", let text = try? String(contentsOf: url, encoding: .utf8) else {
                        throw SafariExportError.invalid
                    }
                    let logins = PasswordCSV.logins(in: text)
                    if logins.isEmpty { throw SafariExportError.invalid }
                    return SafariExport(plan: ImportPlan(source: source.name), logins: logins, topSites: [])
                }
            }.value
            guard request == sourceRequest else { return }
            readingExport = false
            switch result {
            case .success(let export):
                exportFileName = url.lastPathComponent
                if kind.takesExportedFile { setPlan(export.plan) }
                reviewedTopSites = export.topSites
                credentials = ImportedCredentials(logins: export.logins)
                credentialsAttempted = !export.logins.isEmpty
            case .failure(let e):
                exportFileName = nil
                exportError = e.localizedDescription
            }
        }
    }

    func clearExport() {
        invalidateSource()
        exportFileName = nil
        exportError = nil
        credentials = ImportedCredentials()
        credentialsAttempted = false
        if source?.kind.takesExportedFile == true { plan = nil }
    }

    func continueFromExport() { goToSpaces() }

    func skipExport() {
        clearExport()
        if source?.kind.takesExportedFile == true { afterImport() } else { goToSpaces() }
    }

    /// Back to the step that produced the passwords, for "Try Again".
    func retryCredentials() {
        guard let source else { return }
        credentialsStaged = false
        switch source.kind {
        case .safari, .bookmarksFile: go(.safariExport)
        case .firefox, .zen: go(.passwordsFile)
        default: go(.unlock)
        }
    }

    var credentialsSucceeded: Bool { credentialError == nil && credentialsStaged }

    func continueFromProgress() {
        if credentialsAttempted { go(.credentialsResult) } else { afterImport() }
    }

    // MARK: Preview data

    var previewTheme: SpaceTheme? {
        // Personalization previews the picked swatch, or the space's current theme.
        if step == .personalization { return chosenTheme.map { SpaceTheme.presets[$0] } ?? store.focusedSpace.theme }
        guard let plan, let i = previewSpace, i < plan.spaces.count else { return nil }
        return choices.appearance ? plan.spaces[i].theme : nil
    }

    enum PreviewList: Int { case pinned, today }

    /// What opens in the preview: a folder with something in it. A split's panes share its row.
    static func previewChildren(_ item: ImportedItem) -> [ImportedItem]? {
        item.isFolder && item.split == nil && !item.children.isEmpty ? item.children : nil
    }

    func previewRows(_ items: [ImportedItem], _ list: PreviewList) -> [ImportPreviewRow<ImportedItem>] {
        ImportPreviewRows.rows(items, list: list.rawValue, open: openPreviewFolders, children: Self.previewChildren)
    }

    func previewFavorites(of space: ImportedSpace) -> [ImportedItem] {
        choices.favorites ? (space.favorites + (plan?.favorites ?? [])).filter { !$0.isFolder } : []
    }

    func togglePreviewFolder(_ id: [Int]) {
        if openPreviewFolders.contains(id) { openPreviewFolders.remove(id) } else { openPreviewFolders.insert(id) }
    }

    func favicon(for item: ImportedItem) -> NSImage? {
        guard let url = item.url else { return nil }
        let key = item.faviconPath ?? url
        if let img = faviconCache[key] { return img }
        let img = item.faviconPath.flatMap { NSImage(contentsOfFile: $0) } ?? favicons.image(for: url)
        if let img { faviconCache[key] = img }
        return img
    }

    // MARK: Importing

    var archivedURLs: Set<String> { Set(store.archive.compactMap { $0.item.tab?.url }) }
    var repeatedSpaces: [String] {
        let names = Set(store.orderedSpaces.map { $0.title.lowercased() })
        return selection.spaces.map(\.title).filter { names.contains($0.lowercased()) }
    }
    var supportsSidebarUndo: Bool {
        let picked = selection
        return !firstRun && (!picked.spaces.isEmpty || !picked.favorites.isEmpty || !picked.archive.isEmpty) && picked.settings.isEmpty &&
            selectedExtensions.isEmpty && passwordCount + signInCount == 0 && !historySelected && picked.commandBarPicks.isEmpty
    }

    /// Keep a larger or mixed import on its existing independent paths. A
    /// linked job can only carry the exact snapshot and mapping reviewed here.
    private func linkedHistory(_ plan: ImportPlan) -> PiSidebarHistory.BrowserJob? {
        guard !firstRun, !reviewingHistory, selectedExtensions.isEmpty, passwordCount + signInCount == 0,
              source != nil, historySelected else { return nil }
        return PiSidebarHistory.browserJob(for: plan, in: store, profiles: selectedHistory,
                                            parts: historyParts(for:), batches: historyBatches)
    }

    var linkedHistoryReview: Bool { linkedHistory(selection) != nil }

    /// Recompute for each review. Summaries can never retain a credential,
    /// source-specific error message, extension title or URL from an earlier view.
    var previewCounts: PiImportCounts {
        var summary = PiImportCounts(.browser)
        if loadError != nil || needsFullDiskAccess || unlockError != nil || exportError != nil {
            summary.record(.source, .failed)
        }
        if credentialError != nil {
            summary.record(.passwords, .failed)
            summary.record(.cookies, .failed)
        }
        guard let plan else { return summary }
        let picked = selection, raw = reviewedPlan
        summary.sidebar(plan, picked: raw, previous: store.archive, overflow: archiveReview.overflow.count)
        let linked = Set(plan.settings.siteProfiles.compactMap { row in
            store.prefs.siteProfiles.profile(for: "https://" + row.site) != nil ? row.site : nil
        })
        summary.mappings(plan, picked: picked, choices: choices, review: review,
                         existing: store.settings.linkRoutes, linkedSites: linked)
        let (kept, changed, omitted, blocked) = preferenceOutcomes(plan, picked: picked)
        let audit = plan.piPreferenceAudit
        summary.record(.preferences, .replace, changed)
        summary.record(.preferences, .existing, kept)
        summary.record(.preferences, .exclude, omitted + blocked)
        summary.record(.preferences, .unsupported, audit.unknown + audit.invalid)
        summary.record(.preferences, .unresolved, audit.conflicts)
        summary.record(.preferences, .failed, audit.unreadable)
        if canReviewProviders && !didReadProviders {
            summary.record(.search, choices.preferences ? .pending : .exclude, profileNameMap.count)
        }
        for (key, read) in searchReads {
            switch read {
            case .unknown: summary.record(.search, .unsupported)
            case .unreadable: summary.record(.search, .failed)
            case .missing: summary.record(.search, .unresolved)
            case .builtIn(_, let substituted):
                summary.record(.search, picked.settings.piSearch[key] == nil ? .exclude : .replace)
                if substituted { summary.record(.templates, .exclude) }
            }
        }
        let selected = selectedHistory
        summary.record(.scope, .exclude, historyProfiles.count - selected.count)
        for profile in selected {
            guard let batch = historyBatches[profile.folder] else { summary.record(.scope, .pending); continue }
            guard batch.readable else { summary.record(.scope, .failed); continue }
            summary.record(.scope, .approval)
            summary.record(.typed, .add, ImportedTypedHistory.merging(batch.typed, into: [:], profile: nil).count)
            summary.record(.recent, .add, ImportedVisitHistory.merging(batch.visits, into: [:], profile: nil).count)
            if let count = batch.browserCount { summary.record(.history, .approval, count) }
            if let timeline = batch.timeline {
                summary.record(.timeline, .approval, timeline.count)
                summary.record(.timeline, .unsupported, timeline.skipped)
            } else if historyParts(for: profile.folder).contains(.timeline) {
                summary.record(.timeline, .unreadable)
            }
        }
        let packages = Set(selectedPackages.map(\.id))
        for ext in extensions {
            let info = extensionInfo[ext.id]
            summary.package(installed: info?.installed != nil, readable: info?.manifest != nil,
                            compatible: info?.compatible == true, selected: packages.contains(ext.id),
                            eligibleProfiles: review.extensionSources(ext.id, ext.profiles).count,
                            availableProfiles: ext.profiles.count)
        }
        for source in credentialProfiles {
            let include = credentialsAttempted && selectedProfiles.contains(source.id) &&
                review.allowed(source.id) && (keepPasswords || keepSignIns)
            summary.record(.access, include ? (credentialError == nil ? .approval : .unreadable) : .exclude)
        }
        summary.selection(.passwords, passwordCount, of: credentials.logins.count, action: .approval)
        summary.selection(.cookies, signInCount, of: credentials.cookies.count, action: .approval)
        return summary
    }

    var reviewReceipt: String {
        if linkedHistoryReview {
            return previewCounts.text + "\nSidebar and archive undo stops pending history. Pages already sent to Chromium may remain."
        }
        return previewCounts.text + "\n" + (supportsSidebarUndo ? "Local sidebar and archive undo available." : "No single undo for this selection.")
    }

    func saveReviewSummary() {
        guard !reviewingHistory else { return }
        PiImportCountReview.show(previewCounts)
    }

    func confirmImport() {
        guard reviewing, readyToImport, step == .spaces || step == .extensions else { return }
        guard confirmCapacity() else { return }
        let selection = self.selection
        guard selection.piDestinations.keys.allSatisfy({ proposedNames[$0] != nil }) else {
            let alert = NSAlert()
            alert.messageText = "A destination profile changed. Review mappings before importing."
            alert.runModal()
            return
        }
        let linked = linkedHistory(selection)
        let guarded: SidebarStore.ImportResult?
        do {
            if supportsSidebarUndo || linked != nil {
                guarded = try PiSidebarHistory.commit(selection, in: store, expected: reviewedRevision, browser: linked)
            } else {
                try PiSidebarHistory.verify(selection, in: store, revision: reviewedRevision)
                guard !PiSidebarHistory.hasPending else { throw PiSidebarHistory.Failure.interrupted }
                guarded = nil
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Import paused"
            alert.informativeText = PiSidebarHistory.message(error)
            alert.runModal()
            if case PiSidebarHistory.Failure.stale = error {
                reviewing = false
                if let source { go(.source); load(source) }
            }
            return
        }
        let batches = historyBatches
        let historyTargets = selectedHistory
        let browserFolders = Set(historyTargets.filter { historyParts(for: $0.folder).contains(.browser) }.map(\.folder))
        let includeArchive = !selection.archive.isEmpty || !selection.archiveSkipped.isEmpty
        let includeSettings = !selection.settings.isEmpty
        let chosen = selectedPackages
        credentials.logins.removeAll { !review.allowed($0.sourceProfile ?? "Default") }
        credentials.cookies.removeAll { !review.allowed($0.sourceProfile ?? "Default") }
        if !keepPasswords { credentials.logins.removeAll() }
        if !keepSignIns { credentials.cookies.removeAll() }
        if credentials.logins.isEmpty && credentials.cookies.isEmpty && credentialError == nil { credentialsAttempted = false }
        reviewing = false
        // A tile with only skips still shows, so a file that could not be read is seen.
        let expected = selection.report(includeArchive: includeArchive)
        var cats: [ImportCategory] = []
        if !selection.spaces.isEmpty {
            cats.append(ImportCategory(id: "spaces", title: L10n.tr("Spaces"), symbol: "square.stack.fill",
                                       detail: L10n.plural("%lld spaces", selection.spaces.count)))
        }
        if expected[.tabs].isShown {
            cats.append(ImportCategory(id: "tabs", title: L10n.tr("Tabs & Folders"), symbol: "pin.fill", detail: L10n.plural("%lld tabs", expected[.tabs].copied)))
        }
        if expected[.favorites].isShown {
            cats.append(ImportCategory(id: "favorites", title: L10n.tr("Favorites"), symbol: "star.fill", detail: L10n.plural("%lld favorites", expected[.favorites].copied)))
        }
        if expected[.archive].isShown {
            cats.append(ImportCategory(id: "archive", title: L10n.tr("Archive"), symbol: "archivebox.fill", detail: L10n.plural("%lld tabs", expected[.archive].copied)))
        }
        if !credentials.logins.isEmpty {
            cats.append(ImportCategory(id: "passwords", title: L10n.tr("Passwords"), symbol: "key.fill", detail: L10n.plural("%lld passwords", credentials.logins.count)))
        }
        if !credentials.cookies.isEmpty {
            cats.append(ImportCategory(id: "cookies", title: L10n.tr("Sign-ins"), symbol: "person.badge.key.fill", detail: L10n.plural("%lld cookies", credentials.cookies.count)))
        }
        if !chosen.isEmpty {
            cats.append(ImportCategory(id: "extensions", title: L10n.tr("Extensions"), symbol: "puzzlepiece.extension.fill", detail: L10n.plural("%lld extensions", chosen.count)))
        }
        if historySelected {
            cats.append(ImportCategory(id: "history", title: "History", symbol: "clock", detail: "Checking selected profiles"))
        }
        if !selection.commandBarPicks.isEmpty {
            cats.append(ImportCategory(id: "ranking", title: "Suggestions", symbol: "magnifyingglass", detail: "\(selection.commandBarPicks.count) choices"))
        }
        if includeSettings {
            cats.append(ImportCategory(id: "settings", title: L10n.tr("Settings"), symbol: "gearshape.fill", detail: selection.hasRouting ? "Routing and preferences" : "Preferences"))
        }
        categories = cats
        failures = []
        finished = false
        go(.progress)
        // From now on Cra may read this browser's folder for what follows from the import: its
        // native messaging manifests (1Password, Bitwarden…) link at once, and at every launch (#757).
        // Importing an extension does not authorize registration of external native hosts.

        // A fresh install starts with one empty space; once real spaces arrive it only gets in the way.
        let emptyBefore = firstRun && !selection.spaces.isEmpty
            ? store.orderedSpaces.filter { store.tabs(under: $0.pinnedContainerID).isEmpty && store.tabs(under: $0.todayContainerID).isEmpty }
            : []
        // Local picks and address changes share one undo receipt. Other import paths still apply picks directly.
        var sidebarSelection = selection
        sidebarSelection.commandBarPicks = []
        let result = guarded ?? store.apply(sidebarSelection, includeArchive: includeArchive, includeSettings: includeSettings,
                                            replacing: emptyBefore.map(\.id))
        applySearch(selection.settings.piSearch, folders: result.profiles.folders)
        store.flushSaves()
        importedSpaceID = result.spaceIDs.first
        importedProfiles = result.profiles
        if !result.profiles.folders.isEmpty {
            if !PiImportProfileMemory.remember(result.profiles.folders, for: profileKey) {
                CraLog.note("Import finished, but profile mappings could not be saved.")
            }
        }
        var localRows: [(ImportHistorySource, PiHistoryBatch)] = []
        var engineSources: [ImportHistorySource] = []
        for profile in historyTargets {
            guard let batch = batches[profile.folder], batch.readable,
                  let folder = result.profiles.folders[profile.folder] else {
                failures.append("History unavailable for " + profile.name)
                continue
            }
            let target = store.profiles.first { $0.directoryName == folder }?.id
            guard folder == "Default" || target != nil else {
                failures.append("Skipped unavailable history destination for " + profile.name)
                continue
            }
            let mapped = ImportHistorySource(folder: profile.folder, profile: target)
            if browserFolders.contains(profile.folder) { engineSources.append(mapped) }
            localRows.append((mapped, batch))
        }
        if !localRows.isEmpty || !selection.commandBarPicks.isEmpty {
            do {
                let counts = try PiLearningImport.apply(localRows, picks: selection.commandBarPicks, in: store)
                if firstRun { reviewedTopSites = PiHistoryBatch.pinSuggestions(localRows.map(\.1)) }
                canUndoLearning = PiLearningImport.available
                undoLearningMessage = nil
                if let i = categories.firstIndex(where: { $0.id == "history" }) {
                    categories[i].detail = "\(counts.typed) typed · \(counts.visited) recent · \(engineSources.count) browser files"
                }
                if let i = categories.firstIndex(where: { $0.id == "ranking" }) {
                    categories[i].detail = "\(counts.picks) new choices"
                }
                if counts.retained > 0 { failures.append("Skipped \(counts.retained) rows to keep existing history.") }
            } catch { failures.append("Could not save local suggestions.") }
        }
        let eventSources = localRows.compactMap { target, batch in batch.timeline.map { (target.profile, $0) } }
        readingVisits = !eventSources.isEmpty
        visitsFailed = false
        browserPending = engineSources.count
        browserFailed = 0
        browserAdded = 0
        browserOutcomes.removeAll()
        if let source {
            for target in engineSources {
                let name = browserTarget(target.profile)
                let report: @MainActor (Int) -> Void = { [weak self] count in
                    guard let self else { return }
                    self.browserPending = max(0, self.browserPending - 1)
                    if count == WholeHistoryHandoff.stopped {
                        self.browserOutcomes.append(name + " · Removed from the queue")
                    } else if count == WholeHistoryHandoff.revoked {
                        self.browserOutcomes.append(name + " · Stopped. Pages already sent to Chromium may remain.")
                    } else if count < 0 {
                        self.browserFailed += 1
                        self.browserOutcomes.append(name + " · Failed. Review this profile again to retry.")
                    } else {
                        self.browserAdded += count
                        self.browserOutcomes.append(name + " · Chromium added \(count) pages")
                    }
                    if let index = self.categories.firstIndex(where: { $0.id == "history" }) {
                        self.categories[index].state = self.historyTileState
                    }
                }
                if let linked {
                    // commit already published this exact job. Register the
                    // observer before starting the engine, which may reply now.
                    browserQueue.reviewedJobs[linked.job.fileName] = report
                    store.takeWholeHistory()
                } else {
                    store.queueBrowserHistory(userData: source.dataDir, sources: [target], kind: source.kind, reviewed: batches,
                                              browserResult: report)
                }
            }
        }
        favicons.reset()
        let creds = credentials, profiles = result.profiles
        Task { @MainActor in
            // Dia paces the tiles (ImportProgressController.progressUIIntervals) so
            // each category visibly lands; the sidebar work above is already done.
            for i in categories.indices {
                categories[i].state = .working
                switch categories[i].id {
                case "history":
                    for (profile, snapshot) in eventSources {
                        let name = browserTarget(profile)
                        guard profile.map({ id in store.profiles.contains { $0.id == id } }) ?? true else {
                            visitsFailed = true
                            failures.append("Visit destination unavailable.")
                            continue
                        }
                        do {
                            let added = try await PiVisitTimeline.apply(snapshot, to: profile)
                            browserOutcomes.append(name + " · \(added) dated visits added, \(snapshot.count - added) already present")
                        } catch {
                            visitsFailed = true
                            failures.append("Could not save individual visits in " + name + ". Retry this profile from Import.")
                        }
                    }
                    readingVisits = false
                    categories[i].state = historyTileState
                case "extensions":
                    await importExtensions(chosen, tile: i)
                case "passwords", "cookies":
                    // Both land in one staged file; the first tile writes it.
                    if !credentialsStaged && credentialError == nil {
                        let ok = await Task.detached(priority: .userInitiated) { CredentialImport.stage(creds, profiles: profiles) }.value
                        credentialsStaged = ok
                        if !ok { credentialError = L10n.tr("Cra could not save the imported passwords and cookies.") }
                    }
                    try? await Task.sleep(nanoseconds: 420_000_000)
                    categories[i].state = credentialsStaged ? .done : .failed
                default:
                    if categories[i].id == "spaces" { categories[i].detail = L10n.plural("%lld spaces", result.spaces) }
                    if let kind = ["tabs": ImportKind.tabs, "favorites": .favorites, "archive": .archive][categories[i].id] {
                        categories[i].detail = result.report[kind].summary
                        categories[i].report = result.report[kind]
                    }
                    try? await Task.sleep(nanoseconds: 420_000_000)
                    categories[i].state = .done
                }
            }
            // After the extensions are in: a reload drops pins of extensions Cra doesn't have.
            if installPins && !installedByImport.isEmpty { seedPinnedExtensions(profiles, selected: installedByImport) }
            finished = true
        }
    }

    /// Imported pins belong only to the selected destination. In particular
    /// Default's pins must not become the fallback for every other profile.
    private func seedPinnedExtensions(_ map: ImportProfileMap, selected: Set<String>) {
        for (folder, target) in map.folders.sorted(by: { $0.key < $1.key }) {
            // Keep the reviewed pin order. Chromium derives a new runtime ID for
            // keyless unpacked extensions when their installation path changes.
            let approved = (reviewedPins[folder] ?? []).compactMap { id -> String? in
                guard selected.contains(id), extensions.contains(where: {
                    $0.id == id && review.extensionSources(id, $0.profiles).contains(folder)
                }) else { return nil }
                return ExtensionStore.shared.entries.first { $0.id == id }?.extensionID
            }
            for id in approved {
                do { try ExtensionStore.shared.pinImported(id, inProfile: target, batch: extensionBatch) }
                catch { failures.append("An extension was installed but Pi couldn’t save its toolbar pin.") }
            }
        }
    }

    /// The Cra profiles an extension loads in: those the import put its source profiles on.
    private func targetProfiles(of ext: ImportableExtension) -> Set<String>? {
        let folders = review.extensionSources(ext.id, ext.profiles)
        let targets = Set(folders.compactMap { importedProfiles.folders[$0] })
        return targets.isEmpty || !folders.allSatisfy({ importedProfiles.folders[$0] != nil }) ? nil : targets
    }

    private func importExtensions(_ chosen: [ImportableExtension], tile i: Int) async {
        var failed: [String] = []
        let batch = UUID()
        extensionBatch = batch
        for ext in chosen {
            guard let dataDir = source?.dataDir, let profiles = targetProfiles(of: ext), let reviewed = extensionInfo[ext.id],
                  let manifest = reviewed.manifest, reviewed.compatible, !ExtensionStore.isInstalled(id: ext.id) else {
                failed.append(ext.name)
                continue
            }
            let sources = review.extensionSources(ext.id, ext.profiles)
            let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
                (try? ExtensionStore.installReviewed(ext, from: dataDir, sources: sources, targets: profiles,
                                                     manifest: manifest, batch: batch)) != nil
            }.value
            if ok { importedExtensionCount += 1; installedByImport.insert(ext.id) } else { failed.append(ext.name) }
        }
        if importedExtensionCount > 0 {
            store.settings.chromeEngine = true
            ExtensionStore.shared.noteImported(installedByImport)
        }
        categories[i].detail = L10n.plural("%lld extensions", importedExtensionCount)
        categories[i].state = failed.isEmpty ? .done : .failed
        if !failed.isEmpty { failures.append(L10n.tr("Extensions import failed for \(failed.joined(separator: ", "))")) }
    }

    /// Restarting is needed for extensions and for staged passwords and cookies.
    var needsRelaunch: Bool { importedExtensionCount > 0 || credentialsStaged }

    // MARK: Pinned tabs (Dia's PinnedTabsView)

    /// Shown unless the favorites grid already has a full row.
    var offersPinnedTabs: Bool { store.tabs(under: store.focusedSpace.favoritesContainerID).count < 4 }

    /// Dia's pre-pinnable apps (PinnedTabs/Icons/* in its Onboarding bundle).
    static let presetPins: [PinCandidate] = [
        PinCandidate(host: "mail.google.com", name: "Gmail", url: "https://mail.google.com/"),
        PinCandidate(host: "calendar.google.com", name: "Calendar", url: "https://calendar.google.com/"),
        PinCandidate(host: "app.slack.com", name: "Slack", url: "https://app.slack.com/"),
        PinCandidate(host: "notion.so", name: "Notion", url: "https://www.notion.so/"),
        PinCandidate(host: "github.com", name: "GitHub", url: "https://github.com/"),
        PinCandidate(host: "figma.com", name: "Figma", url: "https://www.figma.com/"),
        PinCandidate(host: "youtube.com", name: "YouTube", url: "https://www.youtube.com/"),
        PinCandidate(host: "open.spotify.com", name: "Spotify", url: "https://open.spotify.com/"),
        PinCandidate(host: "drive.google.com", name: "Drive", url: "https://drive.google.com/"),
        PinCandidate(host: "docs.google.com", name: "Docs", url: "https://docs.google.com/"),
        PinCandidate(host: "linear.app", name: "Linear", url: "https://linear.app/"),
        PinCandidate(host: "canva.com", name: "Canva", url: "https://www.canva.com/"),
    ]

    /// Suggestions reuse the approved recent-page rows. Reopening the browser's
    /// databases here would also inspect skipped profiles or a skipped import.
    func loadPinCandidates() {
        guard !pinsLoaded else { return }
        pinsLoaded = true
        let existing = Set(store.tabs(under: store.focusedSpace.favoritesContainerID).compactMap { $0.tab.flatMap { FaviconKey.key(for: $0.url) } })
        var seen = Set<String>()
        var out: [PinCandidate] = []
        for s in reviewedTopSites where out.count < 6 && seen.insert(s.host).inserted && !existing.contains(s.host) {
            let preset = Self.presetPins.first { $0.host == s.host }
            out.append(preset ?? PinCandidate(host: s.host, name: Self.displayName(s), url: s.url))
        }
        selectedPins = Set(out.prefix(4).map(\.host))
        for p in Self.presetPins where out.count < 12 && seen.insert(p.host).inserted { out.append(p) }
        pinIcons = [:]
        for pin in out { pinIcons[pin.host] = favicons.image(for: pin.url) }
        pinCandidates = out
    }

    private static func displayName(_ s: TopSite) -> String {
        let title = s.title.split(whereSeparator: { "|–—-·:".contains($0) }).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if !title.isEmpty && title.count <= 18 { return title }
        let base = s.host.split(separator: ".").dropLast().last.map(String.init) ?? s.host
        return base.prefix(1).uppercased() + base.dropFirst()
    }

    func togglePin(_ host: String) {
        if selectedPins.contains(host) { selectedPins.remove(host) } else { selectedPins.insert(host) }
    }

    /// Adds the picked sites to the favorites grid and moves on.
    func continueFromPinnedTabs() {
        let picked = pinCandidates.filter { selectedPins.contains($0.host) }
        if !picked.isEmpty {
            var plan = ImportPlan(source: "Onboarding")
            plan.favorites = picked.map { ImportedItem(customTitle: $0.name, pageTitle: $0.name, url: $0.url) }
            store.apply(plan, includeArchive: false, includeSettings: false)
            for p in picked { if let icon = pinIcons[p.host], let key = FaviconKey.key(for: p.url) { favicons.store(icon, forKey: key) } }
        }
        go(.personalization)
    }

    // MARK: Personalization (Dia's PersonalizationView)

    func chooseTheme(_ i: Int) {
        chosenTheme = i
        var space = store.focusedSpace
        space.theme = SpaceTheme.presets[i]
        store.updateSpace(space)
    }

    var classicLayout: Bool {
        get { store.settings.showToolbar }
        set { store.settings.showToolbar = newValue }
    }

    func continueFromPersonalization() { go(.outro) }
}

/// Dia shows the import as its own 928×544 window with no title bar.
@MainActor
final class ImportWindowController: NSWindowController, NSWindowDelegate {
    static let size = NSSize(width: 928, height: 544)
    private let model: ImportFlowModel
    /// For scenarios (#1917): the browser step's cards in order, after going to that step as Get Started does.
    func debugShowSources() -> String {
        model.step = .source
        return model.debugListedSources
    }
    /// For scenarios: the space step's preview. "pick" reads Arc, "show" goes to the space step, "folder" clicks the first
    /// pinned folder's row, "bottom" scrolls to the end and "read" only reports: the rows, and how tall they are against
    /// the room the preview's scroll view has.
    /// Background integration probes use disposable synthetic profiles only, and emit counts or built-in labels.
    private func debugLearningFixture(_ action: String) -> String {
        let env = ProcessInfo.processInfo.environment
        guard env["CRA_TEST_BACKGROUND"] == "1", env["CRA_ARC_DIR"]?.hasSuffix("/Tests/Fixtures/Arc") == true,
              let data = env["CRA_DATA_DIR"], let home = env["CFFIXED_USER_HOME"],
              URL(fileURLWithPath: home).standardizedFileURL.path.hasPrefix(URL(fileURLWithPath: data).standardizedFileURL.path + "/")
        else { return "fixture only" }
        let store = model.importStore
        if action == "learningUndo" { model.undoLearning() }
        if action == "learningState" || action == "learningUndo" {
            store.waitForSecondaryLoad()
            let typed = store.history.values.filter { $0.typedCount(in: nil) > 0 }.count
            return "pages=\(store.history.count) typed=\(typed) picks=\(store.ranking.queriesToSelected.count) undo=\(model.canUndoLearning)"
        }
        if action == "preferenceState" {
            let settings = store.settings
            let flags = ArcHabitsImport.all.map { settings[keyPath: $0.setting] ? "1" : "0" }.joined()
            return "width=\(Int(store.prefs.sidebarWidth)) toolbar=\(settings.showToolbar) full=\(settings.toolbarShowsFullURL) archive=\(settings.autoArchive.rawValue) switches=\(flags)"
        }
        if action == "providerState" {
            guard let work = store.profiles.first(where: { $0.name == "Work" }) else { return "missing Work" }
            func label(_ id: UUID?) -> String {
                let current = SearchEngines.shared.importPreview(profilePath: store.profilePath(profile: id), legacy: store.settings.searchEngine)
                return SearchEngine.allCases.first { ChromiumSearchEngine($0).keyword == current.keyword }?.label ?? "custom"
            }
            return "Default=\(label(nil)) Work=\(label(work.id))"
        }
        guard model.source == .arc, model.step == .spaces || model.step == .extensions else { return "fixture not ready" }
        if action == "learningReady" { return "ready=\(model.reviewing && !model.reviewingHistory)" }
        guard !model.reviewing else { return "in review" }
        model.selectAll(false)
        switch action {
        case "typedOnly": model.chooseHistoryPart(.typed, enabled: true)
        case "visitsOnly": model.chooseHistoryPart(.visits, enabled: true)
        case "picksOnly": model.choices.ranking = true
        case "preferenceOnly":
            guard let plan = model.plan else { return "missing plan" }
            model.choices.preferences = true
            model.review.excluded.formUnion(["toolbarShowsFullURL", "warnBeforeQuitting"])
            let audit = plan.piPreferenceAudit
            let settings = model.selection.settings
            return "unknown=\(audit.unknown) invalid=\(audit.invalid) conflicts=\(audit.conflicts) selected=\(settings.habits.count) providers=\(settings.piSearch.count)"
        case "providerWork":
            guard let work = store.profiles.first(where: { $0.name == "Work" }) else { return "missing Work" }
            let folder = "Profile 2"
            model.review.targets[folder] = .existing(work.directoryName)
            model.reviewProviders()
            guard let choice = model.searchSources[folder] else { return "missing provider" }
            model.choices.preferences = true
            model.review.excluded.formUnion(["autoArchive", "showToolbar", "toolbarShowsFullURL", "sidebarWidth"])
            model.review.excluded.formUnion(model.plan?.settings.habits.map(\.name) ?? [])
            model.review.searchSelections[folder] = choice
            return "selected=\(model.selection.settings.piSearch.count) source=\(choice.label)"
        default: break
        }
        return "selected=\(model.hasAnythingSelected)"
    }

    func debugPreview(_ action: String) -> String {
        switch action {
        case "typedOnly", "visitsOnly", "picksOnly", "learningReady", "learningState", "learningUndo", "providerWork", "providerState", "preferenceOnly", "preferenceState":
            return debugLearningFixture(action)
        case "pick": model.step = .source; model.select(.arc, arc: .all)
        case "pickSidebar":
            let env = ProcessInfo.processInfo.environment
            guard env["CRA_TEST_BACKGROUND"] == "1", env["CRA_ARC_DIR"]?.hasSuffix("/Tests/Fixtures/Arc") == true else { return "fixture only" }
            model.step = .source
            model.select(.arc)
        case "show": model.goToSpaces()
        case "pickDia":
            guard ProcessInfo.processInfo.environment["CRA_DIA_DIR"]?.hasSuffix("/Tests/Fixtures/Dia") == true else { return "fixture only" }
            model.step = .source
            model.select(.dia)
        case "all", "none", "pinsOnly", "historyOnly", "check", "review", "back", "confirmFixture":
            guard model.step == .spaces || model.step == .extensions else { return "step=\(model.step)" }
            if action == "all" || action == "none" { model.selectAll(action == "all") }
            if action == "historyOnly" { model.selectAll(false); model.chooseHistory(true) }
            if action == "pinsOnly" { model.selectAll(false); model.choices.pins = true; model.selectedSpaces = [0] }
            if action == "review" && model.hasAnythingSelected { model.reviewing = true }
            if action == "back" { model.reviewing = false }
            let picked = model.selection
            let detail = "review=\(model.reviewing) spaces=\(picked.spaces.count) tabs=\(picked.tabCount) folders=\(picked.folderCount) archive=\(picked.archive.count) history=\(model.historySelected) enabled=\(model.hasAnythingSelected)"
            let env = ProcessInfo.processInfo.environment
            let arc = model.source == .arc && env["CRA_ARC_DIR"]?.hasSuffix("/Tests/Fixtures/Arc") == true
            let dia = model.source == .dia && env["CRA_DIA_DIR"]?.hasSuffix("/Tests/Fixtures/Dia") == true
            if action == "confirmFixture", env["CRA_TEST_BACKGROUND"] == "1", arc || dia,
               model.selectedExtensions.isEmpty, model.passwordCount + model.signInCount == 0 {
                model.confirmImport()
            }
            return detail + " step=\(model.step)"
        case "folder": if let row = debugPreviewRows.first(where: { ImportFlowModel.previewChildren($0.item) != nil }) { model.togglePreviewFolder(row.id) }
        case "bottom": if let v = debugPreviewScroll, let d = v.documentView { d.scroll(NSPoint(x: 0, y: d.isFlipped ? d.frame.height : 0)) }
        default: break
        }
        guard let plan = model.plan, let i = model.previewSpace else { return "step=\(model.step) plan=none" }
        let scroll = debugPreviewScroll
        let tall = scroll?.documentView?.frame.height ?? 0, room = scroll?.contentView.bounds.height ?? 0
        return "step=\(model.step) favorites=\(model.previewFavorites(of: plan.spaces[i]).count) rows=\(debugPreviewRows.count)"
            + " tall=\(Int(tall)) room=\(Int(room)) at=\(Int(scroll?.contentView.bounds.minY ?? 0))"
    }

    private var debugPreviewRows: [ImportPreviewRow<ImportedItem>] {
        guard let plan = model.plan, let i = model.previewSpace else { return [] }
        return model.previewRows(plan.spaces[i].pinned, .pinned) + model.previewRows(plan.spaces[i].today, .today)
    }

    /// The preview's scroll view: the one in the art panel, right of the step's own list.
    private var debugPreviewScroll: NSScrollView? {
        func find(_ v: NSView) -> NSScrollView? {
            if let s = v as? NSScrollView, s.convert(s.bounds, to: nil).minX > ImportMetrics.artX { return s }
            for sub in v.subviews { if let s = find(sub) { return s } }
            return nil
        }
        return window?.contentView.flatMap(find)
    }
    /// For scenarios: the privacy step, and whether its rows' texts fit on their lines (PrivacyStep.debugRows).
    func debugShowPrivacy() -> String {
        model.step = .privacy
        return "step=\(model.step) \(PrivacyStep(model: model, c: ImportColors(dark: false)).debugRows)"
    }
    /// For scenarios (#1962): "show" goes to the default browser step, "continue" presses its Continue with nothing
    /// ticked that asks macOS (the default browser prompt, a login item change), the press that restarted the Dock, and
    /// "read" says which step is up.
    func debugDefaultBrowserStep(_ action: String) -> String {
        switch action {
        case "show": model.step = .defaultBrowser
        case "continue":
            model.setAsDefault = false
            model.launchAtLogin = LoginItemChoice()
            model.continueFromDefaultBrowser()
        default: break
        }
        return "step=\(model.step) applying=\(model.applyingSystemOptions) error=\(model.systemError ?? "none")"
    }
    private let onClosed: () -> Void

    init(store: SidebarStore, favicons: FaviconCache, firstRun: Bool,
         onFinish: @escaping (ImportOutcome) -> Void, onClosed: @escaping () -> Void) {
        self.onClosed = onClosed
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                              styleMask: firstRun ? [.titled, .fullSizeContentView] : [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = firstRun ? L10n.tr("Welcome to Cra") : L10n.tr("Import")
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(b)?.isHidden = true }
        var closeWindow: () -> Void = {}
        model = ImportFlowModel(store: store, favicons: favicons, firstRun: firstRun,
                                onClose: { closeWindow() },
                                onFinish: { outcome in closeWindow(); onFinish(outcome) })
        super.init(window: window)
        closeWindow = { [weak window] in window?.close() }
        window.delegate = self
        let host = NSHostingView(rootView: ImportFlowView(model: model))
        host.sizingOptions = []
        window.contentView = host
        // A titled window adds the title bar to the content rect; Dia's is 544 pt overall.
        window.setFrame(NSRect(origin: .zero, size: Self.size), display: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    var intro: FirstLaunchIntroPlayer? { model.intro }

    func show(over parent: NSWindow?) {
        guard let window else { return }
        if let p = parent {
            let f = p.frame
            window.setFrameOrigin(NSPoint(x: f.midX - Self.size.width / 2, y: f.midY - Self.size.height / 2))
        } else {
            window.centerOnTestScreen()
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // The intro's clock starts once its window is up, so a slow first launch doesn't eat its start.
        model.intro?.begin()
    }

    func windowWillClose(_ notification: Notification) { onClosed() }
}
