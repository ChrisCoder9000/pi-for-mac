import AppKit
import SwiftUI

/// Settings' first tab ▸ Sync: iCloud keeps the sidebar, the settings, the shortcuts and the easels the
/// same on the user's Macs (SettingsSyncService), through the iCloud Documents container, or through CloudKit records
/// (with iCloud Drive on or off) on a Mac whose "Sync through CloudKit" is on (#1670); a folder a provider syncs is the
/// other way.
/// Off, the card is one switch and "Use a folder instead…"; on, the state and Stop Syncing.
/// The same bundle backs Export… and Import… for people with one Mac.
struct SyncSection: View {
    @Environment(SettingsSyncService.self) private var sync
    @State private var importing: (URL, SyncBundleSummary)?
    @State private var notice: String?
    @State private var showsDetails = false
    @State private var showsSelection = false
    private var selected: PiSelectiveSync { PiSelectiveSync.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .sheet(isPresented: $showsSelection) { PiSelectedReview(sync: sync) }
            .sheet(isPresented: $showsDetails) { CloudSyncDetailsSheet { showsDetails = false }.environment(sync) }
            .sheet(isPresented: Binding(get: { sync.pairingPreview != nil }, set: { _ in })) {
                if let preview = sync.pairingPreview, let summary = sync.pendingChoice {
                    PiPairingReview(sync: sync, preview: preview, summary: summary)
                        .id(preview.id)
                        .interactiveDismissDisabled()
                }
            }
            .alert(L10n.tr("Import these settings?"), isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } })) {
                Button(L10n.tr("Import")) {
                    if let (url, _) = importing { sync.importBundle(from: url) { notice = $0 ?? L10n.tr("Settings imported.") } }
                }
                Button(L10n.tr("Cancel"), role: .cancel) {}
            } message: {
                if let (_, s) = importing { Text(L10n.tr("\(Self.describe(s)) Importing replaces this Mac’s sidebar, settings and shortcuts, and adds its easels without removing any of this Mac’s.")) }
            }
    }

    @ViewBuilder private var content: some View {
        SettingsHeader("Sync")
        SettingsFeatureCard {
            SettingsCardRow {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Selected folder copies").font(.system(size: 13))
                    Text(selected.message ?? (selected.job == nil ? "Choose Spaces, categories and a device alias." : "One-way copies every five minutes when data changes."))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            } trailing: {
                Button(selected.job == nil ? "Review…" : "Manage…") { showsSelection = true }
                    .piSheetFocus(presented: showsSelection)
            }
        }
        SettingsFootnote("Selected copies are one-way. For two-way folder sync, choose the same categories on both Macs. iCloud syncs regular Spaces, pinned tabs, Favorites, Easels, settings and shortcuts across Macs on this account.")
        SettingsFeatureCard {
            SettingsPlainRow(SettingsTab.syncSwitch,
                               detail: sync.iCloudAvailable
                                   ? (sync.cloudAvailability ?? .documents).switchDetail
                                   : L10n.tr("iCloud sync is unavailable."),
                               trailing: {
                Toggle(SettingsTab.syncSwitch, isOn: Binding(get: { sync.location == .iCloud }, set: { on in on ? enableICloud() : sync.disable() }))
                    .settingsSwitch().labelsHidden()
                    .disabled(!sync.iCloudAvailable)
            }) {
                // macOS doesn't tell apps which Apple Account is signed in; System Settings shows it.
                Button(L10n.tr("iCloud Settings…")) { NSWorkspace.shared.open(Self.appleAccountSettings) }
                    .help(sync.iCloudAvailable ? L10n.tr("Open Apple Account settings") : (sync.cloudAvailability?.reason ?? iCloudUnavailableReason))
            }
            // Per Mac, off by default until CloudKit is the only way (#1670, CloudKitSwitch). Takes effect at once.
            SettingsCardDivider()
            SettingsPlainRow("Sync through CloudKit",
                             detail: "Syncs even with iCloud Drive off.",
                             trailing: {
                Toggle(L10n.tr("Sync through CloudKit"), isOn: Binding(get: { sync.cloudKitSwitch.usesCloudKit }, set: { on in
                    if on {
                        guard confirm("Pi’s private CloudKit storage on the current Apple Account. Enabling sync can recreate a deleted store.", archive: true) else { return }
                    } else if sync.location == .iCloud, !confirm("iCloud Drive", archive: false) { return }
                    sync.setThroughCloudKit(on)
                }))
                    .settingsSwitch().labelsHidden()
                    .disabled(!sync.cloudKitSwitch.canChange)
            }) {
                // Wraps like the detail above it: one line cut "The signed rele…" at the window's width.
                if let note = sync.cloudKitSwitch.note {
                    Text(note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if case .folder(let path)? = sync.location {
                SettingsCardDivider()
                SettingsCardRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("Sync folder")).font(.system(size: 13))
                        Text(((sync.folder?.path ?? path) as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Text(sync.folderCategories.description)
                            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } trailing: {
                    Button(L10n.tr("Stop Syncing")) { sync.disable() }
                }
            } else if sync.location == nil {
                SettingsCardDivider()
                SettingsCardRow {
                    Text(L10n.tr("Or sync through a folder in Dropbox, OneDrive or a similar service")).font(.system(size: 13))
                } trailing: {
                    Button(L10n.tr("Use a Folder…")) { chooseFolder() }
                }
            }
            if sync.location != nil {
                SettingsCardDivider()
                SettingsCardRow {
                    Text(status).font(.system(size: 13)).foregroundStyle(sync.error == nil ? .secondary : Color.red)
                } trailing: {
                    if !sync.otherDevices.isEmpty {
                        Text(L10n.tr("Also on \(sync.otherDevices.joined(separator: ", "))")).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    // CloudKit: what the rounds did, Copy Report and Fetch Everything Again (#1670).
                    if sync.cloud != nil, sync.location == .iCloud {
                        Button(L10n.tr("Details…")) { showsDetails = true }
                            .piSheetFocus(presented: showsDetails)
                    }
                }
            }
            SettingsCardDivider()
            SettingsCardRow {
                Text("Sidebar conflicts").font(.system(size: 13))
            } trailing: {
                Button("Show Copies…") {
                    let directory = PiConflictCopies.folder
                    if FileManager.default.fileExists(atPath: directory.path) {
                        NSWorkspace.shared.open(directory)
                        notice = "Open a copy in Restore Sidebar to review Spaces and web links. These files contain private addresses. Delete copies in Finder when finished."
                    } else { notice = "No local conflict copies yet. Pi saves the edited sidebar here if a deletion overlaps an edit on another Mac." }
                }
            }
            SettingsCardDivider()
            SettingsCardRow {
                Text(L10n.tr("Settings file")).font(.system(size: 13))
            } trailing: {
                Button(L10n.tr("Export…")) { exportBundle() }
                    .disabled(sync.transferring)
                Button(L10n.tr("Import…")) { importBundle() }
                    .disabled(sync.transferring)
            }
        }
        SettingsFootnote(notice ?? "Sync is optional. Only sync to a location you trust. Logins and browsing history stay on this Mac. Stopping sync leaves existing copies at the destination.")
    }

    static let appleAccountSettings = URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings")!

    /// With iCloud Drive off, it points at Sync through CloudKit when that could turn on.
    private var iCloudUnavailableReason: String {
        sync.cloudKitSwitch.unavailableLine(hasIdentity: FileManager.default.ubiquityIdentityToken != nil)
    }

    private var status: String {
        if let error = sync.error { return error }
        if sync.awaitingDownload {
            return sync.location == .iCloud ? L10n.tr("Waiting for iCloud to download your other Mac’s sidebar…")
                : "Waiting for all selected files to arrive…"
        }
        if sync.pendingChoice != nil { return L10n.tr("Waiting for your choice") }
        // CloudKit: "Synced" only once every change here is in iCloud (CloudSyncProgress).
        if sync.location == .iCloud, let line = sync.cloudProgress?.line { return line }
        guard let date = sync.lastSync else { return L10n.tr("Not synced yet") }
        return L10n.tr("Synced \(L10n.ago(date))")
    }

    private static func describe(_ s: SyncBundleSummary) -> String {
        let when = s.writtenAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: L10n.dateLocale()))
        return L10n.tr("\(s.device) saved \(L10n.plural("%lld spaces", s.spaces)) and \(L10n.plural("%lld tabs", s.tabs)) on \(when).")
    }

    private func enableICloud() {
        guard confirm("iCloud on the current Apple Account", archive: sync.cloudKitSwitch.usesCloudKit) else { return }
        notice = nil
        if case .failed(let reason) = sync.enableICloud() { notice = reason }
    }

    private func confirm(_ destination: String, once: Bool = false, archive: Bool = false,
                         categories: SettingsSyncService.FolderCategories = .all) -> Bool {
        let alert = NSAlert()
        alert.messageText = once ? "Export a copy of your Pi data?" : "Keep this Mac in sync?"
        let scope = archive ? " and archived tabs" : ""
        let mode = once ? "Pi will write one copy. Existing Pi files there may be overwritten." :
            "Changes will transfer in both directions until you stop syncing. This may replace local data."
        alert.informativeText = """
        \(destination)

        \(sync.syncSpaceCount) regular Spaces, profile names, tab titles and addresses, Favorites, settings, shortcuts, Easels and their pictures\(scope).

        Full sync and export ignore selected-copy exclusions. A folder provider may upload files. Anyone with access may read private links, including tokens in addresses. \(mode)
        """
        if categories != .all {
            let count = categories.contains(.sidebar) ? " Includes all \(sync.syncSpaceCount) regular Spaces." : ""
            alert.informativeText = """
            \(destination)

            \(categories.description).\(count)

            Only the selected categories will transfer in both directions. Choose the same categories and parent folder on the other Mac. Different selections use separate folders. Earlier copies remain at their destinations.

            A provider can upload these files. Anyone with access can read them, including private links. Changes can replace local data.
            """
        }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: once ? "Export Copy" : "Allow Sync on This Mac")
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func folderPanel(prompt: String, message: String) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        panel.message = message
        return panel
    }

    private func chooseFolder() {
        let panel = folderPanel(prompt: L10n.tr("Sync Here"), message: "Choose a shared folder and the same categories on both Macs. Pi keeps each selection in its own folder under Pi.")
        let picker = PiFolderCategoryPicker()
        panel.accessoryView = picker.view
        panel.isAccessoryViewDisclosed = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let categories = picker.selection
        guard categories.isValid else { notice = "Select at least one category to sync."; return }
        guard confirm(SettingsSyncService.bundleFolder(in: url, categories: categories).path, categories: categories) else { return }
        notice = nil
        if case .failed(let reason) = sync.enable(folder: url, categories: categories) { notice = reason }
    }

    private func exportBundle() {
        let panel = folderPanel(prompt: L10n.tr("Export"), message: "Choose where to save a “Pi” folder with your sidebar, settings, shortcuts and Easels.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let destination = SettingsSyncService.bundleFolder(in: url).path
        guard confirm(destination, once: true) else { return }
        sync.export(to: url) { notice = $0.map { L10n.tr("Not exported: \($0)") } ?? "Exported to \(destination)." }
    }

    private func importBundle() {
        let panel = folderPanel(prompt: L10n.tr("Import"), message: "Choose the exported “Pi” folder or its parent.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        sync.summary(ofBundleIn: url) { summary in
            if let summary { importing = (url, summary) } else { notice = "This folder contains no Pi settings." }
        }
    }
}

@MainActor
private struct PiFolderCategoryPicker {
    typealias Categories = SettingsSyncService.FolderCategories
    let view: NSStackView
    let buttons: [NSButton]

    init() {
        let header = NSTextField(labelWithString: "Sync in both directions")
        header.font = .systemFont(ofSize: 13, weight: .semibold)
        buttons = Categories.choices.map { _, name in
            let check = NSButton(checkboxWithTitle: name, target: nil, action: nil)
            check.state = .on
            return check
        }
        view = NSStackView(views: [header] + buttons.map { $0 as NSView })
        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 6
        view.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        view.setFrameSize(view.fittingSize)
    }

    var selection: Categories {
        var scope = Categories()
        for ((key, _), button) in zip(Categories.choices, buttons) where button.state == .on { scope.insert(key) }
        return scope
    }
}

@MainActor private struct PiSelectedReview: View {
    let sync: SettingsSyncService
    private let service = PiSelectiveSync.shared
    @Environment(\.dismiss) private var dismiss
    @State private var choice: PiSyncScope
    @State private var preview: PiScopePayload?
    @State private var offline = false
    @State private var reading = false
    @State private var note: String?
    @State private var task: Task<Void,Never>?

    init(sync: SettingsSyncService) {
        self.sync = sync
        let scope = PiSelectiveSync.shared.job ?? PiSyncScope(deviceID: sync.deviceID, alias: sync.device,
                                                               spaces: Set(sync.scopeSidebar.spaceOrder))
        _choice = State(initialValue: scope)
    }

    private func pick() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.prompt = "Review Folder"
        if picker.runModal() == .OK { choice.destination = picker.url?.resolvingSymlinksInPath() }
    }
    private func action() {
        let snapshot = choice
        let token = preview?.fingerprint
        reading = true
        note = nil
        task = Task {
            defer { reading = false }
            do {
                if let token {
                    if offline {
                        let folder = try await service.exportOnce(snapshot, reviewed: token)
                        note = "Archive saved in " + folder.path
                    } else {
                        try await service.begin(snapshot, reviewed: token)
                    }
                    preview = nil
                } else {
                    let contents = try await service.payload(snapshot, offline: offline)
                    guard !Task.isCancelled, snapshot == choice else { return }
                    preview = contents
                }
            } catch {
                preview = nil
                note = "The selection changed or could not be read. Review it again before continuing."
            }
        }
    }

    private var scope: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                TextField("Device alias", text: $choice.alias)
                Button("Save Alias") {
                    do { try service.saveAlias(choice.alias); note = "Alias saved for future sync and exports." }
                    catch { note = "Choose a name of 1–48 characters without line breaks." }
                }
            }
            HStack {
                Button("Choose Folder…", action: pick)
                Text(choice.destination?.path ?? "No folder selected").lineLimit(2).textSelection(.enabled)
            }
            Text("Spaces and profiles").font(.headline)
            ForEach(sync.scopeStore.orderedSpaces, id: \.id) { space in
                Toggle(isOn: Binding(get: { choice.spaces.contains(space.id) }, set: { on in
                    if on { choice.spaces.insert(space.id) } else { choice.spaces.remove(space.id) }
                })) {
                    Text(space.title + "  ·  " + sync.scopeStore.profileName(space.profileID))
                }
            }
            Divider()
            Toggle("Sidebar layout · Favorites, pins and folders", isOn: $choice.sidebar)
            Toggle("Today · open web pages in selected Spaces", isOn: $choice.today)
            Toggle("Archive · web entries with a matching source Space", isOn: $choice.archive)
            Toggle("Appearance · selected Space themes and icons", isOn: $choice.appearance)
            Toggle("Notes · all text in the selected profiles", isOn: $choice.notes)
            Divider()
            Text("Across all profiles").font(.headline)
            Toggle("Shortcuts · built-in command overrides", isOn: $choice.shortcuts)
            Toggle("Easels · all boards and their saved pictures", isOn: $choice.easels)
            Toggle("Visual Boosts · disabled copies without code or Zap rules", isOn: $choice.boosts)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Selected folder copies").font(.title2.bold())
            if service.job == nil {
                Toggle("Export once as an offline archive", isOn: $offline)
                    .disabled(reading || service.busy)
                    .onChange(of: offline) { _,_ in preview = nil; note = nil }
            }
            Text(offline ? "Includes readable bookmarks, Markdown, selected original pictures and an omissions report. Use a folder outside cloud storage to keep this copy on your Mac." : "Pi saves a dated copy when selected data changes, checking every five minutes while open. A folder provider may upload these files. People with access can read page addresses, text and images.")
                .fixedSize(horizontal: false, vertical: true)
            if sync.location != nil {
                Text("Full two-way sync is also enabled. These exclusions apply only to the separate copies.").foregroundStyle(.orange)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    scope.disabled(service.job != nil || reading || service.busy)
                    if let preview {
                        Divider()
                        Text("Included in this copy").font(.headline)
                        ForEach(preview.counts.keys.sorted(), id: \.self) { key in
                            Text(key + "  ·  " + String(preview.counts[key] ?? 0))
                        }
                        if offline, let report = preview.files["Read Me.txt"] {
                            Text(String(decoding: report, as: UTF8.self)).font(.callout).textSelection(.enabled)
                        } else {
                            Text("Review the counts above. Future copies include changes and additions in the chosen categories. New Spaces stay out.")
                        }
                    }
                    Text("Open Spaces through Restore Arc Sidebar. Open Notes, Easels and styles through Import & Export Documents. Archive entries are readable JSON. Stopping leaves prior copies intact.")
                        .font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
            }
            if let message = note ?? service.message { Text(message).foregroundStyle(.secondary) }
            HStack {
                Button(service.job == nil ? "Cancel" : "Done") { task?.cancel(); dismiss() }
                    .keyboardShortcut(.cancelAction).disabled(service.busy)
                Spacer()
                if reading || service.busy { ProgressView().controlSize(.small) }
                if service.job != nil {
                    Button("Stop Copies") {
                        do { try service.stop(); choice.id = UUID(); note = nil; preview = nil }
                        catch { note = "Could not save your choice. Check local storage." }
                    }.disabled(service.busy)
                    Button("Check Now") { Task { await service.refresh() } }.disabled(service.busy)
                } else {
                    Button(preview == nil ? "Review Counts" : (offline ? "Export Archive" : "Start Folder Copies"), action: action)
                        .buttonStyle(.borderedProminent).disabled(!choice.valid || reading || service.busy)
                }
            }
        }
        .padding(24).frame(width: 580, height: 630)
        .onAppear { service.start(sync) }
        .onChange(of: choice) { _,_ in preview = nil; note = nil }
        .onDisappear { task?.cancel() }
    }
}

/// Replacement is a separate decision tied to the same snapshot as the visible counts.
private struct PiPairingReview: View {
    let sync: SettingsSyncService
    let preview: SettingsSyncService.PairingPreview
    let summary: SyncBundleSummary
    @State private var replacing: SettingsSyncService.PairingAction?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(sync.folderCategories == .all ? "Review full sync" : "Review folder sync", systemImage: "arrow.triangle.2.circlepath")
                .font(.title2.bold())
            Text("From \(summary.device) · \(summary.writtenAt.formatted(date: .abbreviated, time: .shortened))")
                .foregroundStyle(.primary.opacity(0.82))
                .lineLimit(2)
            Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 9) {
                GridRow {
                    Text("Included").gridColumnAlignment(.leading)
                    Text("This Mac")
                    Text("Incoming")
                    Text("Merged")
                }.font(.callout.weight(.semibold)).foregroundStyle(.primary.opacity(0.82))
                Divider()
                if sync.folderCategories.contains(.sidebar) {
                    row("Spaces", preview.localSpaces, preview.remoteSpaces, preview.mergedSpaces)
                    row("Tabs", preview.localTabs, preview.remoteTabs, preview.mergedTabs)
                }
                if sync.folderCategories.contains(.easels) {
                    row("Easels", preview.localEasels, preview.remoteEasels, preview.mergedEasels)
                }
                if sync.folderCategories.contains(.shortcuts) {
                    row("Custom shortcuts", preview.localShortcuts, preview.remoteShortcuts, preview.mergedShortcuts)
                }
                if sync.folderCategories != .all && sync.folderCategories.contains(.settings) {
                    GridRow {
                        Text("Browser settings")
                        Text("Included").gridCellColumns(3)
                    }
                }
            }
            .monospacedDigit()
            .padding(14)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            if sync.folderCategories == .all {
                Text("Keep Spaces from both Macs. Incoming edits to shared items and settings take priority. If both Macs customized the same shortcut, Pi keeps this Mac’s choice.")
                Text("Full sync includes all regular Spaces, even those excluded from selected copies. Notes, logins and history stay on this Mac.")
                    .foregroundStyle(.primary.opacity(0.82))
            } else {
                Text(sync.folderCategories.description)
                Text(sync.folderCategories.contains(.shortcuts)
                     ? "Only these categories transfer. This Mac’s custom shortcuts win conflicts. Notes, logins and history stay on this Mac."
                     : "Only these categories transfer. Incoming edits take priority for shared items. Notes, logins and history stay on this Mac.")
                    .foregroundStyle(.primary.opacity(0.82))
            }
            if let error = sync.error {
                Label(error, systemImage: "exclamationmark.triangle.fill").accessibilityLabel("Sync paused. \(error)")
            } else if preview.mergedShortcuts == nil {
                Label("Pi couldn’t read both shortcut files. Check them before merging.", systemImage: "exclamationmark.triangle.fill")
            }
            Divider()
            HStack {
                if sync.folderCategories == .all {
                    Menu("Replace…") {
                        Button("Replace This Mac’s Sidebar…") { replacing = .useRemote }
                        Button("Replace the Sync Folder…") { replacing = .useLocal }
                    }
                    .fixedSize()
                    .disabled(sync.pairingBusy)
                }
                Spacer()
                if sync.pairingBusy { ProgressView().controlSize(.small) }
                Button("Cancel", role: .cancel) { sync.disable() }.keyboardShortcut(.cancelAction)
                Button("Merge Both") { sync.mergeBoth(preview.id) }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.30, green: 0.24, blue: 0.82))
                    .keyboardShortcut(.defaultAction)
                    .disabled(sync.pairingBusy || preview.mergedShortcuts == nil)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 498)
        .alert(replacing == .useRemote ? "Replace this Mac’s sidebar?" : "Replace the sync folder?",
               isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }),
               presenting: replacing) { action in
            Button("Replace", role: .destructive) { sync.resolvePairing(preview.id, action) }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            Text(action == .useRemote
                 ? "Incoming Spaces, settings and shortcuts replace this Mac’s. Incoming Easels are added or updated. Spaces only on this Mac will be lost."
                 : "This Mac’s Spaces, settings, shortcuts and Easels replace the folder contents. Other Macs can lose items the next time they sync.")
        }
    }

    private func row(_ name: String, _ local: Int?, _ incoming: Int?, _ merged: Int?) -> some View {
        GridRow {
            Text(name)
            Text(local.map(String.init) ?? "—")
            Text(incoming.map(String.init) ?? "—")
            Text(merged.map(String.init) ?? "—").bold()
        }
    }
}
