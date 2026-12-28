import AppKit
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

// Restore from just one file, including the dated copies Arc left on disk.
// Discovery reads file attributes. Parsing starts only after Preview is clicked.
private struct SidebarSnapshot: Identifiable {
    let url: URL
    let modified: Date?
    var id: URL { url }
    var isCurrent: Bool { url.lastPathComponent == "StorableSidebar.json" }
    var label: String {
        if isCurrent { return "Current Arc sidebar" }
        if url.deletingLastPathComponent().standardizedFileURL == ArcImporter.supportDir.standardizedFileURL,
           let modified {
            return "Backup · " + modified.formatted(date: .abbreviated, time: .standard)
        }
        return url.lastPathComponent
    }

    var ageLabel: String {
        guard let modified else { return "Date unavailable" }
        return "Updated " + modified.formatted(date: .abbreviated, time: .shortened)
    }

    static func localFiles() -> [SidebarSnapshot] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: ArcImporter.supportDir,
                        includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])) ?? []
        return files.compactMap { file -> SidebarSnapshot? in
            guard file.lastPathComponent.hasPrefix("StorableSidebar."), file.pathExtension == "json",
                  let attrs = try? file.resourceValues(forKeys: keys),
                  attrs.isRegularFile == true, attrs.isSymbolicLink != true else { return nil }
            return SidebarSnapshot(url: file, modified: attrs.contentModificationDate)
        }.sorted { lhs, rhs in
            if lhs.isCurrent != rhs.isCurrent { return lhs.isCurrent }
            return (lhs.modified ?? .distantPast) > (rhs.modified ?? .distantPast)
        }
    }

    static func read(_ url: URL) throws -> ImportPlan {
        let attrs = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard url.isFileURL, attrs.isRegularFile == true, attrs.isSymbolicLink != true,
              let bytes = attrs.fileSize, bytes > 0, bytes <= 100 * 1024 * 1024 else {
            throw ImportError.unreadableSidebar("Arc")
        }
        let data = try Data(contentsOf: url)
        struct Conflict: Decodable {
            let piConflictFormat: Int
            let changed: [UUID]
            let document: SidebarDocument
        }
        var plan: ImportPlan
        let ext = url.pathExtension.lowercased()
        if ["md", "markdown", "html", "htm"].contains(ext) {
            plan = try PiBookmarkFile.plan(data, isHTML: ["html", "htm"].contains(ext))
        } else if let portable = try? JSONDecoder().decode(PiSpaceFile.self, from: data) {
            plan = try portable.plan()
        } else if let copy = try? JSONDecoder().decode(Conflict.self, from: data) {
            guard copy.piConflictFormat == 1, !copy.changed.isEmpty, copy.document.spaceOrder.count <= 2048,
                  Set(copy.document.spaceOrder).count == copy.document.spaceOrder.count else {
                throw ImportError.unreadableSidebar("Pi")
            }
            plan = try PiSpaceFile(copy.document).plan()
        } else {
            plan = try ArcImporter.plan(sidebar: data, archive: nil, ranking: nil, sidebarOnly: true)
        }
        guard !plan.spaces.isEmpty else { throw ImportError.unreadableSidebar("Arc") }
        let fingerprint = Data(SHA256.hash(data: data))
        plan.piSourceFile = url
        plan.piSourceHash = fingerprint
        let hash = fingerprint.base64EncodedString()
        for i in plan.spaces.indices { plan.spaces[i].piSourceID = "\(hash).\(i)" }
        return plan
    }
}

@MainActor
struct ArcRestoreSheet: View {
    static func size(firstRun: Bool, visible: CGSize) -> CGSize {
        let wide = firstRun && visible.width >= 1010 && visible.height >= 730
        return wide ? CGSize(width: min(1280, visible.width - 44), height: min(800, visible.height - 110))
                    : CGSize(width: 670, height: 534)
    }

    let firstRun: Bool
    let size: CGSize
    let destinations: [BrowserProfile]
    let defaultProfile: String
    let moreSources: () -> Void
    let revision: () -> Data?
    @State private var reviewedRevision: Data?
    let finish: (ImportPlan?, Data?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @AppStorage("PiReducedMotion") private var reduceInPi = false
    @State private var choices: [SidebarSnapshot] = []
    @State private var source: URL?
    @State private var plan: ImportPlan?
    @State private var selected = Set<Int>()
    @State private var favorites = true
    @State private var pinned = true
    @State private var today = true
    @State private var duplicates = Set<Int>()
    @State private var choosing = false
    @State private var mapping = [Int: String]()
    @State private var inspecting: Int?
    @State private var loading = false
    @State private var error: String?
    @State private var loader = ImportPlanLoader()

    private func reset() {
        loader.cancel()
        plan = nil
        error = nil
        selected = []
        mapping = [:]
        inspecting = nil
        loading = false
    }

    private func preview() {
        guard let source else { return }
        reset()
        if let index = choices.firstIndex(where: { $0.url == source }) {
            let modified = try? source.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            choices[index] = SidebarSnapshot(url: source, modified: modified)
        }
        loading = true
        loader.load({ try SidebarSnapshot.read(source) }) { result in
            loading = false
            switch result {
            case .success(let value):
                reviewedRevision = revision()
                plan = value
                let last = PiSidebarHistory.previousSources
                duplicates = Set(value.spaces.indices.filter { last.contains(value.spaces[$0].piSourceID ?? "") })
                selected = Set(value.spaces.indices).subtracting(duplicates)
            case .failure(let failure):
                if (failure as NSError).domain == NSCocoaErrorDomain,
                   (failure as NSError).code == NSFileReadNoPermissionError {
                    error = "Pi could not read this file. Choose an accessible backup or select a different source."
                } else if !FileManager.default.fileExists(atPath: source.path) {
                    error = "This file is no longer available. Choose a different source."
                } else {
                    error = "No readable Spaces found. Try a sidebar JSON, Arc Markdown or bookmarks HTML file up to 100 MB."
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 15) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high)
                .frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text(firstRun ? "Welcome to Pi" : "Restore Arc Sidebar").font(.title2.bold())
                Text(firstRun ? "Restore Arc Spaces here, or import from Dia, Chrome and more below." : "Choose the Spaces and tabs you want to bring into Pi.").foregroundStyle(.secondary)
            }
        }
    }

    private var picker: some View {
        HStack(spacing: 10) {
            Picker("Sidebar", selection: $source) {
                if choices.isEmpty { Text("No local sidebar found").tag(URL?.none) }
                ForEach(choices) { choice in
                    Text(choice.label).tag(Optional(choice.url))
                }
            }
            .labelsHidden().disabled(choices.isEmpty)
            .onChange(of: source) { _, _ in reset() }
            Button("Choose File…") { choosing = true }
        }
        .controlSize(.large)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.json, .html, UTType(filenameExtension: "md") ?? .plainText, UTType(filenameExtension: "markdown") ?? .plainText]) { result in
            guard case .success(let file) = result else { return }
            if !choices.contains(where: { $0.url == file }) {
                let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                choices.insert(SidebarSnapshot(url: file, modified: modified), at: 0)
            }
            reset()
            source = file
        }
    }

    private func destination(_ i: Int, _ space: ImportedSpace) -> String {
        if let name = mapping[i] { return name.isEmpty ? defaultProfile : name }
        return space.profile?.name ?? defaultProfile
    }

    private func profileMenu(_ i: Int, _ space: ImportedSpace) -> some View {
        Menu {
            Button("Match by name") { mapping[i] = nil }
            Divider()
            Button(defaultProfile + " (default)") { mapping[i] = "" }
            ForEach(destinations) { profile in
                Button(profile.name) { mapping[i] = profile.name }
            }
        } label: {
            Text(destination(i, space)).lineLimit(1).truncationMode(.tail)
        }
        .frame(width: 132).controlSize(.small)
        .help("Destination profile. Matching by name creates a profile if it is missing.")
        .accessibilityLabel("Destination for " + space.title)
    }

    @ViewBuilder private func spaceIcon(_ space: ImportedSpace) -> some View {
        Group {
            if !space.emoji.isEmpty {
                Text(verbatim: space.emoji).font(.system(size: 17))
            } else if let symbol = space.symbol {
                SpaceSymbolImage(name: symbol, size: 16).accessibilityLabel(symbol)
            } else {
                Circle().fill(.secondary).frame(width: 7, height: 7).accessibilityLabel("No icon")
            }
        }.fixedSize().frame(minWidth: 24, minHeight: 24)
    }

    @ViewBuilder private func folderIcon(_ icon: FolderIconPick?) -> some View {
        switch icon {
        case .arc(let symbol):
            Image(nsImage: symbol.image).resizable().scaledToFit()
                .frame(width: 19, height: 19).accessibilityLabel(symbol.title)
        case .emoji(let value): Text(verbatim: value).font(.system(size: 16)).fixedSize()
        case .system(let name): Image(systemName: name).accessibilityLabel(name)
        case nil: Image(systemName: "folder").accessibilityLabel("Default folder")
        }
    }

    @ViewBuilder private func swatches(_ space: ImportedSpace, expanded: Bool) -> some View {
        if let theme = space.theme {
            HStack(spacing: 8) {
                ForEach([false, true], id: \.self) { dark in
                    let variant = theme.resolved(systemDark: dark)
                    VStack(alignment: .leading, spacing: 4) {
                        if expanded { Text(dark ? "Dark" : "Light").font(.caption.bold()) }
                        SpaceBackground(palette: variant.palette(forcedDark: dark))
                            .frame(width: expanded ? 188 : 23, height: expanded ? 46 : 20)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.secondary.opacity(0.35)))
                            .accessibilityLabel((dark ? "Dark " : "Light ") + variant.colors.joined(separator: " "))
                        if expanded {
                            Text(verbatim: variant.colors.joined(separator: "  "))
                                .font(.caption.monospaced()).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }.fixedSize(horizontal: true, vertical: false)
        }
    }

    private func warningText(_ message: String) -> some View {
        Label { Text(verbatim: message).fixedSize(horizontal: false, vertical: true) }
            icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            .font(.callout)
    }

    private func details(_ space: ImportedSpace) -> some View {
        let sp = filtered(space)
        // LazyVStack shares identity across all sections. An index of 0 for
        // both a warning and a folder can leave one of those rows blank.
        func rows(_ section: String, _ indices: Range<Int>) -> [(id: String, index: Int)] {
            indices.map { (section + String($0), $0) }
        }
        func list(_ roots: [ImportedItem], in group: String) -> [String] {
            roots.flatMap { item -> [String] in
                if item.isFolder {
                    return list(item.children, in: group + " › " + (item.customTitle ?? (item.split == nil ? "Folder" : "Split")))
                }
                let current = item.piCurrentURL.map { "   →   " + $0 } ?? ""
                return [group + "   " + (item.url ?? "Unavailable") + current]
            }
        }
        let pages = list(sp.favorites, in: "Favorite") + list(sp.pinned, in: "Pinned") + list(sp.today, in: "Today")
        return VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    HStack {
                        spaceIcon(sp)
                        Text(verbatim: sp.title.isEmpty ? "Untitled" : sp.title).font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    swatches(sp, expanded: true)
                    ForEach(rows("warning", sp.piAppearanceWarnings.indices), id: \.id) { row in
                        let j = row.index
                        warningText(sp.piAppearanceWarnings[j])
                    }
                    if !sp.piRecoveryWarnings.isEmpty {
                        Text("Recovery details").font(.subheadline.bold())
                        ForEach(rows("repair", sp.piRecoveryWarnings.indices), id: \.id) { row in
                            warningText(sp.piRecoveryWarnings[row.index])
                        }
                    }
                    let folders = sp.piFolderPreviews
                    if !folders.isEmpty { Text("Folders").font(.subheadline.bold()) }
                    ForEach(rows("folder", folders.indices), id: \.id) { row in
                        let j = row.index
                        let folder = folders[j]
                        HStack(alignment: .top) {
                            folderIcon(folder.icon).frame(minWidth: 24, minHeight: 22)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: folder.path).fixedSize(horizontal: false, vertical: true)
                                if let warning = folder.warning { warningText(warning) }
                            }
                        }
                    }
                    Text("Web pages to add").font(.subheadline.bold())
                    ForEach(rows("page", pages.indices), id: \.id) { row in
                        let j = row.index
                        Text(pages[j]).textSelection(.enabled).font(.caption).lineLimit(3)
                    }
                    ForEach(rows("skipped", sp.skipped.indices), id: \.id) { row in
                        let j = row.index
                        Text("Skipped   " + sp.skipped[j].title + " · " + sp.skipped[j].reason.text).foregroundStyle(.secondary).font(.caption)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.frame(width: 410, height: 365).padding(18)
    }

    private func spaces(_ plan: ImportPlan) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Spaces").fontWeight(.semibold)
                PiRecoveryOptions()
                if let choice = choices.first(where: { $0.url == source }) {
                    Text(choice.ageLabel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .help(choice.url.lastPathComponent)
                }
                Spacer()
                Button(selected.count == plan.spaces.count ? "Deselect All" : "Select All") {
                    selected = selected.count == plan.spaces.count ? [] : Set(plan.spaces.indices)
                }.buttonStyle(.link)
            }.padding(.horizontal, 14).padding(.vertical, 9)
            Divider()
            HStack(spacing: 18) {
                Toggle("Favorites", isOn: $favorites)
                Toggle("Pinned & folders", isOn: $pinned)
                Toggle("Today", isOn: $today)
                Spacer()
            }.toggleStyle(.checkbox).padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(plan.spaces.indices, id: \.self) { i in
                        let space = plan.spaces[i]
                        HStack(spacing: 10) {
                        Toggle(isOn: Binding(get: { selected.contains(i) }, set: { on in
                            if on { selected.insert(i) } else { selected.remove(i) }
                        })) {
                            HStack {
                                spaceIcon(space)
                                swatches(space, expanded: false)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(space.title.isEmpty ? "Untitled" : space.title).lineLimit(1)
                                    Text([space.profile?.name ?? "Default",
                                          duplicates.contains(i) ? "Added last time" : "",
                                          space.piAmbiguousFavorites ? "Unmatched Favorites omitted" : ""]
                                        .filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text("\(filtered(space).itemCount) tabs · \(favorites ? space.favorites.count : 0) favorites")
                                    .foregroundStyle(.secondary).font(.callout.monospacedDigit())
                            }.contentShape(Rectangle())
                        }.toggleStyle(.checkbox)
                        profileMenu(i, space)
                        let warnings = space.piAppearanceWarnings.count + filtered(space).piRecoveryWarnings.count + filtered(space).piFolderPreviews.compactMap(\.warning).count
                        Button { inspecting = i } label: {
                            if warnings > 0 {
                                Label("\(warnings)", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange).fixedSize()
                            } else { Image(systemName: "info.circle") }
                        }
                            .buttonStyle(.plain)
                            .help("Review theme, folders and links · \(warnings) warnings")
                            .accessibilityLabel("Review appearance and links in \(space.title), \(warnings) warnings")
                            .popover(isPresented: Binding(get: { inspecting == i }, set: { if !$0 { inspecting = nil } })) {
                                details(space)
                            }
                        }
                    }
                }.padding(14)
            }
        }
    }

    private func filtered(_ original: ImportedSpace) -> ImportedSpace {
        var item = original
        item.limitWarnings(favorites: favorites, pins: pinned, today: today)
        if !favorites { item.favorites = [] }
        if !pinned { item.pinned = [] }
        if !today { item.today = [] }
        return item
    }

    private func selection(_ plan: ImportPlan) -> ImportPlan {
        var result = plan.selecting(spaces: selected, favorites: favorites)
        result.spaces = selected.sorted().map { index in
            var space = filtered(plan.spaces[index])
            if let name = mapping[index] {
                space.profile = name.isEmpty ? nil : ImportedProfile(folder: "PiTarget-\(index)", name: name)
            }
            return space
        }
        return result
    }

    @ViewBuilder private var previewArea: some View {
        if let plan { spaces(plan) }
        else if loading { ProgressView("Reading sidebar…").controlSize(.small) }
        else {
            VStack(spacing: 10) {
                Image(systemName: error == nil ? "square.stack.3d.up" : "exclamationmark.triangle")
                    .font(.system(size: 27)).foregroundStyle(.secondary)
                Text(error ?? (source == nil ? "Choose a sidebar JSON, a dated backup, Arc Markdown or bookmarks HTML." :
                                "Preview your Spaces before adding them."))
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                if let source {
                    Text(source.lastPathComponent).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                }
            }.padding(18)
        }
    }

    private var explanation: String {
        switch source?.pathExtension.lowercased() {
        case "md", "markdown": return "Arc Markdown can mix Favorites, pins and Today tabs. Pi keeps the links in folders. Themes, archive, profiles and Easels are absent."
        case "html", "htm": return "Bookmarks import as folders in one Space. HTML loses themes, archive, profiles and Easels. It can mix pins and Favorites or omit Today tabs."
        default: return "Pi matches profiles by name and keeps existing Spaces. Review links with ⓘ and choose a destination. Sign-ins and history stay in the source browser."
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            picker
            previewArea.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
            Text(PiSidebarHistory.hasPending ? "A recovery copy is pending. Cancel and choose Undo Last Sidebar Import to review it." : explanation)
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(firstRun ? "Start Empty" : "Cancel") { finish(nil, nil) }.keyboardShortcut(.cancelAction)
                if plan != nil || error != nil {
                    Button("Counts…") {
                        var counts = PiImportCounts(.sidebar)
                        if let plan {
                            var input = plan
                            input.archive = []
                            input.archiveSkipped = []
                            counts.sidebar(input, picked: selection(input), previous: [], overflow: 0)
                        } else { counts.record(.source, .failed) }
                        PiImportCountReview.show(counts)
                    }
                }
                if plan == nil {
                    Button("Import from Another Browser…", action: moreSources)
                }
                Spacer()
                if let plan {
                    let chosen = selection(plan)
                    let skipped = chosen.spaces.reduce(0) { $0 + $1.skipped.count }
                    if skipped > 0 { Text("\(skipped) unsupported links").font(.caption).foregroundStyle(.secondary) }
                    Button(selected.count == 1 ? "Add 1 Space" : "Add \(selected.count) Spaces") {
                        finish(chosen, reviewedRevision)
                    }.keyboardShortcut(.defaultAction).disabled(selected.isEmpty || (!favorites && !pinned && !today))
                } else {
                    Button("Preview Spaces") { preview() }.keyboardShortcut(.defaultAction).disabled(loading || source == nil)
                }
            }.controlSize(.large)
        }
        .padding(24).frame(maxWidth: 820, maxHeight: 710)
    }

    var body: some View {
        ZStack {
            if firstRun && plan == nil && size.width >= 960 {
                PiWelcome(sourceAvailable: source != nil, loading: loading, error: error,
                          reducedMotion: reducedMotion || reduceInPi, picker: picker,
                          preview: preview, moreSources: moreSources, startEmpty: { finish(nil, nil) })
                    .transition(.opacity)
            } else {
                review.transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(reducedMotion || reduceInPi ? nil : .spring(response: 0.26, dampingFraction: 0.87), value: plan != nil)
        .onAppear {
            choices = SidebarSnapshot.localFiles()
            source = choices.first?.url
        }
        .onDisappear { loader.cancel() }
    }
}

// Store a local one-step checkpoint. Undo accepts a matching sidebar or an
// explicitly reviewed set of edits. Other graph changes stop the operation.
@MainActor
enum PiSidebarHistory {
    struct Receipt: Codable {
        let before: SidebarDocument
        let postHash: Data
        let sources: Set<String>
        var after: SidebarDocument?
        var archiveIDs: Set<UUID>?
        var archiveHash: Data?
        var savedAt: Date?
        var undoInProgress: Bool?
        var completedHash: Data?
        // The random queue identity only. URLs and source profile names stay
        // out of the link between the two recovery mechanisms.
        var browserJob: String?
    }

    /// One approved aggregate file permits one atomic publication. Larger
    /// imports stay on the asynchronous path rather than blocking AppKit.
    struct BrowserJob {
        let job: WholeHistoryImport.Job
        let snapshot: PiBrowserHistory
        let folder: String
        let directory: String

        @MainActor
        func matches(_ plan: ImportPlan, in store: SidebarStore) -> Bool {
            guard plan.settings.isEmpty, plan.commandBarPicks.isEmpty, plan.piReviewedArchive,
                  !plan.spaces.isEmpty || !plan.favorites.isEmpty || !plan.archive.isEmpty,
                  snapshot.count > 0, snapshot.byteCount <= 16 * 1024 * 1024,
                  plan.piDestinations[folder] == .existing(directory),
                  plan.spaces.allSatisfy({ plan.piDestinations[$0.historySource] != nil }),
                  plan.piDestinations.values.allSatisfy({ target in
                      guard case .existing(let selected) = target else { return false }
                      return selected == "Default" || store.profiles.contains { $0.directoryName == selected }
                  }) else { return false }
            if let id = job.profile { return store.profiles.contains { $0.id == id && $0.directoryName == directory } }
            return directory == "Default"
        }
    }

    static func browserJob(for plan: ImportPlan, in store: SidebarStore, profiles: [ImportedProfile],
                           parts: (String) -> Set<PiHistoryPart>, batches: [String: PiHistoryBatch]) -> BrowserJob? {
        guard profiles.count == 1, let folder = profiles.first?.folder, parts(folder) == [.browser],
              case .existing(let directory) = plan.piDestinations[folder],
              let batch = batches[folder], batch.readable, batch.typed.isEmpty, batch.visits.isEmpty,
              batch.timeline == nil, let snapshot = batch.browserSnapshot, batch.browserCount == snapshot.count else { return nil }
        let profile = store.profiles.first { $0.directoryName == directory }?.id
        let result = BrowserJob(job: WholeHistoryImport.Job(profile: profile), snapshot: snapshot, folder: folder, directory: directory)
        return result.matches(plan, in: store) ? result : nil
    }
    enum Failure: Error { case changed, missing, stale, interrupted, full, persistence }
    private static var pending: URL { SettingsSyncService.sidebarRecoveryFile }
    static var hasPending: Bool { FileManager.default.fileExists(atPath: pending.path) }
    static var available: Bool { hasPending || FileManager.default.fileExists(atPath: file.path) }
    static func discard() throws {
        for url in [file, pending] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
    private static var file: URL { AppPaths.file("pi-last-sidebar-import.json") }
    static func digest(_ document: SidebarDocument) throws -> Data {
        var d = document.forSync()
        d.spaces.sort { $0.id.uuidString < $1.id.uuidString }
        d.items.sort { $0.id.uuidString < $1.id.uuidString }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .iso8601
        let value = try JSONSerialization.jsonObject(with: encoder.encode(d))
        func stable(_ value: Any) -> Any {
            if let dict = value as? [String: Any] {
                let volatile: Set<String> = ["timeLastActiveAt", "faviconKey", "themeColor", "savedTitle", "homeTitle"]
                var fields = dict.filter { !volatile.contains($0.key) }.mapValues(stable)
                // Swift encodes [UUID: Double] as alternating key/value pairs in arbitrary order.
                if let pairs = fields["widthFactors"] as? [Any], pairs.count.isMultiple(of: 2) {
                    var weights: [String: Any] = [:]
                    for i in stride(from: 0, to: pairs.count, by: 2) {
                        if let id = pairs[i] as? String { weights[id] = pairs[i + 1] }
                    }
                    fields["widthFactors"] = weights
                }
                return fields
            }
            if let array = value as? [Any] { return array.map(stable) }
            return value
        }
        let data = try JSONSerialization.data(withJSONObject: stable(value), options: [.sortedKeys])
        return Data(SHA256.hash(data: data))
    }
    private static func read(_ source: URL? = nil) throws -> Receipt {
        let file = source ?? Self.file
        guard FileManager.default.fileExists(atPath: file.path) else { throw Failure.missing }
        return try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: file))
    }
    static var previousSources: Set<String> {
        if hasPending, let receipt = try? read(pending), receipt.after != nil { return receipt.sources }
        return (try? read().sources) ?? []
    }
    static func save(before: SidebarDocument, after: SidebarDocument, sources: Set<String>) throws {
        let receipt = Receipt(before: before.forSync(), postHash: try digest(after), sources: sources,
                              after: after.forSync(), savedAt: Date())
        try write(receipt, to: file)
    }
    private static func write(_ receipt: Receipt, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temp = file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        let fm = FileManager.default
        defer { try? fm.removeItem(at: temp) }
        guard fm.createFile(atPath: temp.path, contents: try JSONEncoder().encode(receipt),
                            attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        if fm.fileExists(atPath: file.path) { _ = try fm.replaceItemAt(file, withItemAt: temp) }
        else { try fm.moveItem(at: temp, to: file) }
    }
    /// Two independent revisions stop a delayed confirmation from applying an
    /// outdated snapshot or silently replacing changes in another window.
    static func revision(in store: SidebarStore) -> Data? {
        guard var input = try? digest(store.document) else { return nil }
        input.append(store.settings.sharedFavorites ? 1 : 0)
        // An archive edit can change the eligibility of a preview without
        // adding or removing an ID. Bind the preview to the actual records.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .iso8601
        guard let rows = try? encoder.encode(store.archive) else { return nil }
        input.append(contentsOf: SHA256.hash(data: rows))
        return Data(SHA256.hash(data: input))
    }

    static func verify(_ plan: ImportPlan, in store: SidebarStore, revision expected: Data?) throws {
        store.waitForSecondaryLoad()
        guard let expected, revision(in: store) == expected else { throw Failure.stale }
        if let source = plan.piSourceFile {
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
            guard let attrs = try? source.resourceValues(forKeys: keys), attrs.isRegularFile == true,
                  attrs.isSymbolicLink != true, let size = attrs.fileSize, size <= 100 * 1024 * 1024,
                  let data = try? Data(contentsOf: source),
                  Data(SHA256.hash(data: data)) == plan.piSourceHash else { throw Failure.stale }
        }
    }

    /// The redacted summary contains only counts and the operation state. Never
    /// include a path, title, source identifier, address or an arbitrary error.
    static func summary(_ plan: ImportPlan, overflow: Int, excluded: Int, reversible: Bool) -> String {
        let report = plan.report(includeArchive: true)
        let skipped = ImportKind.allCases.reduce(0) { $0 + report[$1].skipped.count }
        return """
        Pi import preview
        Spaces selected · \(plan.spaces.count)
        Spaces left out · \(excluded)
        \(report[.tabs].copied) selected tabs
        \(report[.favorites].copied) Favorites counted once per source list
        \(report[.archive].copied) archive entries selected
        \(overflow) entries over the archive limit
        \(skipped) unsupported entries reported
        \(plan.spaces.reduce(0) { $0 + $1.piRecoveryWarnings.count }) sidebar recovery warnings
        \(plan.settings.linkRoutes.count) routing rules selected
        Source profiles mapped · \(plan.piDestinations.count)
        \(reversible ? "Local sidebar and archive undo available" : "No single undo for this selection")
        """
    }

    /// Before mutation, check that the prior operation is settled and reserve a
    /// user-only recovery file. Tests can supply a simulated free-space count.
    static func stage(_ plan: ImportPlan, in store: SidebarStore, expected: Data?, freeBytes: Int64? = nil,
                      browser: BrowserJob? = nil) throws -> Receipt {
        try verify(plan, in: store, revision: expected)
        if hasPending {
            let old = try read(pending)
            guard old.undoInProgress != true else { throw Failure.interrupted }
            let current = try digest(store.document)
            let ids = old.archiveIDs ?? []
            let containsAdded = store.archive.contains { ids.contains($0.id) }
            guard current == (try digest(old.before)), !containsAdded else { throw Failure.interrupted }
            try FileManager.default.removeItem(at: pending)
        }
        let before = store.document.forSync()
        let receipt = Receipt(before: before, postHash: try digest(before),
                              sources: Set(plan.spaces.compactMap(\.piSourceID)), savedAt: Date(),
                              browserJob: browser?.job.fileName)
        let attrs = try FileManager.default.attributesOfFileSystem(forPath: AppPaths.supportDir.path)
        let free = freeBytes ?? (attrs[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        let needed = Int64(try JSONEncoder().encode(receipt).count) * 5 + Int64(plan.tabCount + plan.archive.count) * 4096 + 4_194_304
        guard free >= needed + (browser?.snapshot.byteCount ?? 0) else { throw Failure.full }
        try write(receipt, to: pending)
        return receipt
    }

    static func checkSidebarWrite(_ hash: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let stored = try decoder.decode(SidebarDocument.self, from: Data(contentsOf: AppPaths.file("sidebar.json")))
        guard try digest(stored) == hash else { throw Failure.persistence }
    }

    private static func archiveHash(_ rows: [ArchivedItem], ids: Set<UUID>) throws -> Data? {
        guard !ids.isEmpty else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .iso8601
        let added = rows.filter { ids.contains($0.id) }.sorted { $0.id.uuidString < $1.id.uuidString }
        return try Data(SHA256.hash(data: encoder.encode(added)))
    }

    /// Batch imports and removals rewrite archive.json as a whole. A failed
    /// disk write must not become a successful import or consume the undo copy.
    private static func checkArchiveWrite(_ rows: [ArchivedItem], verifying receipt: Receipt? = nil) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let stored = try decoder.decode([ArchivedItem].self, from: Data(contentsOf: AppPaths.file("archive.json")))
        guard stored.map(\.id) == rows.map(\.id) else { throw Failure.persistence }
        if let receipt, let ids = receipt.archiveIDs {
            guard try archiveHash(stored, ids: ids) == receipt.archiveHash else { throw Failure.persistence }
        }
    }

    /// There is no suspension point between the snapshot, apply and commit.
    /// Keep the previous undo file until the new sidebar has reached disk.
    enum CommitStep { case staged, saved, finalized, published }
    static func commit(_ plan: ImportPlan, in store: SidebarStore, expected: Data?, browser: BrowserJob? = nil,
                       afterStep: (CommitStep) -> Void = { _ in }) throws -> SidebarStore.ImportResult {
        guard plan.commandBarPicks.isEmpty, plan.settings.isEmpty,
              browser?.matches(plan, in: store) != false else { throw Failure.stale }
        let fm = FileManager.default
        let prior = browser != nil && fm.fileExists(atPath: file.path) ? try read() : nil
        let receipt = try stage(plan, in: store, expected: expected, browser: browser)
        var part: URL?
        if let browser {
            do { part = try browser.snapshot.stage(browser.job, in: AppPaths.file(WholeHistoryImport.folder), verify: true) }
            catch {
                try? fm.removeItem(at: pending)
                throw Failure.persistence
            }
        }
        defer { if let part { _ = unlink(part.path) } }
        afterStep(.staged)
        let oldArchive = store.archive
        let oldIDs = Set(oldArchive.map(\.id))
        let result = store.apply(plan, includeArchive: !plan.archive.isEmpty, includeSettings: false)
        var replaced = false
        var rollback = receipt
        do {
            let after = store.document.forSync()
            let ids = Set(store.archive.map(\.id))
            guard oldIDs.isSubset(of: ids), result.spaceIDs.count == plan.spaces.count else { throw Failure.changed }
            let added = ids.subtracting(oldIDs)
            let ready = Receipt(before: receipt.before, postHash: try digest(after), sources: receipt.sources,
                                after: after, archiveIDs: added, archiveHash: try archiveHash(store.archive, ids: added), savedAt: Date(),
                                browserJob: receipt.browserJob)
            rollback = ready
            try write(ready, to: pending)
            store.flushSaves()
            try checkSidebarWrite(ready.postHash)
            if !added.isEmpty { try checkArchiveWrite(store.archive, verifying: browser == nil ? nil : ready) }
            try write(ready, to: file)
            replaced = true
            afterStep(.saved)
            if let browser, let part {
                let saved = try read()
                guard saved.browserJob == browser.job.fileName, saved.postHash == ready.postHash,
                      saved.archiveHash == ready.archiveHash, result.profiles.folders[browser.folder] == browser.directory
                else { throw Failure.persistence }
                // Finalize the checkpoint first. A crash on either side of
                // this unlink can leave only an inert .part. The browser
                // never sees a replayable job with a pending sidebar write.
                try fm.removeItem(at: pending)
                afterStep(.finalized)
                try browser.snapshot.publish(part, as: browser.job, verify: true)
            } else {
                try? fm.removeItem(at: pending)
            }
            afterStep(.published)
            return result
        } catch {
            // A refused final rename leaves the completed receipt intact.
            // Reinstate the journal before rollback can change either file.
            if replaced && !hasPending { try write(rollback, to: pending) }
            store.replace(document: receipt.before)
            let restoreArchive = store.archive != oldArchive
            if restoreArchive { store.takeSyncedArchive(oldArchive); store.touchAfterImport() }
            store.flushSaves()
            let sidebarSaved = (try? checkSidebarWrite(receipt.postHash)) != nil
            let archiveSaved = !restoreArchive || (try? checkArchiveWrite(oldArchive)) != nil
            if replaced {
                if let prior { try write(prior, to: file) }
                else { try fm.removeItem(at: file) }
            }
            if sidebarSaved && archiveSaved { try? FileManager.default.removeItem(at: pending) }
            throw error
        }
    }

    static func message(_ error: Error) -> String {
        switch error {
        case Failure.stale: return "The selected source or Pi sidebar changed. Preview the source again."
        case Failure.interrupted: return "An earlier import did not finish. Use Undo Last Sidebar Import or review its recovery copy before continuing."
        case Failure.full: return "There is too little free disk space for a recovery copy. Free some space and try again."
        default: return "Pi could not verify the import. Check the sidebar and available storage before trying again."
        }
    }

    /// Permit unrelated renames and theme changes, while keeping graph and
    /// imported edits guarded. Reject a move, deletion or a changed shared list.
    static func restored(_ receipt: Receipt, current: SidebarDocument) throws -> SidebarDocument {
        var before = receipt.before
        var check = current.forSync()
        if let after = receipt.after {
            let oldSpaces = Dictionary(before.spaces.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            let appliedSpaces = Dictionary(after.spaces.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for i in check.spaces.indices {
                let item = check.spaces[i]
                guard let j = oldSpaces[item.id], let applied = appliedSpaces[item.id] else { continue }
                if before.spaces[j].title == applied.title {
                    before.spaces[j].title = item.title
                    check.spaces[i].title = applied.title
                }
                if before.spaces[j].theme == applied.theme {
                    before.spaces[j].theme = item.theme
                    check.spaces[i].theme = applied.theme
                }
            }
            let oldItems = Dictionary(before.items.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            let appliedItems = Dictionary(after.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for i in check.items.indices {
                let item = check.items[i]
                guard let j = oldItems[item.id], let applied = appliedItems[item.id],
                      before.items[j].title == applied.title else { continue }
                before.items[j].title = item.title
                check.items[i].title = applied.title
            }
        }
        guard try digest(check) == receipt.postHash else { throw Failure.changed }
        return before
    }

    /// A confirmation carries counts and revisions, never a copy of the
    /// sidebar. Closing a sheet after a later edit must not approve it.
    struct UndoReview: Equatable {
        fileprivate let checkpoint: Date
        fileprivate let current: Data
        fileprivate let target: Data
        let edits: Int
        let retained: Int
        let removed: Int
        let archive: Int

        var message: String {
            "Pi will keep \(edits) later edits and \(retained) imported tabs, including any related split panes and folder contents. It will remove \(removed) other imported tabs and \(archive) archive entries. This uses the local recovery copy."
        }
    }

    /// Mask only the edits that a person can explicitly choose to keep.
    /// The ordinary comparison still has to accept every other field,
    /// parent, child, profile mapping and ordering before anything changes.
    private static func selective(_ receipt: Receipt, current: SidebarDocument) throws -> (UndoReview, SidebarDocument) {
        guard let after = receipt.after, let date = receipt.savedAt, receipt.undoInProgress != true else { throw Failure.changed }
        let oldItems = Set(receipt.before.items.map(\.id))
        let oldSpaces = Set(receipt.before.spaces.map(\.id))
        let applied = Dictionary(after.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let appliedSpaces = Dictionary(after.spaces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let now = current.forSync()
        var masked = now
        var edited = Set<UUID>()
        var editedSpaces = Set<UUID>()
        for i in masked.items.indices {
            let item = masked.items[i]
            guard !oldItems.contains(item.id), let original = applied[item.id],
                  item.title != original.title else { continue }
            edited.insert(item.id)
            masked.items[i].title = original.title
        }
        for i in masked.spaces.indices {
            let space = masked.spaces[i]
            guard !oldSpaces.contains(space.id), let original = appliedSpaces[space.id],
                  space.title != original.title || space.theme != original.theme else { continue }
            editedSpaces.insert(space.id)
            masked.spaces[i].title = original.title
            masked.spaces[i].theme = original.theme
        }
        guard !edited.isEmpty || !editedSpaces.isEmpty else { throw Failure.changed }
        var result = try restored(receipt, current: masked)
        var keep = oldItems, branch = Array(edited)
        for space in now.spaces where editedSpaces.contains(space.id) {
            branch += [space.favoritesContainerID, space.pinnedContainerID, space.todayContainerID]
        }
        // Keep the entire contents of a renamed folder or Space. A renamed
        // pane keeps its split intact. Other ancestors are just containers.
        var descended = Set<UUID>()
        while let id = branch.popLast() {
            guard descended.insert(id).inserted, let item = applied[id] else { continue }
            keep.insert(id)
            branch += item.children
            var ancestor = item.parentID
            while let next = ancestor, keep.insert(next).inserted, let parent = applied[next] {
                if parent.isSplit || parent.liveFolder != nil { branch.append(next) }
                ancestor = parent.parentID
            }
        }
        let retainedRoots = keep.subtracting(oldItems)
        let retainedSpaces = now.spaces.filter { space in
            !oldSpaces.contains(space.id) && (editedSpaces.contains(space.id) ||
                retainedRoots.contains(space.pinnedContainerID) || retainedRoots.contains(space.todayContainerID) ||
                retainedRoots.contains(space.favoritesContainerID))
        }
        for space in retainedSpaces {
            keep.formUnion([space.favoritesContainerID, space.pinnedContainerID, space.todayContainerID])
        }
        result.spaces += retainedSpaces
        let spaces = Set(result.spaces.map(\.id))
        result.spaceOrder = now.spaceOrder.filter { spaces.contains($0) }
        let profiles = Set(result.spaces.compactMap(\.profileID))
        let existingProfiles = Set((result.profiles ?? []).map(\.id))
        let needed = (now.profiles ?? []).filter { profiles.contains($0.id) && !existingProfiles.contains($0.id) }
        if !needed.isEmpty { result.profiles = (result.profiles ?? []) + needed }
        let roots = Set((result.profileFavorites ?? []).map(\.containerID))
        let shared = (now.profileFavorites ?? []).filter { !roots.contains($0.containerID) && keep.contains($0.containerID) }
        if !shared.isEmpty { result.profileFavorites = (result.profileFavorites ?? []) + shared }
        // Shared Favorites can add children to a preexisting container.
        // Preserve the approved insertion order without replacing that parent.
        for i in result.items.indices {
            guard let item = applied[result.items[i].id], item.children.contains(where: retainedRoots.contains) else { continue }
            result.items[i].children = item.children.filter(keep.contains)
        }
        let added = now.items.filter { !oldItems.contains($0.id) }
        for var item in added where keep.contains(item.id) {
            item.children.removeAll { !keep.contains($0) }
            result.items.append(item)
        }
        let tabs = added.filter(\.isTab)
        let retained = tabs.filter { keep.contains($0.id) }.count
        let count = receipt.archiveIDs?.count ?? 0
        guard tabs.count > retained || count > 0 else { throw Failure.changed }
        let review = UndoReview(checkpoint: date, current: try digest(now), target: try digest(result),
                                edits: edited.count + editedSpaces.count, retained: retained, removed: tabs.count - retained, archive: count)
        return (review, result)
    }

    private static func archiveRemoval(_ receipt: Receipt, in store: SidebarStore, interrupted: Bool) throws -> Set<UUID> {
        guard let ids = receipt.archiveIDs, !ids.isEmpty else { return [] }
        let present = Set(store.archive.map(\.id))
        if interrupted, ids.isDisjoint(with: present) { return [] }
        guard ids.isSubset(of: present), let expected = receipt.archiveHash,
              try archiveHash(store.archive, ids: ids) == expected else { throw Failure.changed }
        return ids
    }

    static func reviewUndo(in store: SidebarStore) throws -> UndoReview {
        store.waitForSecondaryLoad()
        guard !hasPending else { throw Failure.interrupted }
        let receipt = try read()
        _ = try archiveRemoval(receipt, in: store, interrupted: false)
        return try selective(receipt, current: store.document).0
    }

    /// Cancel only the job published with this checkpoint. The private spool
    /// can be waiting, in flight, accepted or left over from an earlier launch.
    /// Existing URLs in Chromium never establish ownership.
    private static func stopHistory(_ receipt: Receipt, in store: SidebarStore) throws {
        guard let name = receipt.browserJob else { return }
        guard let job = WholeHistoryImport.Job(fileName: name), name == job.fileName else { throw Failure.changed }
        let queue = SidebarStore.wholeHistory
        let folder = AppPaths.file(WholeHistoryImport.folder)
        var attributes = stat()
        if lstat(folder.path, &attributes) == 0 {
            guard attributes.st_mode & S_IFMT == S_IFDIR else { throw Failure.persistence }
        } else if errno != ENOENT { throw Failure.persistence }
        if queue.queue.contains(job) {
            guard store.stopBrowserHistory(job) else { throw Failure.persistence }
        } else if queue.active == job { throw Failure.persistence }
        let source = folder.appendingPathComponent(name)
        for url in [source, source.appendingPathExtension("part"), queue.acceptedFile(job)] {
            guard unlink(url.path) == 0 || errno == ENOENT else { throw Failure.persistence }
        }
        queue.accepted.remove(job)
    }

    /// Persist the exact approved target before removing either category.
    /// An interruption may leave either document on either side of the
    /// change. A third revision is an edit and always stops resumption.
    static func undo(in store: SidebarStore, preserving approval: UndoReview? = nil,
                     afterWrite: () throws -> Void = {}) throws {
        store.waitForSecondaryLoad()
        let interrupted = hasPending
        let receipt = try read(interrupted ? pending : file)
        let current = try digest(store.document)
        var completedHash = receipt.completedHash
        if receipt.undoInProgress != true,
           !interrupted || (receipt.savedAt != nil && (try? read().savedAt) == receipt.savedAt) {
            completedHash = Data(SHA256.hash(data: try Data(contentsOf: file)))
        }
        let previous: SidebarDocument
        if let approval {
            guard !interrupted else { throw Failure.interrupted }
            let (review, result) = try selective(receipt, current: store.document)
            guard review == approval else { throw Failure.changed }
            previous = result
        } else if receipt.undoInProgress == true {
            guard interrupted, try current == receipt.postHash || current == digest(receipt.before) else { throw Failure.changed }
            previous = receipt.before
        } else if interrupted, current == (try digest(receipt.before)) {
            previous = receipt.before
        } else {
            previous = try restored(receipt, current: store.document)
        }
        let remove = try archiveRemoval(receipt, in: store, interrupted: interrupted)
        let target = try digest(previous)
        // Check for conflicting user edits before revoking anything. Retire
        // the queue before writing an undo journal that could survive a quit.
        try stopHistory(receipt, in: store)
        if receipt.undoInProgress != true && (current != target || !remove.isEmpty) {
            // A crash before the first replacement must preserve any unsaved
            // edits included in this confirmation, too.
            store.flushSaves()
            try checkSidebarWrite(current)
            if !remove.isEmpty { try checkArchiveWrite(store.archive) }
            let journal = Receipt(before: previous, postHash: current, sources: receipt.sources, archiveIDs: receipt.archiveIDs,
                                  archiveHash: receipt.archiveHash, savedAt: receipt.savedAt, undoInProgress: true,
                                  completedHash: completedHash)
            try write(journal, to: pending)
            try afterWrite()
        }
        if !remove.isEmpty {
            store.removeFromArchive(Array(remove))
            store.flushSaves()
            try checkArchiveWrite(store.archive)
            try afterWrite()
        }
        if current != target { store.replace(document: previous) }
        else if receipt.undoInProgress == true { store.save() }
        store.flushSaves()
        if current != target || receipt.undoInProgress == true {
            try checkSidebarWrite(target)
            try afterWrite()
        }
        if receipt.archiveIDs?.isEmpty == false, FileManager.default.fileExists(atPath: AppPaths.file("archive.json").path) {
            try checkArchiveWrite(store.archive)
        }
        // Remove the completed checkpoint first. A crash during cleanup
        // leaves the pending journal available for idempotent finalization.
        if let completedHash, FileManager.default.fileExists(atPath: file.path),
           Data(SHA256.hash(data: try Data(contentsOf: file))) == completedHash {
            try FileManager.default.removeItem(at: file)
        }
        if hasPending { try FileManager.default.removeItem(at: pending) }
    }

}

@MainActor
struct PiRecoveryOptions: View {
    @State private var show = false
    @State private var confirm = false
    @State private var failed = false
    var body: some View {
        Button("Recovery…") { show = true }
            .buttonStyle(.link)
            .popover(isPresented: $show) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Local recovery").font(.headline)
                    Text("Pi keeps one sidebar checkpoint on this Mac until you undo, delete it or finish another recoverable import. It contains private page addresses and titles.")
                    Text("Choose Undo Last Sidebar Import in the Pi menu. Pi preserves unrelated renames and can keep renamed imports or changed Space themes when you confirm. Moving or deleting items can prevent undo.")
                    Text("For a linked history import, undo stops the remaining batches. Chromium may finish its current batch and keeps pages it already received.")
                    Text("This does not recall changes already sent to other devices.").foregroundStyle(.secondary)
                    if PiSidebarHistory.available {
                        Text(PiSidebarHistory.hasPending ? "An import may have been interrupted." : "A recovery copy is available.").bold()
                        Button("Delete Recovery Copy…", role: .destructive) { confirm = true }
                            .alert("Delete local recovery data?", isPresented: $confirm) {
                                Button("Cancel", role: .cancel) {}
                                Button("Delete", role: .destructive) {
                                    do { try PiSidebarHistory.discard(); show = false }
                                    catch { failed = true }
                                }
                            } message: { Text("Pi will keep the current sidebar. The previous checkpoint and any interrupted import record will be permanently removed.") }
                    } else { Text("No recovery copy is saved.") }
                    if failed { Text("Pi could not delete the file.").foregroundStyle(.red) }
                }.frame(width: 350).padding(18)
            }
    }
}


extension MainWindowController {
    private func showPiRestoreIssue(_ text: String) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Restore Arc Sidebar"
        alert.informativeText = text
        alert.beginSheetModal(for: window)
    }
    func undoPiSidebarRestore() {
        do { try PiSidebarHistory.undo(in: store) }
        catch PiSidebarHistory.Failure.changed {
            guard let window, window.attachedSheet == nil,
                  let review = try? PiSidebarHistory.reviewUndo(in: store) else {
                showPiRestoreIssue("The sidebar or archive changed since the import. Pi kept your current Spaces and the local undo copy.")
                return
            }
            let alert = NSAlert()
            alert.messageText = "Keep your edits and undo the rest?"
            alert.informativeText = review.message
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: "Keep Edits and Undo").hasDestructiveAction = true
            alert.beginSheetModal(for: window) { [weak self] response in
                guard let self, response == .alertSecondButtonReturn else { return }
                do { try PiSidebarHistory.undo(in: self.store, preserving: review) }
                catch PiSidebarHistory.Failure.changed {
                    self.showPiRestoreIssue("Your sidebar or archive changed. Review the import again before undoing.")
                } catch {
                    self.showPiRestoreIssue("Pi could not complete undo. Check your storage. The recovery copy has been kept.")
                }
            }
        } catch PiSidebarHistory.Failure.missing {
            showPiRestoreIssue("There is no readable sidebar import to undo.")
        } catch { showPiRestoreIssue("Pi could not complete undo. Check your storage. The recovery copy has been kept.") }
    }
    func restoreArcSidebar(firstRun: Bool = false) {
        guard let window, window.attachedSheet == nil else { return }
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? window.frame.size
        let size = ArcRestoreSheet.size(firstRun: firstRun, visible: visible)
        let sheet = PiImportPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.titled], backing: .buffered, defer: false)
        sheet.title = firstRun ? "Welcome to Pi" : "Restore Arc Sidebar"
        sheet.contentView = NSHostingView(rootView: ArcRestoreSheet(firstRun: firstRun, size: size, destinations: store.profiles, defaultProfile: store.defaultProfileName ?? "Default", moreSources: { [weak self, weak sheet, weak window] in
            guard let self, let sheet, let window, window.attachedSheet === sheet else { return }
            window.endSheet(sheet)
            self.showImport()
        }, revision: { [weak self] in
            guard let self else { return nil }
            return PiSidebarHistory.revision(in: self.store)
        }) { [weak self, weak sheet, weak window] plan, expected in
            guard let self, let sheet, let window, window.attachedSheet === sheet else { return }
            window.endSheet(sheet)
            if let plan { self.commitSidebarPreview(plan, expected: expected) }
        })
        window.beginSheet(sheet)
    }

    func commitSidebarPreview(_ plan: ImportPlan, expected: Data?) {
        guard !plan.spaces.isEmpty else { return }
        do {
            let result = try PiSidebarHistory.commit(plan, in: store, expected: expected)
            if let id = result.spaceIDs.first { store.focusSpace(id, window: windowID) }
            CraLog.note("Arc sidebar restored: \(result.spaces) spaces, \(result.tabs) tabs")
        } catch {
            showPiRestoreIssue(PiSidebarHistory.message(error))
        }
    }
}

// Explicit portable data model. Import never deserializes a browser profile, an
// executable Boost, local file references, key bindings or a live-folder rule.
struct PiSpaceFile: Codable {
    struct Node: Codable {
        var title: String?
        var page: String = ""
        var link: String?
        var children: [Node] = []
        var orientation: SplitOrientation?
        var focus: Int?
        var weights: [Double?]?
    }
    struct Entry: Codable {
        let title: String
        let emoji: String
        let symbol: String?
        let profile: String?
        let theme: SpaceTheme
        let favorites: [Node]
        let pinned: [Node]
        let today: [Node]
    }
    var piSpaceFormat = 1
    var entries: [Entry] = []
    var omitted = 0

    static func web(_ u: String) -> Bool {
        guard u.utf8.count < 65536, let parts = URLComponents(string: u),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let domain = parts.host, !domain.isEmpty, parts.user == nil, parts.password == nil else { return false }
        return true
    }

    init(_ document: SidebarDocument) {
        let d = document.forSync()
        let nodes = Dictionary(d.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var excluded = 0
        var visited = Set<UUID>()
        var remaining = 200000
        func children(_ parent: UUID, _ today: Bool, _ depth: Int = 0) -> [Node] {
            guard depth < 32 else { excluded += 1; return [] }
            guard remaining > 0 else { excluded += 1; return [] }
            return (nodes[parent]?.children ?? []).prefix(remaining).compactMap { id -> Node? in
                remaining -= 1
                guard remaining >= 0, visited.insert(id).inserted, let item = nodes[id] else { excluded += 1; return nil }
                if let tab = item.tab {
                    let u = (today || tab.savedURL.isEmpty) ? tab.url : tab.savedURL
                    guard Self.web(u) else { excluded += 1; return nil }
                    return Node(title: item.title, page: tab.savedTitle, link: u)
                }
                guard item.isFolder || item.isSplit else { excluded += 1; return nil }
                var node = Node(title: item.title ?? item.displayTitle, children: children(id, today, depth + 1))
                if let split = item.split, node.children.count == item.children.count {
                    node.orientation = split.orientation
                    node.weights = item.children.map { split.widthFactors[$0] }
                    node.focus = split.focusTabID.flatMap { item.children.firstIndex(of: $0) }
                }
                return node
            }
        }
        for spaceID in d.spaceOrder {
            guard let s = d.spaces.first(where: { $0.id == spaceID }) else { continue }
            let profile = d.profiles?.first(where: { $0.id == s.profileID })?.name
            visited.removeAll(keepingCapacity: true)
            entries.append(Entry(title: s.title, emoji: s.emoji, symbol: s.symbol, profile: profile, theme: s.theme,
                                 favorites: children(s.favoritesContainerID, false),
                                 pinned: children(s.pinnedContainerID, false), today: children(s.todayContainerID, true)))
        }
        omitted = excluded
    }

    func plan() throws -> ImportPlan {
        let bad = ImportError.unreadableSidebar("Pi")
        guard piSpaceFormat == 1, (1...2048).contains(entries.count) else { throw bad }
        var plan = ImportPlan(source: "Pi")
        var count = 0
        func convert(_ children: [Node], _ depth: Int = 0) throws -> [ImportedItem] {
            guard depth <= 32 else { throw bad }
            return try children.map { n -> ImportedItem in
                count += 1
                guard count <= 100_000 else { throw bad }
                if let u = n.link {
                    guard Self.web(u), n.children.isEmpty, n.orientation == nil else { throw bad }
                    return ImportedItem(customTitle: n.title, pageTitle: n.page, url: u)
                }
                var value = ImportedItem(customTitle: n.title, pageTitle: n.title ?? "", isFolder: true,
                                         children: try convert(n.children, depth + 1))
                if let orientation = n.orientation, (2...4).contains(n.children.count),
                   n.children.allSatisfy({ $0.link != nil }) {
                    let weights = n.weights ?? []
                    guard weights.count == n.children.count,
                          weights.compactMap({ $0 }).allSatisfy({ $0 > 0 && $0 <= 1 }),
                          n.focus.map(n.children.indices.contains) ?? true else { throw bad }
                    value.split = ImportedSplit(orientation: orientation, widthFactors: weights, focusIndex: n.focus)
                }
                return value
            }
        }
        for (index, s) in entries.enumerated() {
            guard (1...16).contains(s.theme.colors.count), (0...1).contains(s.theme.noise),
                  (0...1).contains(s.theme.intensity) else { throw bad }
            var sp = ImportedSpace(title: s.title, emoji: s.emoji, symbol: s.symbol, theme: s.theme)
            if let profile = s.profile, !profile.isEmpty {
                sp.profile = ImportedProfile(folder: "PiSpace\(index)", name: String(profile.prefix(128)))
            }
            sp.favorites = try convert(s.favorites)
            sp.pinned = try convert(s.pinned)
            sp.today = try convert(s.today)
            plan.spaces.append(sp)
        }
        return plan
    }
}

extension MainWindowController {
    func exportPiSpaces() {
        guard let window, window.attachedSheet == nil else { return }
        let archive = PiSpaceFile(store.document)
        do {
            let plan = try archive.plan()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
            let data = try encoder.encode(archive)
            guard data.count <= 100 * 1024 * 1024 else { throw ImportError.unreadableSidebar("Pi") }
            let panel = NSSavePanel()
            panel.title = "Export Pi Spaces"
            panel.nameFieldStringValue = "Pi Spaces.json"
            panel.allowedContentTypes = [.json]
            panel.message = "\(plan.spaces.count) Spaces and \(plan.tabCount) web links including repeats across Spaces. \(archive.omitted) unsupported items omitted. This plain-text file contains titles, profiles, themes and full web addresses, including query strings. Keep it private."
            let names = NSTextField(wrappingLabelWithString: plan.spaces.map(\.title).joined(separator: "  ·  "))
            names.preferredMaxLayoutWidth = 390
            names.maximumNumberOfLines = 4
            names.sizeToFit()
            panel.accessoryView = names
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else { return }
                do { try data.write(to: url, options: .atomic) }
                catch { NSApp.presentError(error) }
            }
        } catch { NSApp.presentError(error) }
    }
}
