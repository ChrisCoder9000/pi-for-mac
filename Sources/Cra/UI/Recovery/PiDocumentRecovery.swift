import AppKit
import CraCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum PiDocumentRecovery {
    static func present() {
        guard let app = NSApp.delegate as? AppDelegate, let main = app.main, let parent = main.window,
              parent.attachedSheet == nil else { return }
        guard !main.isIncognito else { main.showToast("Open document recovery in a regular window"); return }
        let profile = app.store.profileID(space: main.focusedSpaceID)
        let size = NSSize(width: min(840, (parent.screen?.visibleFrame.width ?? 920) - 48),
                          height: min(590, (parent.screen?.visibleFrame.height ?? 700) - 96))
        let sheet = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                             backing: .buffered, defer: false)
        sheet.title = "Document Recovery"
        let view = PiRecoveryView(store: PiNoteStore(root: AppPaths.supportDir, profile: profile),
                                  profile: app.store.profileName(profile), sidebar: app.store, profileID: profile) { [weak sheet] in
            if let sheet { sheet.sheetParent?.endSheet(sheet) }
        }
        sheet.contentView = NSHostingView(rootView: view)
        sheet.setContentSize(size)
        parent.beginSheet(sheet)
    }

    /// Set at launch. Recovery never guesses a target from the imported title.
    static var canReconnect: (UUID) -> Bool = { _ in false }
    static var didReconnect: (UUID) -> Void = { _ in }

    /// The new UUID and each picture name are generated locally. A failed
    /// save cleans up only the fresh directory this operation created.
    static func saveBoard(_ source: PiDocumentArchive.Board, keepingIdentity: Bool = false) throws {
        var board = try source.prepared()
        if keepingIdentity { board.easel.id = source.easel.id }
        let id = board.easel.id
        let folder = EaselFiles.folder.appendingPathComponent(id.uuidString, isDirectory: true)
        let file = EaselFiles.store(id)
        guard !FileManager.default.fileExists(atPath: file.url.path) else { throw PiDocumentArchive.Failure.save }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        do {
            for (name, data) in board.pictures {
                try data.write(to: folder.appendingPathComponent(name), options: .withoutOverwriting)
            }
            guard file.saveNow(board.easel) else { throw PiDocumentArchive.Failure.save }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        EaselFiles.listChanged()
    }
}

private struct PiDocumentRow: Identifiable {
    enum Content {
        case note(PiNote)
        case board(PiDocumentArchive.Board)
        case boost(Boost)
    }
    let id = UUID()
    let content: Content
    let needsPictures: Bool
    init(_ content: Content, needsPictures: Bool = false) {
        self.content = content
        self.needsPictures = needsPictures
    }
    var title: String {
        switch content {
        case .note(let note): return note.displayTitle
        case .board(let board): return board.easel.title
        case .boost(let boost): return boost.name
        }
    }
    var icon: String {
        switch content {
        case .note: return "note.text"
        case .board: return "rectangle.on.rectangle"
        case .boost: return "paintbrush"
        }
    }
    var detail: String {
        if needsPictures { return "Preview only · Missing or invalid pictures" }
        switch content {
        case .note(let note): return "Note · \(note.body.utf8.count) bytes · \(note.pictures?.count ?? 0) pictures"
        case .board(let board): return "Easel · \(board.easel.items.count) objects · \(board.pictures.count) images"
        case .boost(let boost): return "Boost · \(boost.host)"
        }
    }
    var codeCount: Int {
        guard case .boost(let boost) = content else { return 0 }
        let held = boost.pendingSource
        let live = boost.js.utf8.count + boost.css.utf8.count + boost.zapped.joined().utf8.count
        return live + (held?.js.utf8.count ?? 0) + (held?.css.utf8.count ?? 0) + (held?.zapped.joined().utf8.count ?? 0)
    }
    func append(to archive: inout PiDocumentArchive) {
        switch content {
        case .note(let n): archive.notes.append(n)
        case .board(let b): archive.easels.append(b)
        case .boost(let b): archive.boosts.append(b)
        }
    }
    @discardableResult @MainActor func restore(to store: PiNoteStore, boostProfile: UUID?) throws -> Bool {
        switch content {
        case .note(let n):
            guard !needsPictures else { throw PiDocumentArchive.Failure.missing }
            try PiDocumentArchive.validateNote(n)
            return try store.recoverCopy(n)
        case .board(let b): try PiDocumentRecovery.saveBoard(b)
        case .boost(let b): try BoostStore.profile(boostProfile).recoverAppearance(b)
        }
        return true
    }
}

@MainActor
private struct PiRecoveryView: View {
    let store: PiNoteStore
    let profile: String
    let sidebar: SidebarStore
    let profileID: UUID?
    let close: () -> Void
    @State private var rows = [PiDocumentRow]()
    @State private var sourceFiles = [URL]()
    @State private var selected = Set<UUID>()
    @State private var inspected: UUID?
    @State private var restored = Set<UUID>()
    @State private var issues = [String]()
    @State private var local = false
    @State private var busy = false
    @State private var status = ""
    @State private var confirm = false
    @State private var reconnect = Set<UUID>()
    @State private var boostTargets: [UUID: BoostTarget] = [:]
    private struct BoostTarget: Hashable { let profileID: UUID? }

    private func destination(_ row: PiDocumentRow) -> BoostTarget {
        boostTargets[row.id] ?? BoostTarget(profileID: profileID)
    }

    @ViewBuilder private func targetPicker(_ row: PiDocumentRow) -> some View {
        if !local, case .board(let b) = row.content, PiDocumentRecovery.canReconnect(b.easel.id) {
            Toggle("Reconnect missing sidebar Easel", isOn: Binding(get: { reconnect.contains(row.id) }, set: { on in
                if on { reconnect.insert(row.id) } else { reconnect.remove(row.id) }
            })).disabled(row.needsPictures || restored.contains(row.id))
        }
        if !local, case .boost = row.content {
            Picker("Add to profile", selection: Binding(get: { destination(row) }, set: { boostTargets[row.id] = $0 })) {
                Text(verbatim: sidebar.profileName(nil)).tag(BoostTarget(profileID: nil))
                ForEach(sidebar.profiles) { p in
                    Text(verbatim: p.name).tag(BoostTarget(profileID: p.id))
                }
            }.disabled(row.needsPictures || restored.contains(row.id))
        }
    }

    private var chosen: [PiDocumentRow] { rows.filter { selected.contains($0.id) } }
    private var focused: PiDocumentRow? { rows.first { $0.id == inspected } }

    private func show(_ batch: PiDocumentReader.Batch, local: Bool) {
        self.local = local
        let data = batch.documents
        rows = data.notes.enumerated().map { index, note in
            PiDocumentRow(.note(note), needsPictures: batch.notesAwaitingPictures.contains(index))
        }
        rows.append(contentsOf: data.easels.map { PiDocumentRow(.board($0)) })
        rows.append(contentsOf: data.boosts.map { PiDocumentRow(.boost($0)) })
        inspected = rows.first?.id
        selected.removeAll()
        restored.removeAll()
        reconnect.removeAll()
        boostTargets.removeAll()
        issues = batch.issues
        status = rows.isEmpty ? "No supported documents found." : "\(rows.count) documents available"
        if !batch.notesAwaitingPictures.isEmpty {
            let count = batch.notesAwaitingPictures.count
            status = "\(rows.count - count) available · \(count) preview only. Add the missing pictures or choose a complete backup."
        }
        busy = false
    }

    private func chooseFiles(addPictures: Bool = false) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.resolvesAliases = false
        panel.prompt = "Preview"
        if addPictures {
            panel.allowedContentTypes = [.image]
            panel.message = "Select pictures named in the Note or Easel. Pi will rebuild the preview and clear the selection."
        } else {
            panel.message = "Select Pi backups, Markdown, plain text or document JSON. Loose Note or Easel pictures can be selected here or added separately."
        }
        panel.begin { response in
            guard response == .OK else { return }
            let urls = addPictures ? sourceFiles + panel.urls.filter { !sourceFiles.contains($0) } : panel.urls
            sourceFiles = urls
            busy = true
            Task {
                let batch = await Task.detached(priority: .userInitiated) { PiDocumentReader.read(urls) }.value
                show(batch, local: false)
            }
        }
    }

    private func listLocal() {
        sourceFiles.removeAll()
        busy = true
        let noteStore = store
        let folder = EaselFiles.folder
        let boards = EaselFiles.all().map { EaselFiles.current($0.id) }
        let boosts = BuiltInBoosts.saved(BoostStore.profile(profileID).boosts)
        Task {
            let batch = await Task.detached(priority: .userInitiated) {
                var batch = PiDocumentReader.Batch()
                do {
                    let index = try noteStore.index()
                    batch.documents.notes = index.entries
                    if index.damaged > 0 { batch.issues.append("\(index.damaged) unreadable Notes skipped.") }
                    if index.recovered > 0 { batch.issues.append("\(index.recovered) Notes use their previous readable revision.") }
                } catch { batch.issues.append(error.localizedDescription) }
                batch.documents.boosts = boosts
                var size = 0
                for easel in boards {
                    do {
                        let board = try PiDocumentArchive.Board.read(easel, folder: folder)
                        size += board.pictures.values.reduce(0) { $0 + $1.count }
                        guard size <= PiDocumentArchive.maxBytes else { throw PiDocumentArchive.Failure.size }
                        batch.documents.easels.append(board)
                    } catch { batch.issues.append(easel.title + " — " + error.localizedDescription) }
                }
                return batch
            }.value
            show(batch, local: true)
        }
    }

    private func export() {
        var archive = PiDocumentArchive()
        for row in chosen { row.append(to: &archive) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Pi Documents.json"
        panel.allowedContentTypes = [.json]
        panel.message = "This unencrypted backup includes selected text, original images, links and Boost source code. Keep it private."
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            busy = true
            let snapshot = archive
            Task {
                do {
                    try await Task.detached(priority: .userInitiated) {
                        let data = try snapshot.encoded()
                        try data.write(to: url, options: .atomic)
                    }.value
                    status = "Backup saved. Open it with Choose files to preview or restore."
                } catch { status = error.localizedDescription }
                busy = false
            }
        }
    }

    private func restore() {
        var failures = [String]()
        var existing = 0
        let pending = chosen.filter { !restored.contains($0.id) }
        for row in pending {
            do {
                let target = destination(row).profileID
                if case .boost = row.content, let target, sidebar.profile(target) == nil {
                    failures.append(row.title + " — Choose an existing profile for this Boost.")
                    continue
                }
                if case .board(let board) = row.content, reconnect.contains(row.id) {
                    let id = board.easel.id
                    guard PiDocumentRecovery.canReconnect(id) else { throw PiDocumentArchive.Failure.save }
                    try PiDocumentRecovery.saveBoard(board, keepingIdentity: true)
                    PiDocumentRecovery.didReconnect(id)
                } else {
                    if try !row.restore(to: store, boostProfile: target) { existing += 1 }
                }
                restored.insert(row.id)
                selected.remove(row.id)
            } catch { failures.append(row.title + " — " + error.localizedDescription) }
        }
        issues += failures
        status = "Added \(pending.count - failures.count - existing) copies. Kept \(existing) existing Notes. \(failures.count) failed. Look in Notes, Easels or Boosts."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Document Recovery").font(.title2.bold())
                    Text("Notes and local Boosts in \(profile)  ·  Easels across Pi").foregroundStyle(.secondary)
                }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Choose files…") { chooseFiles() }
                if !sourceFiles.isEmpty && restored.isEmpty {
                    Button("Add pictures…") { chooseFiles(addPictures: true) }
                }
                Button("Browse local library", action: listLocal)
            }.disabled(busy)
            Divider()
            if !issues.isEmpty {
                DisclosureGroup("\(issues.count) warnings and skipped items") {
                    ScrollView {
                        Text(verbatim: issues.joined(separator: "\n")).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    }.frame(maxHeight: 74)
                }.foregroundStyle(.orange)
            }
            if rows.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "doc.on.doc").font(.system(size: 44, weight: .light)).foregroundStyle(.secondary)
                    Text("Preview before restoring").font(.title3.bold())
                    Text("Open a Pi backup, a text note or a readable JSON export. Select image files alongside loose Easels. Some Arc exports can be converted. Encrypted databases and sidebar references alone cannot restore documents.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 475)
                    Text("Browse your local library to make a portable backup.").font(.callout)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    VStack(alignment: .leading) {
                        HStack {
                            Text(local ? "Local library" : "Selected files").font(.headline)
                            Spacer()
                            Button("All") { selected = Set(rows.filter { !$0.needsPictures }.map(\.id)).subtracting(restored) }
                            Button("None") { selected.removeAll() }
                        }.controlSize(.small)
                        List(rows, selection: $inspected) { row in
                            HStack {
                                Toggle(isOn: Binding(get: { selected.contains(row.id) }, set: { on in
                                    inspected = row.id
                                    if on { selected.insert(row.id) } else { selected.remove(row.id) }
                                })) { Text(verbatim: row.title) }.toggleStyle(.checkbox).labelsHidden().disabled(row.needsPictures || restored.contains(row.id))
                                Image(systemName: restored.contains(row.id) ? "checkmark.circle.fill" : row.icon)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: row.title).lineLimit(1)
                                    Text(verbatim: row.detail).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                                    if !local, case .boost = row.content {
                                        Text(verbatim: sidebar.profileName(destination(row).profileID)).font(.caption2)
                                    }
                                }
                            }.padding(.vertical, 4).tag(row.id)
                        }.listStyle(.inset)
                    }.frame(minWidth: 255, idealWidth: 325).padding(.trailing, 12)
                    ScrollView {
                        if let row = focused {
                            targetPicker(row)
                            PiRecoveryPreview(row: row).id(row.id)
                        }
                    }.frame(minWidth: 245, maxWidth: .infinity).padding(.leading, 14)
                }.frame(maxHeight: .infinity).disabled(busy)
            }
            Divider()
            Text(local ? "A Pi backup includes original images and Boost code in plain JSON. Keep the file private."
                 : "Imports add new copies. Boosts stay off. Review their code and Zap rules separately in Code. Captures open as still images. Easels follow Pi’s existing sync settings.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !status.isEmpty { Text(verbatim: status).font(.caption).textSelection(.enabled) }
            HStack {
                Button("Close", action: close).keyboardShortcut(.cancelAction)
                Spacer()
                Text("\(selected.count) selected").foregroundStyle(.secondary)
                Button("Save backup…", action: export).disabled(selected.isEmpty)
                if !local {
                    Button("Add copies…") { confirm = true }.buttonStyle(.borderedProminent).disabled(selected.isEmpty)
                }
            }.controlSize(.large).disabled(busy)
        }.padding(22)
        .alert("Add \(selected.count) copies to Pi?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Add copies", action: restore)
        } message: {
            Text("Existing documents stay unchanged. Each imported Boost stays off in its chosen profile. Review CSS, Zap rules and JavaScript in the Boost editor before using them.")
        }
    }
}

@MainActor
private struct PiRecoveryPreview: View {
    let row: PiDocumentRow
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(row.detail, systemImage: row.icon).foregroundStyle(.secondary)
            Text(verbatim: row.title).font(.title2.bold())
            switch row.content {
            case .note(let n):
                if let folder = n.originFolder {
                    Label(folder, systemImage: "folder").foregroundStyle(.secondary)
                }
                if let pictures = n.pictures {
                    ForEach(pictures.keys.sorted(), id: \.self) { name in Label(name, systemImage: "photo") }
                }
                Text(verbatim: String(n.body.prefix(25_000))).textSelection(.enabled)
                if n.body.count > 25_000 { Text("Preview limited to 25,000 characters.") }
            case .board(let board):
                Text(verbatim: board.recoverySummary).foregroundStyle(.secondary)
                if !board.pictures.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))]) {
                        ForEach(board.pictures.keys.sorted(), id: \.self) { name in
                            if let bytes = board.pictures[name], let image = try? PiDocumentArchive.Board.image(bytes) {
                                Image(decorative: image.preview, scale: 1).resizable().scaledToFit().frame(maxHeight: 140)
                            }
                        }
                    }
                }
                ForEach(board.easel.items.prefix(100)) { item in
                    switch item.kind {
                    case .text(let s, _): Text(verbatim: String(s.prefix(1500)))
                    case .capture(let c): Text(verbatim: "Capture · " + c.url)
                    case .link(let link): Text(verbatim: "Link · " + link.url)
                    case .image: Text(verbatim: item.altText ?? "Picture")
                    case .arrow: Text("Arrow")
                    case .rectangle: Text("Rectangle")
                    case .ellipse: Text("Ellipse")
                    case .freehand: Text("Drawing")
                    }
                }
                if board.easel.items.count > 100 { Text("Only the first 100 objects are listed.") }
            case .boost(let boost):
                Text("Brightness \(boost.brightness, specifier: "%.0f") · Contrast \(boost.contrast, specifier: "%.0f")")
                if row.codeCount > 0 {
                    Label("Code and Zap rules stay locked after import", systemImage: "lock").foregroundStyle(.orange)
                    Text("The preview below is plain text. Pi never runs it during import.").font(.caption)
                    let held = boost.pendingSource
                    let rules = (boost.zapped + (held?.zapped ?? [])).joined(separator: "\n")
                    let source = [boost.css, held?.css ?? "", rules, boost.js, held?.js ?? ""]
                        .filter { !$0.isEmpty }.joined(separator: "\n\n")
                    Text(verbatim: String(source.prefix(5000))).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    if source.count > 5000 { Text("Preview limited to 5,000 characters.") }
                } else { Text("Visual controls only") }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
