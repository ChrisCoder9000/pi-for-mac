import AppKit
import CraCore
import SwiftUI
import UniformTypeIdentifiers

/// A path read from a picked JSON file is a label, never permission to
/// inspect the path. Only an explicit file or folder pick resolves it.
struct PiMediaPlan {
    typealias Entry = DownloadList.Entry
    enum Kind: String, CaseIterable {
        case download = "Download", screenshot = "Screenshot", capture = "Capture", media = "Media"
    }
    enum Status: String {
        case local = "Available", moved = "Relocated", renamed = "Renamed", missing = "Missing"
        case remote = "Remote original unavailable", duplicate = "Duplicate", existing = "Already linked"
        case pending = "Choose local folder", unavailable = "Not available locally"
        var canAdd: Bool { self == .local || self == .renamed || self == .moved }
    }
    struct Row: Identifiable {
        let id = UUID()
        var kind: Kind
        let original: String
        var historyID: UUID?
        var date = Date()
        var chosen: URL?
        var remote = false
        var searched = false
        var name: String { (original as NSString).lastPathComponent }
    }
    struct Change {
        let before: [Entry]
        let after: [Entry]
    }
    var rows = [Row]()
    var skipped = 0
    var excluded = 0
    var readFailures = 0

    static func local(_ file: URL) -> Bool {
        guard file.isFileURL,
              let value = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey,
                  .volumeIsLocalKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              value.isRegularFile == true, value.isSymbolicLink != true, value.volumeIsLocal == true else { return false }
        return value.isUbiquitousItem != true || value.ubiquitousItemDownloadingStatus == .current
    }

    mutating func addRecords(_ data: Data) throws {
        typealias Record = [String: Any]
        let value = try JSONSerialization.jsonObject(with: data)
        var groups = [(Kind, [Record])]()
        if let list = value as? [Record] { groups.append((.download, list)) }
        if let map = value as? Record {
            for (key, kind) in [("downloads", Kind.download), ("screenshots", .screenshot),
                                ("captures", .capture), ("media", .media)] {
                if let list = map[key] as? [Record] { groups.append((kind, list)) }
                else if let paths = map[key] as? [String] { groups.append((kind, paths.map { ["path": $0] })) }
            }
        }
        guard !groups.isEmpty, groups.reduce(0, { $0 + $1.1.count }) <= 5000 else {
            throw PiDocumentArchive.Failure.unreadable
        }
        let dates = ISO8601DateFormatter()
        for (kind, list) in groups {
            for row in list {
                if row["incognito"] as? Bool == true || row["private"] as? Bool == true { skipped += 1; excluded += 1; continue }
                let location = ["path","localPath","target_path","targetPath","filePath","fileName","filename","name"]
                    .compactMap { row[$0] as? String }.first(where: { !$0.isEmpty })
                let address = row["url"] as? String ?? row["sourceURL"] as? String
                let link = location ?? address ?? ""
                let remote = link.lowercased().hasPrefix("http:") || link.lowercased().hasPrefix("https:")
                let label = remote ? (URL(string: link)?.host ?? "Remote item") : link
                guard !label.isEmpty, label.utf8.count <= 4096, !label.contains("\0") else { skipped += 1; continue }
                let date = (row["date"] as? String).flatMap(dates.date(from:)) ?? Date()
                rows.append(Row(kind: kind, original: label, date: date, remote: remote))
            }
        }
    }

    mutating func match(in folder: URL) throws {
        let info = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .volumeIsLocalKey])
        guard folder.isFileURL, info.isDirectory == true, info.isSymbolicLink != true, info.volumeIsLocal == true
        else { throw PiDocumentArchive.Failure.unsafe }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                options: [.skipsHiddenFiles])
        let names = Dictionary(files.map { ($0.lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
        for i in rows.indices where !rows[i].remote {
            if let found = rows[i].chosen, Self.local(found) { continue }
            rows[i].chosen = names[rows[i].name]
            rows[i].searched = true
        }
    }

    func states(history: [Entry]) -> [UUID: Status] {
        let current = Dictionary(history.filter { !$0.incognito }.map { ($0.path, $0.id) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>(), answer = [UUID: Status]()
        for row in rows {
            guard let file = row.chosen else { answer[row.id] = row.remote ? .remote : (row.searched ? .missing : .pending); continue }
            let path = file.standardizedFileURL.path
            if !Self.local(file) { answer[row.id] = FileManager.default.fileExists(atPath: path) ? .unavailable : .missing }
            else if let entry = current[path] { answer[row.id] = entry == row.historyID ? .existing : .duplicate }
            else if !seen.insert(path).inserted { answer[row.id] = .duplicate }
            else if row.name != file.lastPathComponent { answer[row.id] = .renamed }
            else { answer[row.id] = row.original == path ? .local : .moved }
        }
        return answer
    }

    func changes(_ selected: Set<UUID>, history: [Entry], profile: String) -> Change? {
        let status = states(history: history)
        guard !selected.isEmpty, selected.allSatisfy({ status[$0]?.canAdd == true }) else { return nil }
        var entries = history
        for row in rows where selected.contains(row.id) {
            guard let path = row.chosen?.standardizedFileURL.path else { return nil }
            if let id = row.historyID {
                guard let i = entries.firstIndex(where: { $0.id == id && !$0.incognito && $0.path == row.original }) else { return nil }
                entries[i].path = path
            } else {
                entries.append(Entry(id: UUID(), path: path, date: row.date, profile: profile))
            }
        }
        guard entries.count <= 200 else { return nil }
        return Change(before: history, after: entries)
    }
}

extension PiMediaPlan {
    func counts(selected: Set<UUID>, status: [UUID: Status]) -> PiImportCounts {
        var summary = PiImportCounts(.files)
        summary.record(.source, .failed, readFailures)
        summary.record(.files, .unsupported, skipped - excluded)
        summary.record(.files, .exclude, excluded)
        for row in rows {
            let item: PiImportCounts.Item
            switch row.kind {
            case .download: item = .downloads
            case .capture: item = .captures
            case .screenshot: item = .screenshots
            case .media: item = .media
            }
            switch status[row.id] ?? .pending {
            case .missing, .remote: summary.record(item, .unresolved)
            case .unavailable: summary.record(item, .unreadable)
            case .pending: summary.record(item, .pending)
            case .duplicate: summary.record(item, .shared)
            case .existing: summary.record(item, .existing)
            case .local, .moved, .renamed:
                summary.record(item, selected.contains(row.id) ? (row.historyID == nil ? .add : .replace) : .exclude)
            }
        }
        return summary
    }
}

@MainActor
enum PiMediaRecovery {
    static func present() {
        guard let app = NSApp.delegate as? AppDelegate, let main = app.main, let parent = main.window,
              parent.attachedSheet == nil else { return }
        guard !main.isIncognito else { main.showToast("Open file recovery in a regular window"); return }
        let sheet = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        sheet.title = "Reconnect Local Files"
        let view = PiMediaRecoveryView(profile: app.store.profileDirectoryName(space: main.focusedSpaceID)) { [weak sheet] in
            if let sheet { sheet.sheetParent?.endSheet(sheet) }
        }
        sheet.contentView = PiDocumentRecovery.sheetHost(view)
        sheet.setContentSize(NSSize(width: min(860, (parent.screen?.visibleFrame.width ?? 920) - 48),
                                    height: min(565, (parent.screen?.visibleFrame.height ?? 680) - 90)))
        parent.beginSheet(sheet)
    }
}

@MainActor
private struct PiMediaRecoveryView: View {
    let profile: String
    let close: () -> Void
    @State private var plan = PiMediaPlan()
    @State private var status = [UUID: PiMediaPlan.Status]()
    @State private var selected = Set<UUID>()
    @State private var undo: PiMediaPlan.Change?
    @State private var message = ""
    @State private var confirm = false
    private var history: DownloadHistory { .shared }

    private func refresh() {
        status = plan.states(history: history.entries)
        selected = Set(selected.filter { status[$0]?.canAdd == true })
    }

    private func choose(_ kind: PiMediaPlan.Kind? = nil, for rowID: UUID? = nil, folder: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = folder
        panel.canChooseFiles = !folder
        panel.resolvesAliases = false
        panel.allowsMultipleSelection = rowID == nil && !folder
        panel.prompt = "Preview"
        if folder { panel.message = "Match exact file names in this folder only. Use Locate for renamed files." }
        else if rowID == nil {
            switch kind {
            case .capture, .screenshot: panel.allowedContentTypes = [.image]
            case .media: panel.allowedContentTypes = [.audio,.movie,.image,.pdf]
            case nil: panel.allowedContentTypes = [.json]
            default: break
            }
        }
        panel.begin { response in
            guard response == .OK, let first = panel.urls.first else { return }
            message = ""
            do {
                if let rowID, let i = plan.rows.firstIndex(where: { $0.id == rowID }) { plan.rows[i].chosen = first }
                else if folder { try plan.match(in: first); selected.removeAll() }
                else if let kind {
                    for url in panel.urls { plan.rows.append(.init(kind: kind, original: url.path, chosen: url)) }
                } else {
                    for url in panel.urls {
                        do {
                            guard PiMediaPlan.local(url) else { throw PiDocumentArchive.Failure.unsafe }
                            try plan.addRecords(PiDocumentArchive.bytes(url, limit: 8 * 1024 * 1024))
                        } catch {
                            plan.readFailures += 1
                            message = "Could not read one or more files. Review Counts for unknown totals."
                        }
                    }
                }
            } catch { plan.readFailures += 1; message = error.localizedDescription }
            refresh()
        }
    }

    private func localHistory() {
        let included = Set(plan.rows.compactMap(\.historyID))
        for entry in history.entries where !entry.incognito && !included.contains(entry.id) && entry.path.hasPrefix("/") {
            plan.rows.append(.init(kind: .download, original: entry.path, historyID: entry.id,
                                   date: entry.date, chosen: URL(fileURLWithPath: entry.path)))
        }
        refresh()
    }

    private func apply() {
        guard let change = plan.changes(selected, history: history.entries, profile: profile),
              history.reconnect(change.after, replacing: change.before) else {
            message = "Could not apply. Check files and the 200-entry history limit. No old rows are evicted."
            refresh()
            return
        }
        message = "Updated \(selected.count) references in Library › Downloads. Undo is available here until the next change."
        undo = change
        selected.removeAll()
        refresh()
    }

    private func reverse() {
        guard let undo, history.reconnect(undo.before, replacing: undo.after) else {
            message = "History changed since recovery. No entries were overwritten."
            return
        }
        self.undo = nil
        message = "Previous records restored. Files were untouched."
        refresh()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Reconnect local files").font(.title2.bold())
            Text("Preview records and select local files. Pi adds references to Library › Downloads without moving, copying or downloading files.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Choose records…") { choose() }
                Button("Match folder…") { choose(folder: true) }.disabled(plan.rows.isEmpty)
                Button("Check Pi history", action: localHistory)
                Menu("Add files") {
                    ForEach(PiMediaPlan.Kind.allCases, id: \.self) { kind in
                        Button(kind.rawValue + "s…") { choose(kind) }
                    }
                }.fixedSize()
                Spacer()
                Button("Clear preview") { plan = PiMediaPlan(); refresh(); message = "" }
            }
            Divider()
            if plan.rows.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "folder.badge.questionmark").font(.system(size: 42, weight: .light))
                    Text("Choose download records or add individual files").font(.headline)
                    Text("A JSON list of downloads or groups named downloads, screenshots, captures and media can be matched against a folder you select. Use Locate for a renamed file. Remote originals are never fetched.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 475)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(plan.rows) { row in
                    let state = status[row.id] ?? .pending
                    HStack {
                        Toggle(isOn: Binding(get: { selected.contains(row.id) }, set: { on in
                            if on { selected.insert(row.id) } else { selected.remove(row.id) }
                        })) { Text(verbatim: row.name) }.toggleStyle(.checkbox).labelsHidden().disabled(!state.canAdd)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: row.kind.rawValue + " · " + row.name).lineLimit(1)
                            Text(verbatim: row.original).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                            if let url = row.chosen, url.path != row.original, state != .missing {
                                Text(verbatim: "→ " + url.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                            }
                        }.font(.callout).textSelection(.enabled)
                        Spacer()
                        Text(state.rawValue).font(.caption).foregroundStyle(state.canAdd ? Color.green : Color.secondary)
                        Button("Locate…") { choose(for: row.id) }.buttonStyle(.bordered)
                    }.padding(.vertical, 4)
                }.listStyle(.inset)
            }
            if !message.isEmpty { Text(verbatim: message).font(.callout) }
            if plan.skipped > 0 { Text("\(plan.skipped) private or incomplete records skipped.").font(.caption) }
            HStack {
                Button("Close", action: close).keyboardShortcut(.cancelAction)
                Button("Undo last change", action: reverse).disabled(undo == nil)
                Button("Counts…") {
                    PiImportCountReview.show(plan.counts(selected: selected, status: plan.states(history: history.entries)))
                }.disabled(plan.rows.isEmpty && plan.readFailures + plan.skipped == 0)
                Spacer()
                Button("Select available") { selected = Set(status.compactMap { $0.value.canAdd ? $0.key : nil }) }
                Button("Connect \(selected.count)…") { confirm = true }.disabled(selected.isEmpty).buttonStyle(.borderedProminent)
            }.controlSize(.large)
        }.padding(22)
        .alert("Update \(selected.count) download references?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Connect", action: apply)
        } message: { Text("Review the full paths first. Names alone cannot establish that files are the same. Only history metadata changes.") }
    }
}
