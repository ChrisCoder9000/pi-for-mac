import SwiftUI

struct ImportFlowView: View {
    @Bindable var model: ImportFlowModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c = ImportColors(dark: scheme == .dark)
        Group {
            if let intro = model.intro {
                // The first launch's intro over the cover (#1877): the cover's words wait under it and come in as the
                // intro's mark lands in the cover's own mark's place.
                TimelineView(.animation) { context in
                    let frame = intro.frame(at: context.date)
                    ZStack(alignment: .topLeading) {
                        c.background
                        flow(c)
                            .environment(\.coverReveal, frame.cover)
                            .disabled(frame.cover.button < 1)
                        FirstLaunchIntroView(player: intro, frame: frame, c: c)
                    }
                }
            } else {
                flow(c)
            }
        }
        .frame(width: ImportWindowController.size.width, height: ImportWindowController.size.height)
        .ignoresSafeArea()
        .animation(ReduceMotion.isOn ? nil : .easeInOut(duration: 0.18), value: model.reviewing)
        .transaction { if ReduceMotion.isOn { $0.disablesAnimations = true; $0.animation = nil } }
        // Back from System Settings with Full Disk Access on: read the picked browser again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.recheckFullDiskAccess()
        }
    }

    private func flow(_ c: ImportColors) -> some View {
        ZStack(alignment: .topLeading) {
            c.background
            if model.step == .outro {
                // Dia's RebrandOutroView fills the window: logo, then the welcome line.
                OutroStep(model: model, c: c)
                    .transition(.opacity)
            } else {
                ImportArtPanel(model: model, colors: c)
                    .frame(width: ImportWindowController.size.width - ImportMetrics.artX, height: ImportWindowController.size.height)
                    .offset(x: ImportMetrics.artX)
                    .transition(.opacity)
                Group {
                    switch model.step {
                    case .cover: CoverStep(model: model, c: c)
                    case .defaultBrowser: DefaultBrowserStep(model: model, c: c)
                    case .privacy: PrivacyStep(model: model, c: c)
                    case .source: SourceStep(model: model, c: c)
                    case .safariExport, .passwordsFile: ExportedFileStep(model: model, c: c)
                    case .unlock: UnlockStep(model: model, c: c)
                    case .spaces, .extensions:
                        if model.reviewing { PiReviewStep(model: model, c: c) }
                        else if model.step == .spaces { SpacesStep(model: model, c: c) }
                        else { ExtensionsStep(model: model, c: c) }
                    case .progress: ProgressStep(model: model, c: c)
                    case .credentialsResult: CredentialsResultStep(model: model, c: c)
                    case .pinnedTabs: PinnedTabsStep(model: model, c: c)
                    case .personalization: PersonalizationStep(model: model, c: c)
                    case .outro: EmptyView()
                    }
                }
                .frame(width: ImportMetrics.columnWidth + 2, height: ImportWindowController.size.height, alignment: .topLeading)
                .offset(x: ImportMetrics.inset)
                .id(model.step)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: model.forward ? 16 : -16)),
                                        removal: .opacity.combined(with: .offset(x: model.forward ? -16 : 16))))
            }
            if !model.firstRun && (model.step != .progress || model.finished) {
                CloseButton(c: c) { model.onClose() }
                    .offset(x: 887, y: 16)
            }
        }
        .frame(width: ImportWindowController.size.width, height: ImportWindowController.size.height)
    }
}

// MARK: - Steps

struct StepHeader: View {
    let title: String
    let subtitle: String
    let c: ImportColors
    var body: some View {
        // Dia sets these in Exposure; New York is the closest face macOS ships.
        Text(title)
            .font(.system(size: 29, weight: .regular, design: .serif))
            .tracking(-0.6)
            .foregroundStyle(c.title)
            .lineLimit(1)
            .frame(width: ImportMetrics.columnWidth, height: 36, alignment: .leading)
            .offset(y: ImportMetrics.titleTop)
        Text(subtitle)
            .font(.system(size: 15))
            .lineSpacing(2.5)
            .foregroundStyle(c.body)
            .frame(width: 431, height: 46, alignment: .topLeading)
            .offset(y: ImportMetrics.subtitleTop)
    }
}

/// Dia's NewDefaultBrowserView: its DefaultBrowserCheckboxRows (title and subtitle over the rebrand row background)
/// under a two-line title, without Dia's Add to Dock row, which restarted the Dock (#1962).
private struct DefaultBrowserStep: View {
    @Bindable var model: ImportFlowModel
    let c: ImportColors
    var body: some View {
        let system = model.system
        ZStack(alignment: .topLeading) {
            Text(L10n.tr("Fast, secure, and packed with all your browser essentials"))
                .font(.system(size: 29, weight: .regular, design: .serif))
                .tracking(-0.6)
                .foregroundStyle(c.title)
                .lineLimit(2)
                .lineSpacing(1)
                .frame(width: ImportMetrics.columnWidth, alignment: .topLeading)
                .offset(y: ImportMetrics.titleTop)
            VStack(alignment: .leading, spacing: 8) {
                SelectableRow(c: c, checked: system.isDefaultBrowser || model.setAsDefault, disabled: system.isDefaultBrowser,
                              toggle: { model.setAsDefault.toggle() }) {
                    RowTitle(title: L10n.tr("Set Cra as default browser"),
                             caption: system.isDefaultBrowser ? L10n.tr("Cra already opens your links") : L10n.tr("Open links and web pages in Cra by default"), c: c)
                }
                SelectableRow(c: c, checked: model.launchAtLogin.isOn(current: system.launchesAtLogin),
                              toggle: { model.launchAtLogin.toggle(current: system.launchesAtLogin) }) {
                    RowTitle(title: L10n.tr("Open Cra at login"), caption: L10n.tr("Automatically open Cra when you sign in"), c: c)
                }
            }
            .frame(width: ImportMetrics.columnWidth)
            .offset(y: ImportMetrics.listTop)
            if let err = model.systemError {
                Text(err).font(.system(size: 12)).foregroundStyle(.red.opacity(0.8))
                    .frame(width: ImportMetrics.columnWidth, alignment: .leading)
                    .offset(y: ImportMetrics.buttonTop - 28)
            }
            HStack(spacing: 6) {
                SecondaryButton(title: L10n.tr("Skip"), c: c) { model.continueFromDefaultBrowser(applying: false) }
                    .frame(width: 146)
                PrimaryButton(title: system.isPromptingDefault ? L10n.tr("Confirm in the macOS dialog") : L10n.tr("Continue"),
                              c: c, enabled: !model.applyingSystemOptions, width: 290) { model.continueFromDefaultBrowser() }
            }
            .frame(width: ImportMetrics.columnWidth + 2)
            .offset(x: -1, y: ImportMetrics.buttonTop)
        }
    }
}

private struct PiPendingHistory: View {
    let model: ImportFlowModel
    @State private var stopping: WholeHistoryImport.Job?
    var body: some View {
        let queue = model.browserQueue
        VStack(alignment: .leading, spacing: 6) {
            ForEach(queue.queue, id: \.self) { job in
                let working = queue.active == job
                let delayed = queue.deferred.contains(job)
                HStack {
                    Text(verbatim: model.browserTarget(job.profile) + " · " +
                         (working ? "Waiting for Chromium" : delayed ? "Retry at next launch" : "Queued history"))
                        .lineLimit(2)
                    Spacer()
                    if !working && delayed {
                        Button("Retry") { model.retryBrowserJob(job) }.disabled(queue.taking || queue.engine == nil)
                    }
                    if queue.canStop(job) { Button("Stop…") { stopping = job } }
                }
            }
            if let message = model.browserQueueWarning { Text(verbatim: message) }
        }
        .font(.caption)
        .onAppear { model.refreshBrowserQueue() }
        .alert("Stop this history import?", isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }),
               presenting: stopping) { job in
            Button("Stop Import", role: .destructive) { model.stopBrowserJob(job) }
            Button("Cancel", role: .cancel) {}
        } message: { job in
            Text("Pi will drop the remaining pages for \(model.browserTarget(job.profile)) and won’t retry them. Chromium may finish the current batch. Existing history and local suggestions stay in place.")
        }
    }
}

private struct PiLearningUndoButton: View {
    let model: ImportFlowModel
    @State private var confirm = false
    var body: some View {
        if model.canUndoLearning {
            Button("Undo Last Command Bar Import…") { confirm = true }
                .buttonStyle(.link)
                .alert("Undo imported suggestions?", isPresented: $confirm) {
                    Button("Undo Import", role: .destructive) { model.undoLearning() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Pi restores unchanged typed addresses, recent pages and learned choices. Later edits, profiles and Chromium history stay in place.")
                }
        }
        if let message = model.undoLearningMessage { Text(verbatim: message).font(.caption) }
    }
}

private struct PiExtensionUndo: View {
    let model: ImportFlowModel
    @State private var selected: ExtensionStore.ImportBatch?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.extensionImports) { batch in
                Button("Extension import · \(batch.date.formatted(date: .abbreviated, time: .shortened)) (\(batch.count))…") {
                    selected = batch
                }.buttonStyle(.link)
            }
            if model.recoveringExtensions { Text("Checking imported files…").font(.caption) }
            if let message = model.extensionRecoveryMessage { Text(verbatim: message).font(.caption) }
        }
        .disabled(model.recoveringExtensions)
        .onAppear { model.refreshExtensionImports() }
        .alert("Manage this extension import?", isPresented: Binding(get: { selected != nil }, set: {
            if !$0 { selected = nil }
        }), presenting: selected) { batch in
            Button("Undo Unchanged Copies", role: .destructive) {
                Task { await model.recoverExtensions(batch.id, forget: false) }
            }
            Button("Forget Undo Record", role: .destructive) {
                Task { await model.recoverExtensions(batch.id, forget: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Undo removes unchanged local copies and their imported pins. Restart Pi to unload them. Other import categories and Chromium data stay in place. Pi keeps this record until you undo or forget it.")
        }
    }
}

private struct SourceStep: View {
    let model: ImportFlowModel
    let c: ImportColors
    @State private var choosing: ImportSource?

    private func pick(_ source: ImportSource) {
        guard model.sources.contains(source) else { return }
        if source.kind == .arc {
            choosing = source
        } else if source.kind == .dia || source.kind == .chromium {
            if source.needsFullDiskAccess { model.select(source, chromium: PiChromiumPreview()) }
            else { choosing = source }
        } else {
            withAnimation(.easeOut(duration: 0.18)) { model.select(source) }
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            StepHeader(title: "Import from another browser",
                       subtitle: "Choose a browser on this Mac or a bookmarks file. You’ll review each category before importing.", c: c)
            let cols = [GridItem(.fixed(ImportMetrics.card.width), spacing: ImportMetrics.gap),
                        GridItem(.fixed(ImportMetrics.card.width))]
            // Three rows of cards fit, and a fourth shows its top past the soft edge, so the list reads as one that
            // scrolls (#1917).
            ImportList(bottom: 8, rise: ImportMetrics.sourceListRise) {
                VStack(alignment: .leading, spacing: 8) {
                    PiLearningUndoButton(model: model)
                    PiExtensionUndo(model: model)
                    PiPendingHistory(model: model)
                    LazyVGrid(columns: cols, alignment: .leading, spacing: ImportMetrics.gap) {
                        ForEach(model.listedSources) { s in
                            BrowserCard(source: s, model: model, c: c) { pick(s) }
                        }
                    }
                }
            }
            if model.needsFullDiskAccess, let name = model.source?.rawValue {
                HStack {
                    Text("Pi can’t read \(name). Check Full Disk Access for Pi, then reopen Pi.")
                        .font(.system(size: 12)).foregroundStyle(c.body)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Counts…") { model.saveReviewSummary() }.buttonStyle(.link)
                }.frame(width: ImportMetrics.columnWidth, height: 44, alignment: .bottomLeading)
                 .offset(y: ImportMetrics.buttonTop - 52)
            } else if let err = model.loadError {
                HStack {
                    Text(err).font(.system(size: 12)).foregroundStyle(.red.opacity(0.8)).lineLimit(2)
                    Button("Counts…") { model.saveReviewSummary() }.buttonStyle(.link)
                }.frame(width: ImportMetrics.columnWidth).offset(y: ImportMetrics.buttonTop - 34)
            }
            // A browser macOS keeps from Cra turns Continue into the way to Full Disk Access.
            let title = model.needsFullDiskAccess ? L10n.tr("Open Full Disk Access") : L10n.tr("Continue")
            let enabled = model.needsFullDiskAccess || model.canContinueFromSource
            let action = { model.needsFullDiskAccess ? model.openFullDiskAccessSettings() : model.continueFromSource() }
            if model.firstRun {
                // Dia's onboarding offers "skip the importing process" beside Continue.
                HStack(spacing: 6) {
                    SecondaryButton(title: L10n.tr("Skip"), c: c) { model.skipImport() }.frame(width: 146)
                    PrimaryButton(title: title, c: c, enabled: enabled, width: 290, action: action)
                }
                .frame(width: ImportMetrics.columnWidth + 2)
                .offset(x: -1, y: ImportMetrics.buttonTop)
            } else {
                PrimaryButton(title: title, c: c, enabled: enabled, action: action)
                    .offset(x: -1, y: ImportMetrics.buttonTop)
            }
        }
        .sheet(item: $choosing) { source in
            if source.kind == .arc {
                ArcPreviewPicker(preview: model.arcPreview, loadProfiles: {
                    ChromiumImporter.profiles(userData: source.dataDir, metadataOnly: true).map { ($0.id, $0.name) }
                }) { model.select(.arc, arc: $0) }
            } else {
                let previous = model.source == source ? model.chromiumPreview : nil
                ChromiumPreviewPicker(source: source, preview: previous ?? PiChromiumPreview()) {
                    model.select(source, chromium: $0)
                }
            }
        }
    }
}

private struct ChromiumPreviewPicker: View {
    @Environment(\.dismiss) private var dismiss
    let source: ImportSource
    @State var preview: PiChromiumPreview
    let apply: (PiChromiumPreview) -> Void
    @State private var available: [ChromiumProfile] = []
    @State private var loading = true

    private var dia: Bool { source.kind == .dia }
    private var canPreview: Bool {
        !loading && (!preview.profiles.isEmpty || (dia && preview.diaUnassigned &&
            (preview.tabs || preview.diaLegacyFavorites || preview.archive)))
    }

    private func selection(_ profile: ChromiumProfile) -> Binding<Bool> {
        Binding(get: { preview.profiles.contains(profile) }, set: { on in
            if on { preview.profiles.append(profile) }
            else { preview.profiles.removeAll { $0.id == profile.id } }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What should Pi read from \(source.name)?").font(.title2.bold())
            Text("Choose profiles and data to preview. You can review history, search engines and sign-ins separately before importing.")
                .foregroundStyle(.primary.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Profiles").font(.headline)
                Spacer()
                Button("Select All") { preview = .all(available) }
                Button("Clear All") { preview = PiChromiumPreview() }
            }.buttonStyle(.link).disabled(loading)
            if loading {
                ProgressView().controlSize(.small)
            } else if available.isEmpty {
                Text("No profile folders found.").font(.callout)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(available) { profile in
                            Toggle(profile.name == profile.id ? profile.name : "\(profile.name) · \(profile.id)",
                                   isOn: selection(profile)).lineLimit(1)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: min(112, CGFloat(available.count) * 28))
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Toggle(dia ? "Spaces, tabs and current Favorites" : "Open tabs", isOn: $preview.tabs)
                Toggle(dia ? "Legacy bookmarks" : "Bookmarks and folders", isOn: $preview.bookmarks)
                if dia {
                    Toggle("Legacy Favorites", isOn: $preview.diaLegacyFavorites)
                    Toggle("Archived tabs", isOn: $preview.archive)
                    Toggle("Include older items without a profile", isOn: $preview.diaUnassigned)
                    Text("Older Dia files can contain several profiles. Pi reads the shared file for each selected category and filters by profile. Current Spaces require approval.")
                        .font(.callout).foregroundStyle(.primary.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Website icons", isOn: $preview.icons)
                Toggle("Extensions and toolbar pins", isOn: $preview.extensions)
                Toggle("Offer password and sign-in import", isOn: $preview.signIns)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Preview \(source.name)") {
                    dismiss()
                    apply(preview)
                }.buttonStyle(.borderedProminent).tint(Color(red: 0.30, green: 0.24, blue: 0.82))
                    .keyboardShortcut(.defaultAction).disabled(!canPreview)
            }
        }
        .toggleStyle(.checkbox).padding(24).frame(width: 440)
        .task {
            let root = source.dataDir
            let profiles = await Task.detached { ChromiumImporter.profiles(userData: root, metadataOnly: true) }.value
            guard !Task.isCancelled else { return }
            let selected = preview.folders
            available = profiles
            preview.profiles = profiles.filter { selected.contains($0.id) || (selected.isEmpty && profiles.count == 1) }
            loading = false
        }
    }
}

private struct ArcPreviewPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State var preview: PiArcPreview
    let loadProfiles: @Sendable () -> [(id: String, name: String)]
    let apply: (PiArcPreview) -> Void
    @State private var profiles: [(id: String, name: String)]?

    private func selection(_ id: String) -> Binding<Bool> {
        Binding(get: { preview.profileFolders?.contains(id) == true }, set: { on in
            if on { preview.profileFolders?.insert(id) }
            else { preview.profileFolders?.remove(id) }
        })
    }

    private var waiting: Bool {
        preview.needsProfiles && (profiles == nil || preview.profileFolders?.isEmpty != false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What should Pi read from Arc?").font(.title2.bold())
            Text("Pi opens Arc’s sidebar for Spaces, tabs, Favorites and themes. Choose any extra data to preview. You’ll decide what to import next.")
                .foregroundStyle(.primary.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Select All") {
                    preview = .all
                    preview.profileFolders = profiles.map { Set($0.map(\.id)) }
                }
                Button("Sidebar Only") { preview = PiArcPreview() }
            }.buttonStyle(.link)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Archived tabs", isOn: $preview.archive)
                Toggle("Learned Command Bar choices", isOn: $preview.ranking)
                Toggle("Browser preferences", isOn: $preview.preferences)
                Toggle("Link routing and site profiles", isOn: $preview.routing)
                Text("Routing and preferences share a settings file. Pi keeps only the fields you select.")
                    .font(.callout).foregroundStyle(.primary.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                Divider()
                Toggle("Website icons", isOn: $preview.icons)
                Toggle("Extensions and toolbar pins", isOn: $preview.extensions)
                Toggle("Profiles for passwords and sign-ins", isOn: $preview.signIns)
                if preview.needsProfiles {
                    if let profiles {
                        if profiles.isEmpty {
                            Text("No profile folders found. Deselect these options to continue.").font(.callout)
                        } else {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 7) {
                                    ForEach(profiles, id: \.id) { profile in
                                        Toggle(profile.id == profile.name ? profile.id : "\(profile.name) · \(profile.id)",
                                               isOn: selection(profile.id)).lineLimit(1)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.frame(height: 74).padding(.leading, 18)
                        }
                    } else { ProgressView().controlSize(.small).frame(height: 74) }
                }
                Text("Only selected profiles supply icons, extensions and sign-ins. Passwords and history require separate approval.")
                    .font(.callout).foregroundStyle(.primary.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            }.toggleStyle(.checkbox)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Preview Arc") {
                    if !preview.needsProfiles { preview.profileFolders = nil }
                    dismiss()
                    apply(preview)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.30, green: 0.24, blue: 0.82))
                .keyboardShortcut(.defaultAction).disabled(waiting)
            }
        }
        .padding(24).frame(width: 440)
        .task(id: preview.needsProfiles) {
            guard preview.needsProfiles else { profiles = nil; return }
            let load = loadProfiles
            let rows = await Task.detached { load() }.value
            guard !Task.isCancelled else { return }
            let ids = Set(rows.map(\.id))
            preview.profileFolders = preview.profileFolders?.intersection(ids) ?? ids
            profiles = rows
        }
    }
}

private struct PiSelectionBar: View {
    let title: String
    let apply: (Bool) -> Void
    let c: ImportColors
    var body: some View {
        HStack(spacing: 14) {
            Text(title).foregroundStyle(c.caption)
            Spacer()
            Button("Select All") { apply(true) }
            Button("Clear All") { apply(false) }
        }
        .buttonStyle(.link).font(.system(size: 13, weight: .medium))
        .frame(width: ImportMetrics.columnWidth, height: 24)
    }
}

private struct SpacesStep: View {
    @Bindable var model: ImportFlowModel
    let c: ImportColors

    func category(_ label: String, _ detail: String, _ icon: String, _ value: Binding<Bool>) -> some View {
        SelectableRow(c: c, checked: value.wrappedValue, toggle: { value.wrappedValue.toggle() }) {
            RowSymbol(name: icon, c: c)
            RowTitle(title: label, caption: detail, c: c, captionLines: 2)
        }
    }

    @ViewBuilder private var historyCategories: some View {
        ForEach(PiHistoryPart.allCases, id: \.self) { part in
            category(part.title, part.explanation, "clock",
                     Binding(get: { model.chosenHistoryParts.contains(part) },
                             set: { model.chooseHistoryPart(part, enabled: $0) }))
            if model.chosenHistoryParts.contains(part) {
                ForEach(model.historyProfiles, id: \.folder) { profile in
                    let folder = profile.folder
                    let target = model.historyDestination(profile)?.name ?? "Skipped"
                    category(profile.name, part.title + " → " + target, "person",
                             Binding(get: { model.historyParts(for: folder).contains(part) },
                                     set: { model.chooseHistoryPart(part, enabled: $0, folder: folder) }))
                        .padding(.leading, 14).disabled(!model.review.allowed(folder))
                }
            }
        }
    }

    @ViewBuilder func contents(_ plan: ImportPlan) -> some View {
        let spaces = plan.spaces
        if spaces.contains(where: { !$0.pinned.isEmpty }) {
            category("Pinned tabs, bookmarks and folders", "Keep folder hierarchies and supported splits", "pin.fill", $model.choices.pins)
        }
        if spaces.contains(where: { !$0.today.isEmpty }) {
            category("Open tabs", "Bring the Today list into each selected Space", "rectangle.stack", $model.choices.today)
        }
        if !plan.favorites.isEmpty || spaces.contains(where: { !$0.favorites.isEmpty }) {
            category("Favorites", "Include shared and per-profile Favorites", "star.fill", $model.choices.favorites)
        }
        if spaces.contains(where: { $0.theme != nil || $0.symbol != nil || !$0.emoji.isEmpty }) {
            category("Space appearance", "Icons, emoji and themes in the source", "paintpalette.fill", $model.choices.appearance)
        }
        if !plan.archive.isEmpty {
            category("Archived tabs", "\(plan.archive.count) entries across all Spaces", "archivebox.fill", $model.choices.archive)
        }
        if !model.historyProfiles.isEmpty { historyCategories }
        if !plan.commandBarPicks.isEmpty {
            let unavailable = model.review.targets.values.contains(.skip)
            let detail = unavailable ? "Unavailable while any profile is skipped. Arc did not identify a destination for each choice." :
                "\(plan.commandBarPicks.count) choices shared across Pi profiles. Keeps your current choices."
            category("Learned Command Bar choices", detail, "magnifyingglass", $model.choices.ranking)
                .disabled(unavailable)
        }
        if plan.hasPreferences {
            category("Browser preferences", "Apply available sidebar, toolbar, archive and behavior settings", "gearshape", $model.choices.preferences)
        }
        if plan.hasRouting {
            category("Link routing", "\(plan.settings.linkRoutes.count) rules plus any default and site profiles", "arrow.triangle.branch", $model.choices.routing)
        }
        if !model.credentials.logins.isEmpty {
            category("Saved passwords", "\(model.credentials.logins.count) from your authorized selection", "key", $model.keepPasswords)
        }
        if !model.credentials.cookies.isEmpty {
            category("Site sign-ins", "\(model.credentials.cookies.count) cookies from your authorized selection", "lock", $model.keepSignIns)
        }
        if !model.extensions.isEmpty {
            category("Extensions", "\(model.extensions.count) available to review in the next step", "puzzlepiece.extension",
                     Binding(get: { model.selectedExtensions.count == model.extensions.count }, set: model.selectAllExtensions))
        }
    }

    @ViewBuilder func spaceRow(_ index: Int, _ sp: ImportedSpace) -> some View {
        let preview = model.choices.space(sp)
        let profile = model.proposedNames[sp.historySource] ?? "Skipped profile"
        SelectableRow(c: c, checked: model.selectedSpaces.contains(index) && model.review.allowed(sp.historySource),
                      onHover: { if $0 { model.previewSpace = index } }, toggle: { if model.review.allowed(sp.historySource) { model.toggleSpace(index) } }) {
            Group {
                if let symbol = preview.symbol { SpaceSymbolImage(name: symbol, size: 15).foregroundStyle(c.body) }
                else if !preview.emoji.isEmpty { Text(preview.emoji).font(.system(size: 18)) }
                else { RowSymbol(name: "square.stack", c: c) }
            }.frame(width: 24)
            RowTitle(title: sp.title, caption: "\(profile)  ·  \(preview.itemCount) tabs  ·  \(preview.favorites.count) Favorites", c: c)
        }
    }

    var body: some View {
        let name = model.source?.rawValue ?? "File"
        let count = model.plan?.spaces.count ?? 0
        ZStack(alignment: .topLeading) {
            BackLink(c: c) { model.go(.source) }
            StepHeader(title: "Choose what to import", subtitle: "\(name)  ·  Select All includes available history and extensions. Passwords and sign-ins stay separate.", c: c)
            ImportList {
                VStack(alignment: .leading, spacing: 7) {
                    PiSelectionBar(title: "\(model.selection.spaces.count) of \(count) Spaces", apply: model.selectAll, c: c)
                    PiImportDetailButton(model: model)
                    if let plan = model.plan {
                        contents(plan)
                        if !plan.spaces.isEmpty {
                            PiSelectionBar(title: "Spaces and profiles", apply: { on in
                                model.selectedSpaces = on ? Set(plan.spaces.indices) : []
                            }, c: c).padding(.top, 6)
                            ForEach(plan.spaces.indices, id: \.self) { i in spaceRow(i, plan.spaces[i]) }
                        }
                    }
                    Text("Only categories available to Pi appear here. For portable Notes, Easels or Boosts, use Import & Export Documents. For bindings, use Import Shortcuts.")
                        .font(.system(size: 12)).foregroundStyle(c.caption).fixedSize(horizontal: false, vertical: true).padding(.vertical, 6)
                }
            }
            PrimaryButton(title: model.extensions.isEmpty ? "Review Import" : "Choose Extensions",
                          c: c, enabled: model.hasAnythingSelected || !model.extensions.isEmpty) { model.continueFromSpaces() }
                .offset(x: -1, y: ImportMetrics.buttonTop)
        }
    }
}

private struct PiBrowserHistoryPreview: View {
    let snapshot: PiBrowserHistory
    let source: String
    let target: String
    @State private var presented = false

    var body: some View {
        Button("Preview addresses…") { presented = true }
            .accessibilityLabel("Preview browser history from \(source) for \(target)")
            .buttonStyle(.link)
            .sheet(isPresented: $presented) {
                PiBrowserHistoryPage(snapshot: snapshot, source: source, target: target)
            }
    }
}

private struct PiBrowserHistoryPage: View {
    let snapshot: PiBrowserHistory
    let source: String
    let target: String
    @Environment(\.dismiss) private var dismiss
    @State private var offset = 0
    @State private var rows: [PiBrowserHistory.PreviewRow]?
    @State private var failed = false

    var body: some View {
        let size = PiBrowserHistory.pageSize
        let end = min(offset + size, snapshot.count)
        VStack(alignment: .leading, spacing: 12) {
            Text("Browser history totals").font(.title2.bold())
            Text(verbatim: source + " → " + target).lineLimit(2)
            Text("Each address shows its totals and last visit. Individual visits are a separate import option.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Group {
                if failed {
                    Text("Pi couldn’t read this preview. Go back and review the profile again.")
                } else if let rows {
                    List(rows) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: row.url).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                            Text("Visits \(row.visits) · Typed \(row.typed) · Last visit \(row.lastVisit.formatted(date: .abbreviated, time: .standard))")
                                .font(.callout).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }.id(offset)
                } else {
                    ProgressView("Reading addresses…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: offset) {
                let start = offset, history = snapshot
                let page = await Task.detached(priority: .userInitiated) { try? history.preview(offset: start) }.value
                guard !Task.isCancelled, start == offset else { return }
                rows = page
                failed = page == nil
            }
            HStack {
                Button("Previous") { rows = nil; offset -= size }.disabled(offset == 0 || rows == nil)
                Button("Next") { rows = nil; offset += size }.disabled(end == snapshot.count || rows == nil)
                Text("\(offset + 1)–\(end) of \(snapshot.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 640, height: 456)
    }
}

private struct PiReviewStep: View {
    @State private var inspect = false
    private func total(_ count: Int, _ unit: String) -> String { "\(count) \(unit)" + (count == 1 ? "" : "s") }
    let model: ImportFlowModel
    let c: ImportColors
    func row(_ title: String, _ detail: String, _ icon: String) -> some View {
        HStack(spacing: 10) {
            RowSymbol(name: icon, c: c)
            RowTitle(title: title, caption: detail, c: c, captionLines: 3)
            Spacer()
        }.padding(.vertical, 5)
    }
    var body: some View {
        let plan = model.selection
        let counts = plan.report(includeArchive: true)
        ZStack(alignment: .topLeading) {
            BackLink(c: c) { model.reviewing = false }
            StepHeader(title: "Review your import", subtitle: model.linkedHistoryReview ?
                       "Undo Last Sidebar Import can restore the sidebar and archive and stop pending history. Chromium keeps pages already received." : model.supportsSidebarUndo ?
                       "Undo Last Sidebar Import can reverse this sidebar and archive selection. Review recovery details below." :
                       "Pi keeps your Spaces. Imported settings can replace preferences. There’s no single undo.", c: c)
            ImportList {
                VStack(alignment: .leading, spacing: 6) {
                    row(plan.source, "\(total(plan.spaces.count, "Space"))  ·  \(total(counts[.tabs].copied, "tab"))  ·  \(total(plan.folderCount, "folder"))  ·  \(total(counts[.favorites].copied, "Favorite"))", "square.stack")
                    PiImportDetailButton(model: model)
                    HStack(spacing: 16) {
                        Button("Review counts…") { model.saveReviewSummary() }.buttonStyle(.link).disabled(model.reviewingHistory)
                        PiRecoveryOptions()
                    }
                    let unsupported = ImportKind.allCases.reduce(0) { $0 + counts[$1].skipped.count }
                    if plan.tabCount + plan.archive.count + unsupported > 0 {
                        HStack {
                            Button("Inspect Links…") { inspect = true }.buttonStyle(.link)
                            Spacer()
                            Text("\(unsupported) left out").font(.callout).foregroundStyle(c.caption)
                        }.padding(.horizontal, 4)
                    }
                    if !model.repeatedSpaces.isEmpty {
                        row("Matching Space names", "Pi adds numbered copies of " + model.repeatedSpaces.joined(separator: ", "), "square.on.square")
                    }
                    ForEach(plan.spaces.indices, id: \.self) { i in
                        let sp = plan.spaces[i]
                        row(sp.title, "\(model.proposedNames[sp.historySource] ?? "Skipped") profile  ·  \(total(sp.itemCount, "tab"))  ·  \(total(sp.favorites.count, "Favorite"))", "rectangle.split.2x1")
                        if !sp.piRecoveryWarnings.isEmpty {
                            DisclosureGroup("Review \(sp.piRecoveryWarnings.count) sidebar warnings") {
                                ForEach(sp.piRecoveryWarnings.indices, id: \.self) { j in
                                    Text(verbatim: sp.piRecoveryWarnings[j]).font(.callout)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }.padding(.horizontal, 6)
                        }
                    }
                    if model.choices.archive && model.plan?.archive.isEmpty == false {
                        let report = model.archiveReview
                        row("Archive", "\(report.kept.count) to add · \(report.existing) existing · \(report.overflow.count) overflow. Limit 10,000 and no existing records displaced.", "archivebox")
                    }
                    ForEach(model.selectedHistory, id: \.folder) { profile in
                        let target = model.historyDestination(profile)?.name ?? "Default"
                        row(profile.name + " → " + target, model.historySummaries[profile.folder] ?? "Reading selected history…", "clock")
                        if let snapshot = model.browserPreview(profile.folder), snapshot.count > 0 {
                            PiBrowserHistoryPreview(snapshot: snapshot, source: profile.name, target: target)
                        }
                    }
                    if !plan.commandBarPicks.isEmpty {
                        row("Learned choices", "\(plan.commandBarPicks.count) source records shared across Pi profiles. Existing choices win.", "magnifyingglass")
                    }
                    if model.linkedHistoryReview {
                        Text("Pi saves the sidebar first. If Pi quits before history is queued, retry history alone or undo the sidebar before importing again. Queued history resumes on launch. Chromium may finish a batch already in progress.")
                            .font(.caption).foregroundStyle(c.caption).fixedSize(horizontal: false, vertical: true)
                    } else if !plan.commandBarPicks.isEmpty || model.historySelected {
                        Text("Undo imported visits in Archive → Imported History and local suggestions in the browser chooser. Chromium history stays in place.")
                            .font(.caption).foregroundStyle(c.caption).fixedSize(horizontal: false, vertical: true)
                    }
                    if plan.hasPreferences { row("Preferences", "Apply available browser settings to Pi", "slider.horizontal.3") }
                    ForEach(plan.settings.piSearch.keys.sorted(), id: \.self) { folder in
                        if let choice = plan.settings.piSearch[folder] {
                            row("Search · " + (model.proposedNames[folder] ?? folder), model.existingSearch(folder) + " → " + choice.label, "magnifyingglass")
                        }
                    }
                    if model.choices.routing && model.plan?.hasRouting == true {
                        row("Link routing", "\(plan.settings.linkRoutes.count) rules and \(plan.settings.siteProfiles.count) sites. Pending or conflicting rules are skipped. Review destinations in import details.", "arrow.triangle.branch")
                    }
                    if model.passwordCount + model.signInCount > 0 {
                        row("Protected data", "\(model.passwordCount) passwords and \(model.signInCount) cookies", "lock")
                    }
                    if !model.selectedExtensions.isEmpty {
                        row("Extensions", "Only install extensions you trust. They can access sites and may connect to native apps.", "puzzlepiece.extension")
                        ForEach(model.selectedPackages) { ext in
                            Text(ext.name + " → " + (model.profileNames(of: ext) ?? []).joined(separator: ", ")).font(.system(size: 13)).foregroundStyle(c.body).padding(.leading, 35)
                        }
                    }
                }
            }
            PrimaryButton(title: model.reviewingHistory ? "Reading History…" : "Import Selected",
                          c: c, enabled: model.readyToImport) { model.confirmImport() }
                .offset(x: -1, y: ImportMetrics.buttonTop)
        }
        .sheet(isPresented: $inspect) {
            PiInventorySheet(inventory: PiImportInventory(plan: model.reviewedPlan, archive: model.archiveReview, previous: model.importStore.archive))
        }
    }
}

private struct ExtensionsStep: View {
    let model: ImportFlowModel
    let c: ImportColors
    var body: some View {
        ZStack(alignment: .topLeading) {
            BackLink(c: c) { model.go(.spaces) }
            StepHeader(title: L10n.tr("Import your extensions"),
                       subtitle: "Check permissions before installing extensions. Their settings and signed-in accounts stay in the source browser.", c: c)
            ImportList {
                VStack(alignment: .leading, spacing: 8) {
                    PiSelectionBar(title: "\(model.selectedExtensions.count) selected", apply: model.selectAllExtensions, c: c)
                    PiImportDetailButton(model: model)
                    ForEach(model.extensions) { e in
                        let installed = ExtensionStore.isInstalled(id: e.id)
                        // Arc keeps extensions per profile: say which profiles it goes to (#131).
                        let profiles = model.profileNames(of: e).map { " · " + $0.joined(separator: ", ") } ?? ""
                        SelectableRow(c: c, checked: model.selectedExtensions.contains(e.id), toggle: { if model.eligible(e) { model.toggleExtension(e.id) } }) {
                            ExtensionIcon(image: e.icon, size: 24, c: c)
                            RowTitle(title: e.name,
                                     caption: installed ? "Already installed · kept" :
                                        (model.eligible(e) ? e.version + profiles : "Unavailable · review import details"),
                                     c: c)
                        }.opacity(model.eligible(e) ? 1 : 0.62)
                    }
                }
            }
            PrimaryButton(title: "Review Import", c: c, enabled: model.hasAnythingSelected) { model.reviewing = true }
                .offset(x: -1, y: ImportMetrics.buttonTop)
        }
    }
}

private struct ProgressStep: View {
    let model: ImportFlowModel
    let c: ImportColors
    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(model.finished ? L10n.tr("Imported from \(model.source?.rawValue ?? "Arc")") : L10n.tr("Importing from \(model.source?.rawValue ?? "Arc")"))
                .font(.system(size: 29, weight: .regular, design: .serif))
                .tracking(-0.6)
                .foregroundStyle(c.title)
                .frame(width: ImportMetrics.columnWidth, height: 36, alignment: .leading)
                .offset(y: ImportMetrics.titleTop)
            HStack(spacing: 8) {
                if !model.finished { ProgressView().controlSize(.small) }
                Text(model.finished ? (model.failures.isEmpty ? model.browserStatus : L10n.tr("Some import steps failed:")) : L10n.tr("Hold on while we fetch your data"))
                    .font(.system(size: 15)).foregroundStyle(model.finished ? c.body : c.loading)
            }
            .frame(height: 22)
            .offset(y: ImportMetrics.subtitleTop)
            // Up to eight tiles: a fourth row only fits above the notes and the button when the
            // tiles are shorter.
            let compact = model.categories.count > 6
            let gap: CGFloat = compact ? 8 : ImportMetrics.gap
            let cols = [GridItem(.fixed(ImportMetrics.card.width), spacing: ImportMetrics.gap),
                        GridItem(.fixed(ImportMetrics.card.width))]
            ScrollView {
                LazyVGrid(columns: cols, alignment: .leading, spacing: gap) {
                    ForEach(model.categories) { CategoryTile(category: $0, c: c, height: compact ? 52 : 64) }
                }
                // Keep Stop available while the other import tiles animate.
                if model.browserPending > 0 {
                    PiPendingHistory(model: model).foregroundStyle(c.caption)
                }
                // The notes follow the grid, so they never run into the tiles.
                if model.finished {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(model.failures, id: \.self) { Text($0).lineLimit(2) }
                        ForEach(model.browserOutcomes.indices, id: \.self) { index in
                            Text(verbatim: model.browserOutcomes[index])
                        }
                        if model.importedExtensionCount > 0 {
                            Text(L10n.tr("Cra restarts once to load your extensions. Their settings and sign-ins stay in \(model.source?.rawValue ?? "Arc")."))
                        } else if model.credentialsStaged {
                            Text(L10n.tr("Cra restarts once to bring in your passwords and sign-ins."))
                        }
                    }
                    .font(.system(size: 12)).foregroundStyle(c.caption)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: ImportMetrics.columnWidth, height: 292, alignment: .topLeading)
            .offset(y: ImportMetrics.listTop - 8)
            PrimaryButton(title: model.needsRelaunch && !model.firstRun && !model.credentialsAttempted ? L10n.tr("Restart Cra") : L10n.tr("Continue"),
                          c: c, enabled: model.finished) { model.continueFromProgress() }
                .offset(x: -1, y: ImportMetrics.buttonTop)
        }
    }
}

// MARK: - Controls

/// Dia's ImportBrowserItemView: logo, name, radio; the selected card shows how
/// many spaces will come over, which opens the space picker.
private struct BrowserCard: View {
    let source: ImportSource
    let model: ImportFlowModel
    let c: ImportColors
    let pick: () -> Void
    @State private var hover = false

    /// The picked browser only: asking means reading inside its folder, which waits for the pick (#757).
    private var blocked: Bool { model.source == source && model.needsFullDiskAccess }
    /// The bookmarks .html of any browser (#928): no browser's name, so its tile says what it takes.
    private var isBookmarksFile: Bool { source.kind == .bookmarksFile }

    var body: some View {
        let selected = model.source == source
        // Listed but not on this Mac (or nothing to bring over): shown dimmed, not pickable.
        let available = model.sources.contains(source)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(hover && available ? c.cardHover : .clear)
            shape.strokeBorder(selected ? c.cardBorderSelected : c.cardBorder, lineWidth: 0.5)
            Image(nsImage: source.icon)
                .resizable().interpolation(.high)
                .frame(width: 52, height: 52)
                .saturation(available ? 1 : 0.2)
                .opacity(available ? 1 : 0.45)
                .offset(x: 19, y: 14)
            VStack(alignment: .leading, spacing: 2) {
                // One line, a little smaller if it must: 80 pt beside the dot broke "Bookmarks File" mid-word, and
                // "Bookmarks" alone ran into the dot (#928).
                Text(isBookmarksFile ? L10n.tr("Bookmarks") : source.rawValue).font(.system(size: 16, weight: .medium)).foregroundStyle(c.title)
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .frame(maxWidth: isBookmarksFile ? 72 : nil, alignment: .leading)
                    .opacity(available ? 1 : 0.45)
                if isBookmarksFile && available {
                    Text(L10n.tr("An HTML file")).font(.system(size: 11)).foregroundStyle(c.caption).lineLimit(1)
                } else if !available {
                    Text(source.isInstalled ? L10n.tr("Nothing to import") : L10n.tr("Not on this Mac"))
                        .font(.system(size: 11)).foregroundStyle(c.caption).lineLimit(1)
                } else if blocked {
                    Text(L10n.tr("Needs Full Disk Access")).font(.system(size: 11)).foregroundStyle(c.body)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                } else if selected && (source.kind == .arc || source.kind == .dia || source.kind == .chromium) {
                    Text("Edit preview…").font(.system(size: 11)).foregroundStyle(c.body).underline(hover)
                } else if selected, let plan = model.plan, !plan.spaces.isEmpty {
                    Button { model.continueFromSource() } label: {
                        Text(L10n.tr("\(model.selectedSpaces.count) of \(plan.spaces.count) spaces"))
                            .font(.system(size: 11)).foregroundStyle(c.body).underline(hover)
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity)
                }
            }
            .frame(width: available ? 80 : 120, height: ImportMetrics.card.height, alignment: .leading)
            .offset(x: 82)
            if available {
                RadioDot(on: selected, c: c)
                    .offset(x: 161.5, y: 28)
            }
        }
        .frame(width: ImportMetrics.card.width, height: ImportMetrics.card.height)
        .contentShape(shape)
        .onHover { hover = $0 }
        .onTapGesture(perform: pick)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(available ? source.rawValue : "\(source.rawValue), \(source.isInstalled ? "nothing to import" : "not on this Mac")")
        .accessibilityHint(available && [.arc, .dia, .chromium].contains(source.kind) ? "Choose which \(source.name) files to preview" : "")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { pick() }
    }
}

/// 24 pt ring (1.5 pt); selected adds a 17.5 pt disc.
struct RadioDot: View {
    let on: Bool
    let c: ImportColors
    var body: some View {
        ZStack {
            Circle().strokeBorder(on ? c.ink.opacity(0.98) : c.radioRing, lineWidth: 1.5)
            if on { Circle().fill(c.ink.opacity(0.98)).frame(width: 17.5, height: 17.5).transition(.scale.combined(with: .opacity)) }
        }
        .frame(width: 24, height: 24)
    }
}

/// Dia's rebrand_checkbox: 18 pt rounded square, filled with a tick when on.
struct CheckBox: View {
    let on: Bool
    let c: ImportColors
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        ZStack {
            if on {
                shape.fill(c.ink.opacity(0.9))
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(c.background)
            } else {
                shape.strokeBorder(c.ink.opacity(0.3), lineWidth: 1.5)
            }
        }
        .frame(width: 18, height: 18)
    }
}

/// Dia's ImportSelectableCheckBox / SpaceCheckboxView row.
struct SelectableRow<Content: View>: View {
    let c: ImportColors
    let checked: Bool
    /// Already true on this Mac: shown ticked, not changeable.
    var disabled = false
    var onHover: (Bool) -> Void = { _ in }
    let toggle: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var hover = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(spacing: 12) {
            content()
            Spacer(minLength: 8)
            CheckBox(on: checked, c: c).opacity(disabled ? 0.45 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .frame(minHeight: 52)
        .background(shape.fill(hover && !disabled ? c.rowFillHover : c.rowFill))
        .overlay(shape.strokeBorder(c.rowBorder, lineWidth: 0.5))
        .contentShape(shape)
        .onHover { hover = $0; onHover($0) }
        .onTapGesture { if !disabled { withAnimation(.easeOut(duration: 0.15)) { toggle() } } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(checked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { if !disabled { withAnimation(.easeOut(duration: 0.15)) { toggle() } } }
    }
}

struct RowTitle: View {
    let title: String
    let caption: String
    let c: ImportColors
    /// More than one for a caption that has to be read whole, however long its translation is.
    var captionLines = 1
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(c.title).lineLimit(1)
            Text(caption).font(.system(size: 12)).foregroundStyle(c.caption).lineLimit(captionLines)
        }
    }
}

struct RowSymbol: View {
    let name: String
    let c: ImportColors
    var body: some View {
        Image(systemName: name).font(.system(size: 14)).foregroundStyle(c.body).frame(width: 24)
    }
}

struct ExtensionIcon: View {
    let image: NSImage?
    let size: CGFloat
    let c: ImportColors
    var body: some View {
        if let image {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit).frame(width: size, height: size)
        } else {
            Image(systemName: "puzzlepiece.extension.fill").font(.system(size: size * 0.6)).foregroundStyle(c.body).frame(width: size, height: size)
        }
    }
}

/// A progress tile; one with skipped items opens their list when clicked.
struct CategoryTile: View {
    let category: ImportCategory
    let c: ImportColors
    var height: CGFloat = 64
    @State private var hover = false
    @State private var showsSkipped = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let report = category.report.flatMap { $0.skipped.isEmpty ? nil : $0 }
        HStack(spacing: 12) {
            Image(systemName: category.symbol).font(.system(size: 15)).foregroundStyle(c.body).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(category.title).font(.system(size: 14, weight: .medium)).foregroundStyle(c.title)
                if let report {
                    ViewThatFits(in: .horizontal) {
                        Text("\(category.detail) ›")
                        Text("\(report.shortSummary) ›")
                    }
                    .font(.system(size: 12)).foregroundStyle(c.caption).lineLimit(1).underline(hover)
                } else {
                    Text(category.detail).font(.system(size: 12)).foregroundStyle(c.caption).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Group {
                switch category.state {
                case .waiting: Circle().strokeBorder(c.radioRing, lineWidth: 1.5).frame(width: 18, height: 18)
                case .working: ProgressView().controlSize(.small)
                case .done: Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(c.ink.opacity(0.9))
                case .failed: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 15)).foregroundStyle(.orange)
                }
            }
            .frame(width: 22, height: 22)
            .transition(.scale.combined(with: .opacity))
        }
        .padding(.horizontal, 14)
        .frame(width: ImportMetrics.card.width, height: height)
        .background(shape.fill(hover && report != nil ? c.cardHover : .clear))
        .overlay(shape.strokeBorder(c.tileBorder, lineWidth: 1))
        .animation(.easeOut(duration: 0.2), value: category.state)
        .contentShape(shape)
        .onHover { hover = $0 }
        .onTapGesture { if report != nil { showsSkipped = true } }
        .modifier(OpensSkipped(on: report != nil) { showsSkipped = true })
        .popover(isPresented: $showsSkipped, arrowEdge: .bottom) {
            if let report { SkippedList(report: report, c: c) }
        }
    }
}

/// VoiceOver reads a tile with skipped items as one button that opens them; other tiles stay as they were.
private struct OpensSkipped: ViewModifier {
    let on: Bool
    let open: () -> Void
    func body(content: Content) -> some View {
        if on {
            content.accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { open() }
        } else {
            content
        }
    }
}

/// Full-width primary button with Dia's return-key glyph.
struct PrimaryButton: View {
    let title: String
    let c: ImportColors
    let enabled: Bool
    var width: CGFloat = ImportMetrics.columnWidth + 2
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button { if enabled { action() } } label: {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Image(systemName: "return").font(.system(size: 12, weight: .medium)).opacity(0.75)
            }
            .foregroundStyle(enabled ? c.primaryText : c.primaryTextDisabled)
            .frame(maxWidth: .infinity)
            .frame(height: ImportMetrics.buttonHeight)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(hover && enabled ? c.primaryFillHover : c.primaryFill))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.defaultAction)
        .onHover { hover = $0 }
        .accessibilityLabel(title)
        .frame(width: width)
    }
}

struct SecondaryButton: View {
    let title: String
    let c: ImportColors
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(c.body)
                .frame(maxWidth: .infinity)
                .frame(height: ImportMetrics.buttonHeight)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(hover ? c.secondaryFillHover : c.secondaryFill))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(title)
    }
}

struct BackLink: View {
    let c: ImportColors
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                Text(L10n.tr("Back")).font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(hover ? c.title : c.body)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .offset(y: 22)
    }
}

private struct CloseButton: View {
    let c: ImportColors
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 15, weight: .light))
                .foregroundStyle(c.dark ? .white.opacity(hover ? 0.95 : 0.7) : .black.opacity(hover ? 0.8 : 0.5))
                .shadow(color: .black.opacity(c.dark ? 0.3 : 0), radius: 2)
                .frame(width: 26, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .onHover { hover = $0 }
        .accessibilityLabel(L10n.tr("Close"))
    }
}

/// Manifest-only preview. Never start, load, or evaluate an extension for review.
struct PiExtensionDetails {
    let manifest: Data?
    let installed: String?
    let compatible: Bool
    let permissions: [String]
    let pinned: Set<String>

    private static func read(_ item: ImportableExtension) -> Data? {
        let file = item.folder.appendingPathComponent("manifest.json")
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? Int.max) <= 2_000_000 else { return nil }
        return try? Data(contentsOf: file)
    }

    @MainActor init(_ item: ImportableExtension, pinned: [String: Set<String>]) {
        self.pinned = Set(pinned.compactMap { $0.value.contains(item.id) ? $0.key : nil })
        installed = ExtensionStore.shared.entries.first { $0.extensionID == item.id || $0.id == item.id }?.version ??
            (ExtensionStore.isInstalled(id: item.id) ? "unknown" : nil)
        let bytes = Self.read(item)
        manifest = bytes
        let object = bytes.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let names = ["permissions", "host_permissions", "optional_permissions", "optional_host_permissions"]
        var all = names.flatMap { object[$0] as? [String] ?? [] }
        for content in object["content_scripts"] as? [[String: Any]] ?? [] { all += content["matches"] as? [String] ?? [] }
        permissions = Set(all).sorted()
        compatible = (object["manifest_version"] as? Int) == 3 && (object["version"] as? String) == item.version &&
            item.id.range(of: "^[a-p]{32}$", options: .regularExpression) != nil
    }
}

struct PiImportDetailButton: View {
    let model: ImportFlowModel
    @State private var active = false
    var body: some View {
        Button("Profiles, settings and import details…") { active = true }
            .sheet(isPresented: $active) { PiImportDetailSheet(model: model) }
    }
}

private struct PiImportDetailSheet: View {
    @Bindable var model: ImportFlowModel
    @Environment(\.dismiss) private var dismiss
    var store: SidebarStore { model.importStore }
    @State private var section = "Profiles"
    private var sections: [String] {
        let preview = model.source?.kind == .arc ? model.arcPreview : .all
        var tabs = ["Profiles"]
        if preview.preferences { tabs.append("Preferences") }
        if preview.routing && model.chromiumPreview == nil { tabs.append("Routing") }
        if preview.archive && model.chromiumPreview?.archive != false && model.source?.kind != .chromium { tabs.append("Archive") }
        if preview.extensions && model.chromiumPreview?.extensions != false { tabs.append("Extensions") }
        return tabs + ["Summary"]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Review import details").font(.title2.bold())
            Picker("Review", selection: $section) {
                ForEach(sections, id: \.self) { Text($0) }
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let plan = model.plan {
                        switch section {
                        case "Profiles": profiles
                        case "Preferences": preferences(plan)
                        case "Routing": rules(plan)
                        case "Archive": archive
                        case "Summary":
                            if model.reviewingHistory {
                                ProgressView("Reviewing the selected history profiles…")
                            } else {
                                Text("Counts only").font(.headline)
                                Text("The list updates when you change your choices. A Space and its profile can be selected independently. Review unknown counts before importing.")
                                    .foregroundStyle(.secondary)
                                Text(verbatim: model.reviewReceipt).monospacedDigit().textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button("Review counts…") { model.saveReviewSummary() }
                            }
                        default: packages
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(5)
            }
            Divider()
            HStack {
                Text("Selections take effect only after Import Selected.").foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 670, height: 525)
    }

    private var profiles: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Each source folder maps independently. A new profile is created only for selected content. Skipping any profile also excludes unattributed Favorites, archive entries and Command Bar picks.").foregroundStyle(.secondary)
            if let plan = model.plan, !model.selectedSpaces.isEmpty {
                let unrelated = model.review.unrelatedProfiles(in: plan, selected: model.selectedSpaces)
                if !unrelated.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(unrelated.count) other profiles remain available for independent imports.")
                        Button("Skip profiles outside selected Spaces") { model.limitToSelectedProfiles() }
                            .help("Exclude these profiles from history, search, extensions and settings. Review mappings below to select them again.")
                    }
                }
            }
            ForEach(model.profileNameMap.keys.sorted(), id: \.self) { folder in
                HStack {
                    VStack(alignment: .leading) {
                        Text(model.profileNameMap[folder] ?? folder).bold()
                        Text(folder).foregroundStyle(.secondary)
                        Text("Destination · " + (model.proposedNames[folder] ?? "Skipped")).font(.caption)
                    }
                    Spacer()
                    Picker("Destination", selection: Binding(get: { model.review.targets[folder] ?? .skip }, set: {
                        model.review.targets[folder] = $0
                        model.review.searchSelections = [:]
                        model.didReadProviders = false
                        model.destinationsChanged()
                    })) {
                        Text("Create new profile").tag(PiImportTarget.create)
                        Text("Map to " + store.profileName(nil) + " (Default)").tag(PiImportTarget.existing("Default"))
                        ForEach(store.profiles) { p in
                            Text("Map to " + p.name + " · " + String(p.id.uuidString.prefix(6))).tag(PiImportTarget.existing(p.directoryName))
                        }
                        Text("Skip this profile").tag(PiImportTarget.skip)
                    }.labelsHidden().frame(width: 280)
                }
                Divider()
            }
        }
    }

    private func enabled(_ key: String) -> Binding<Bool> {
        Binding(get: { !model.review.excluded.contains(key) }, set: { on in
            if on { model.review.excluded.remove(key) } else { model.review.excluded.insert(key) }
        })
    }

    private func field(_ key: String, _ label: String, _ current: String, _ source: String, target: String? = nil) -> some View {
        let blocked = PiImportReview.deviceOnly.contains(key)
        let value = blocked || model.review.excluded.contains(key) || !model.choices.preferences ? current : (target ?? source)
        return VStack(alignment: .leading, spacing: 5) {
            if blocked { Text(label + " · Needs fresh permission on this Mac").foregroundStyle(.secondary) }
            else { Toggle(label, isOn: enabled(key)).disabled(!model.choices.preferences) }
            Text("Source \(source)   ·   Pi now \(current)   ·   After import \(value)").font(.callout).foregroundStyle(.secondary)
        }
    }
    private func state(_ b: Bool) -> String { b ? "On" : "Off" }

    @ViewBuilder private func preferences(_ plan: ImportPlan) -> some View {
        let values = plan.settings
        Toggle("Import selected preferences", isOn: $model.choices.preferences).font(.headline)
        if plan.hasPreferences {
            if let width = values.sidebarWidth {
                field("sidebarWidth", "Sidebar width", String(format: "%.0f pt", store.prefs.sidebarWidth),
                      String(format: "%.0f pt", width), target: String(format: "%.0f pt", SidebarWidth.clamped(width)))
            }
            if let time = values.autoArchive { field("autoArchive", "Auto-archive", store.settings.autoArchive.label, time.label) }
            if let on = values.showToolbar { field("showToolbar", "Show toolbar", state(store.settings.showToolbar), state(on)) }
            if let on = values.toolbarShowsFullURL { field("toolbarShowsFullURL", "Show full address", state(store.settings.toolbarShowsFullURL), state(on)) }
            ForEach(values.habits, id: \.name) { value in
                if let habit = ArcHabitsImport.all.first(where: { $0.name == value.name }) {
                    let name = value.name.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
                    field(value.name, name.capitalized, state(store.settings[keyPath: habit.setting]), state(value.isOn))
                } else { Text(value.name + " · Unsupported") }
            }
        } else { Text("No supported layout preferences were found.") }
        let audit = plan.piPreferenceAudit
        let notices = audit.notices
        if !notices.isEmpty {
            DisclosureGroup("Preference notices · \(audit.unknown) unsupported · \(audit.invalid) invalid · \(audit.conflicts) conflicts · \(audit.unreadable) unreadable") {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Pi skips unrecognized settings. Text, numbers and nested values stay private.").foregroundStyle(.secondary)
                    ForEach(Array(notices.enumerated()), id: \.offset) { _, notice in
                        Text(verbatim: notice).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        if model.canReviewProviders {
            Divider()
            Text("Search engines by profile").font(.headline)
            Text("Only built-in equivalents are offered. Check each change separately. The Default choice also supplies Pi’s fallback for profiles without a search engine.").foregroundStyle(.secondary)
            Button(model.didReadProviders ? "Refresh and clear search choices" : "Read profile search choices") { model.reviewProviders() }.disabled(!model.choices.preferences)
            if model.didReadProviders {
                ForEach(model.profileNameMap.keys.sorted(), id: \.self) { folder in
                    if model.review.allowed(folder) { searchRow(folder) }
                }
            }
        }
        Text("Pi keeps its existing permissions for AI services, sync, websites and external apps. Changes require separate approval in Pi.").foregroundStyle(.secondary)
    }

    private func searchRow(_ folder: String) -> some View {
        let label = (model.profileNameMap[folder] ?? folder) + " → " + (model.proposedNames[folder] ?? "Unavailable")
        let current = model.existingSearch(folder)
        let incoming = model.searchSources[folder]
        let available = model.review.searchAvailable(folder)
        let selected = model.choices.preferences && available && model.review.searchSelections[folder] != nil
        let provider = model.searchReads[folder]?.label ?? "Not reviewed"
        let after: String = selected ? provider : current
        let details: String = "Source \(provider)   ·   Pi now \(current)   ·   Proposed \(after)"
        let binding = Binding<Bool>(get: { selected }, set: { on in
            model.review.searchSelections[folder] = on ? incoming : nil
        })
        return VStack(alignment: .leading, spacing: 5) {
            Toggle(label, isOn: binding).disabled(!available || incoming == nil || !model.choices.preferences)
            Text(verbatim: details).font(.callout).foregroundStyle(.secondary)
            if model.searchReads[folder]?.replacesTemplate == true {
                Text("The saved address differs from Pi’s built-in option. Only the built-in provider can be selected.").foregroundStyle(.secondary)
            }
            if !available { Text("Multiple sources map here. Choose a unique destination first.").foregroundStyle(.orange) }
        }
    }

    private func label(_ value: ImportedLinkDestination) -> String {
        switch value {
        case .space(let title): return "Space · " + title
        case .littleWindow(let title): return "Little Window · " + (title ?? "Most Recent Space")
        case .mostRecentSpace: return "Most Recent Space"
        case .unresolved: return "Unresolved"
        }
    }

    private func route(_ key: String, _ title: String, _ destination: ImportedLinkDestination, _ plan: ImportPlan, conflict: Bool = false) -> some View {
        let selected = model.reviewedPlan.spaces
        let unique = selected.map(\.title).filter { name in plan.spaces.filter { $0.title.caseInsensitiveCompare(name) == .orderedSame }.count == 1 }
        let resolved = model.review.route(key, destination, originalSpaces: plan.spaces, chosen: selected)
        return VStack(alignment: .leading, spacing: 5) {
            Toggle(title, isOn: enabled(key)).disabled(conflict)
            Text("Source · " + label(destination)).foregroundStyle(.secondary)
            if conflict { Text("Existing or duplicate rule retained. This entry is skipped.").foregroundStyle(.orange) }
            else {
                Picker("Destination", selection: Binding(get: { resolved ?? .unresolved }, set: { model.review.resolved[key] = $0 })) {
                    Text("Pending · do not import").tag(ImportedLinkDestination.unresolved)
                    Text("Most Recent Space").tag(ImportedLinkDestination.mostRecentSpace)
                    Text("Little Window").tag(ImportedLinkDestination.littleWindow(spaceTitle: nil))
                    ForEach(unique, id: \.self) { name in
                        Text("Space · " + name).tag(ImportedLinkDestination.space(title: name))
                        Text("Little Window · " + name).tag(ImportedLinkDestination.littleWindow(spaceTitle: name))
                    }
                }.disabled(model.review.excluded.contains(key))
            }
            Divider()
        }
    }

    @ViewBuilder private func rules(_ plan: ImportPlan) -> some View {
        if plan.hasRouting {
            Toggle("Import link routing", isOn: $model.choices.routing).font(.headline)
            Text("Rules run in source order after existing Pi rules. Missing or ambiguous destinations stay pending unless you choose another.").foregroundStyle(.secondary)
            if let target = plan.settings.defaultLinkDestination { route("default", "Default destination", target, plan) }
            ForEach(plan.settings.linkRoutes.indices, id: \.self) { i in
                let rule = plan.settings.linkRoutes[i]
                let conflict = store.settings.linkRoutes.contains { $0.match == rule.match && $0.text.lowercased() == rule.text.lowercased() }
                let duplicate = plan.settings.linkRoutes.prefix(i).contains { $0.match == rule.match && $0.text.lowercased() == rule.text.lowercased() }
                route("route\(i)", "\(i+1). \(rule.match.label) · \(rule.text)", rule.destination, plan, conflict: conflict || duplicate)
            }
            ForEach(plan.settings.siteProfiles, id: \.site) { pick in
                let target = model.proposedNames[pick.folder]
                let blocked = target == nil || store.prefs.siteProfiles.profile(for: "https://" + pick.site) != nil
                if blocked { Text(pick.site + " · Unmapped or already assigned. Skipped.").foregroundStyle(.secondary) }
                else { Toggle("Little Window · " + pick.site + " → " + (target ?? ""), isOn: enabled("site-" + pick.site)) }
            }
        } else { Text("No supported routing rules were found.") }
    }

    private var archive: some View {
        let capacity = model.archiveReview
        return VStack(alignment: .leading, spacing: 12) {
            Toggle("Include archived tabs", isOn: $model.choices.archive)
            Text("Pi keeps up to 10,000 entries. The \(store.archive.count) existing records stay in place. A matching address and timestamp count as one record.")
            Text("\(capacity.kept.count) to add · \(capacity.existing) existing · \(capacity.overflow.count) overflow").bold()
            if !capacity.overflow.isEmpty {
                Button("Export Overflow as JSON…") { _ = model.exportOverflow(capacity) }
            }
            Text("The link inspector lists the date, reason and source Space of each incoming record.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var packages: some View {
        if model.extensions.isEmpty { Text("No extensions available to review.") }
        else {
            Toggle("Import toolbar pins for successfully staged extensions", isOn: $model.installPins)
            Text("Pi keeps existing installations and skips disabled or unsupported copies. Choose profiles with matching extension versions. Settings and sign-ins stay in the original browser. Restart Pi to load imported extensions.").foregroundStyle(.secondary)
            ForEach(model.extensions) { item in
                if let info = model.extensionInfo[item.id] {
                    Text(item.name + " · " + item.version).font(.headline)
                    Text(item.id + " · " + (model.source?.name ?? "Browser")).font(.callout.monospaced()).textSelection(.enabled)
                    if let installed = info.installed { Text("Already installed · " + installed + " · kept") }
                    if !info.compatible { Text("Unsupported or changed manifest").foregroundStyle(.orange) }
                    Text("Permissions and sites · " + (info.permissions.isEmpty ? "None declared" : info.permissions.joined(separator: ", ")))
                        .foregroundStyle(.secondary).textSelection(.enabled)
                    ForEach(item.profiles.keys.sorted(), id: \.self) { source in
                        let on = item.profiles[source] == true
                        let target = model.proposedNames[source]
                        let title = source + (info.pinned.contains(source) ? " · Pinned" : "") + " → " + (target ?? "Unmapped")
                        if !on { Text(title + " · Disabled at source").foregroundStyle(.secondary) }
                        else {
                            Toggle(title, isOn: Binding(get: { model.review.extensionSources(item.id, item.profiles).contains(source) }, set: { selected in
                                if selected { model.review.disabledExtensions[item.id, default: []].remove(source) }
                                else { model.review.disabledExtensions[item.id, default: []].insert(source) }
                                model.reconcileExtensions()
                            })).disabled(!info.compatible || info.installed != nil || target == nil)
                        }
                    }
                    Divider()
                }
            }
        }
    }
}
