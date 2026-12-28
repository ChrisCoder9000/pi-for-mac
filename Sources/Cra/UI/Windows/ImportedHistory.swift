import AppKit
import SwiftUI

extension MainWindowController {
    /// Freeze the destination while this sheet is open. An imported link
    /// should never follow a later Space switch into another profile.
    func showImportedHistory() {
        guard let window, window.attachedSheet == nil else { return }
        let space = store.focusedSpaceID(window: windowID)
        guard !store.isIncognito(space: space) else {
            let alert = NSAlert()
            alert.messageText = "Open Imported History from a regular Space"
            alert.informativeText = "Private Spaces do not display saved visits."
            alert.beginSheetModal(for: window)
            return
        }
        let profile = store.profileID(space: space)
        let title = store.profiles.first(where: { $0.id == profile })?.name ?? "Default"
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 680, height: 520),
                            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        panel.title = "Imported History"
        panel.isReleasedWhenClosed = false
        panel.contentMinSize = NSSize(width: 520, height: 360)
        let close = { [weak panel, weak window] in
            if let window, let panel, window.attachedSheet === panel { window.endSheet(panel) }
        }
        let view = ImportedHistoryView(profile: profile, name: title, close: close) { [weak self] url in
            guard let self, self.store.spaces[space] != nil,
                  self.store.profileID(space: space) == profile, !self.store.isIncognito(space: space),
                  let components = URLComponents(string: url), ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
                  components.host?.isEmpty == false, components.user == nil, components.password == nil else { return }
            close()
            _ = self.store.createTab(url: url, in: space, window: self.windowID)
        }
        panel.contentView = NSHostingView(rootView: view)
        window.beginSheet(panel)
    }
}

private struct ImportedHistoryView: View {
    let profile: UUID?
    let name: String
    let close: () -> Void
    let open: (String) -> Void
    @State private var search = ""
    @State private var page = 0
    @State private var records = PiVisitTimeline.Page()
    @State private var revision = 0
    @State private var removing: PiVisitTimeline.Batch?
    @State private var notice = ""
    @State private var loading = true

    private struct Request: Equatable {
        let search: String
        let page: Int
        let revision: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(name, systemImage: "person.crop.circle").font(.headline).lineLimit(1)
                Spacer()
                Menu("Undo Import…") {
                    ForEach(records.batches) { batch in
                        Button("\(batch.date.formatted(date: .abbreviated, time: .standard)) · \(batch.count) visits") {
                            removing = batch
                        }
                    }
                }
                .fixedSize()
                .disabled(records.batches.isEmpty || loading)
            }
            TextField("Search imported titles and URLs", text: $search)
                .textFieldStyle(.roundedBorder)
                .onChange(of: search) { _ in page = 0 }
            List(records.entries) { entry in
                Button { open(entry.url) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: entry.typed ? "keyboard" : "clock")
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                            .accessibilityLabel(entry.typed ? "Typed" : "Visited")
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: entry.title.isEmpty ? entry.url : entry.title).lineLimit(1)
                            if !entry.title.isEmpty && entry.title != entry.url {
                                Text(verbatim: entry.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 12)
                        Text(ImportedTypedHistory.chromiumDate(entry.stamp).formatted(date: .abbreviated, time: .standard))
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 4).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            .disabled(loading)
            .overlay {
                if loading { ProgressView().controlSize(.small) }
                else if records.entries.isEmpty {
                    Text(search.isEmpty ? "Choose Individual visits when importing a browser to see them here." : "No matching visits.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(20)
                }
            }
            Text(notice.isEmpty ? "Only this profile’s imported visits appear here. Chromium keeps its own history." : notice)
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Previous") { page -= 1 }.disabled(loading || page == 0)
                Text("Page \(page + 1)").monospacedDigit()
                Button("Next") { page += 1 }.disabled(loading || !records.more)
                Spacer()
                Button("Done", action: close).keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .task(id: Request(search: search, page: page, revision: revision)) {
            loading = true
            do {
                if !search.isEmpty { try await Task.sleep(nanoseconds: 160_000_000) }
                let result = try await PiVisitTimeline.read(profile: profile, search: search, page: page)
                guard !Task.isCancelled else { return }
                records = result
            } catch {
                guard !Task.isCancelled else { return }
                records = .init()
                notice = "Could not read the visit timeline."
            }
            loading = false
        }
        .alert("Undo this visit import?", isPresented: Binding(get: { removing != nil },
                set: { if !$0 { removing = nil } }), presenting: removing) { batch in
            Button("Undo Import", role: .destructive) {
                do {
                    let removed = try PiVisitTimeline.undo(batch.id, profile: profile)
                    notice = "Removed \(removed) visits from this profile."
                    page = 0
                    revision += 1
                } catch { notice = "Could not undo this import." }
            }
            Button("Cancel", role: .cancel) {}
        } message: { batch in
            Text("Remove the remaining \(batch.count) visits added to \(name) in this batch? Other imports, local suggestions and Chromium history stay in place.")
        }
    }
}
