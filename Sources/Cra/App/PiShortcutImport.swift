import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A deliberately explicit review. Opening this window does not scan any browser profile.
@MainActor
final class PiShortcutImport: NSObject, NSWindowDelegate {
    private static let shared = PiShortcutImport()
    private var window: NSWindow?

    static func present() {
        if let window = shared.window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 565),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "Import Shortcuts"
        window.isReleasedWhenClosed = false
        window.delegate = shared
        window.contentView = NSHostingView(rootView: PiShortcutReview(close: { [weak window] in window?.close() }))
        window.minSize = NSSize(width: 710, height: 510)
        window.center()
        shared.window = window
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { window = nil }

    static func pinTitle(_ id: UUID) -> String? {
        guard let app = NSApp.delegate as? AppDelegate,
              KeyBindingRegistry.shared.canSwitchToTab(id) else { return nil }
        return app.store.item(id)?.displayTitle
    }

    static func gestures() -> [String: Bool] {
        guard let app = NSApp.delegate as? AppDelegate else { return [:] }
        return PiShortcutState.gestureValues(app.store.settings)
    }

    static func writeGestures(_ values: [String: Bool]) -> Bool {
        guard let app = NSApp.delegate as? AppDelegate else { return false }
        var settings = app.store.settings
        PiShortcutState.setGestures(values, on: &settings)
        app.store.settings = settings
        app.store.flushSaves()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let persisted = try? Data(contentsOf: AppPaths.file("settings.json")),
              let saved = try? decoder.decode(AppSettings.self, from: persisted) else { return false }
        return PiShortcutState.gestureValues(saved) == values
    }
}

@MainActor
private struct PiShortcutReview: View {
    private let registry = KeyBindingRegistry.shared
    let close: () -> Void
    @State private var plan: PiShortcutPlan?
    @State private var source: URL?
    @State private var original: Data?
    @State private var reviewingArcGestures = false
    @State private var reviewingArcBindings = false
    @State private var message = ""
    @State private var failure = ""
    @State private var readFailed = false
    @State private var canUndo = FileManager.default.fileExists(atPath: PiShortcutChange.journal.path)
    @State private var confirmUndo = false
    @State private var undoReview: PiShortcutChange.UndoReview?
    @State private var confirmReplace = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 14) {
                Image(systemName: "keyboard").font(.system(size: 28)).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Shortcuts and gestures").font(.title2.bold())
                    Text("Review selected items before changing Pi. Unlisted commands keep their current settings.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            HStack {
                Button("Choose JSON…", action: open)
                Button("Arc Gestures…") {
                    do { load(try PiShortcutFile.arcGestures(), url: nil, arcGestures: true) }
                    catch { readFailed = true; failure = error.localizedDescription }
                }
                .help("Read only Arc’s saved Peek and Little Window preferences for review.")
                Button("Try sample") { load(PiShortcutFile.sample, url: nil) }
                Spacer()
                Button("Export Shortcuts…", action: export)
                    .help("Save shortcut overrides and four link preferences as JSON.")
            }
            if let plan {
                preview(plan)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: message.isEmpty ? "doc.text.magnifyingglass" : "checkmark.circle")
                        .font(.system(size: 34)).foregroundStyle(Color.accentColor)
                    Text(message.isEmpty ? "Choose a shortcut file" : message).font(.headline)
                    Text("Choose Arc’s StorableKeyBindings.json, a Pi export or keybindings.json. Arc Gestures reads only saved Peek and Little Window preferences. The sample is only a preview.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
            }
            Divider()
            HStack(spacing: 12) {
                if canUndo { Button("Undo Last Import…", action: reviewUndo) }
                if plan != nil || readFailed {
                    Button("Counts…") {
                        var counts = plan?.counts() ?? PiImportCounts(.shortcuts)
                        if readFailed { counts.record(.source, .failed) }
                        PiImportCountReview.show(counts)
                    }
                }
                Spacer()
                Button(plan == nil ? "Done" : "Cancel", action: close).keyboardShortcut(.cancelAction)
                if let plan {
                    let result = plan.result()
                    Button("Apply \(result.count) Changes") {
                        if canUndo { confirmReplace = true } else { apply() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled((source == nil && !reviewingArcGestures) || result.count == 0 || !result.conflicts.isEmpty)
                }
            }
        }
        .padding(22)
        .frame(minWidth: 666, minHeight: 450)
        .alert("Review needed", isPresented: Binding(get: { !failure.isEmpty }, set: { if !$0 { failure = "" } })) {
            Button("OK") { failure = "" }
        } message: { Text(failure) }
        .alert("Undo the last shortcut import?", isPresented: $confirmUndo, presenting: undoReview) { review in
            Button("Cancel", role: .cancel) {}
            Button("Undo Import") { undo(review) }
        } message: { review in
            if review.keeping.isEmpty {
                Text("Pi will restore affected shortcuts and gestures. Other edits will be kept.")
            } else {
                Text("Pi will restore \(review.restoring.count) settings and keep \(review.keeping.count) that you edited or that would conflict with newer shortcuts. This uses the last undo record.")
            }
        }
        .alert("Replace the previous undo record?", isPresented: $confirmReplace) {
            Button("Cancel", role: .cancel) {}
            Button("Apply Changes") { apply() }
        } message: { Text("Only the most recent shortcut import can be undone here.") }
    }

    @ViewBuilder private func preview(_ value: PiShortcutPlan) -> some View {
        let result = value.result()
        let available = value.available
        HStack {
            Text(reviewingArcGestures ? "Arc link preferences" : source?.lastPathComponent ?? "Sample · preview only")
                .font(.headline).lineLimit(1)
            Text("\(available.count) available · \(value.entries.count - available.count) unresolved")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
            Button("Select Available") { plan?.selected = available }
            Button("Clear Selection") { plan?.selected = [] }
        }
        if reviewingArcBindings {
            Text("Arc version 1 · Check every assignment and removal. The record format is inferred from Arc’s app metadata.")
                .font(.caption).foregroundStyle(.secondary)
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(value.entries) { entry in
                    row(entry, in: value, result: result)
                    Divider()
                }
            }
            .padding(.horizontal, 12)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        if !result.conflicts.isEmpty || !result.displaced.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(result.conflicts.enumerated()), id: \.offset) { _, text in
                        Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    ForEach(Array(result.displaced.enumerated()), id: \.offset) { _, text in
                        Label(text, systemImage: "arrow.right.circle")
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 68)
        }
        Text("Changes apply to this Pi profile. If settings sync is enabled, changes can reach your other devices.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func row(_ entry: PiShortcutFile.Entry, in value: PiShortcutPlan, result: PiShortcutPlan.Result) -> some View {
        let reason = value.reason(entry)
        let selected = Binding(get: { value.selected.contains(entry.id) }, set: { on in
            if on { plan?.selected.insert(entry.id) } else { plan?.selected.remove(entry.id) }
        })
        return HStack(spacing: 14) {
            Toggle(isOn: selected) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(value.title(entry.target)).fontWeight(.medium).lineLimit(2)
                    if entry.source != entry.target {
                        Text(String(entry.source.prefix(80))).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
                .toggleStyle(.checkbox).disabled(reason != nil).frame(maxWidth: .infinity, alignment: .leading)
            if let reason {
                Text(reason).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                switch entry.choice {
                case .keys(let keys, let priority):
                    let current = value.actions.first { $0.id == entry.target }?.shortcuts ?? []
                    let inherited = value.before.keys.shortcuts[entry.target] == nil
                    let existing = value.before.keys.priority(for: entry.target)
                    keyCell(current, caption: inherited ? "Current default" : "Current · \(existing.title)")
                    keyCell(keys, caption: keys.isEmpty ? "Remove shortcut" : "Incoming · \((priority ?? existing).title)")
                    if result.conflicts.isEmpty {
                        let after = result.state.keys.shortcuts[entry.target] ?? (selected.wrappedValue ? [] : current)
                        keyCell(after, caption: after == current && !selected.wrappedValue ? "Unchanged" : "After applying")
                    } else {
                        Text("Resolve conflicts").foregroundStyle(.secondary).frame(width: 134)
                    }
                case .gesture(let on):
                    Text(value.before.gestures[entry.target] == true ? "On" : "Off").foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    Text(on ? "Turn on" : "Turn off").fontWeight(.medium)
                case .unavailable: EmptyView()
                }
            }
        }.padding(.vertical, 11)
    }

    private func keyCell(_ keys: [KeyChord], caption: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(keys.isEmpty ? "No shortcut" : keys.map(\.display).joined(separator: "  ·  ")).font(.body.monospaced())
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }.frame(width: 134, alignment: .leading)
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Preview"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { load(try PiShortcutFile.read(url), url: url) }
        catch { readFailed = true; failure = error.localizedDescription }
    }

    private func load(_ data: Data, url: URL?, arcGestures: Bool = false) {
        do {
            readFailed = false
            let file = try PiShortcutFile(data: data, isPiBackup: url?.lastPathComponent == "keybindings.json")
            guard !file.entries.isEmpty else {
                finish("Arc has no saved shortcut overrides. Pi is unchanged.")
                return
            }
            var new = PiShortcutPlan(file: file, registry: registry, gestures: PiShortcutImport.gestures(), menu: NSApp.mainMenu,
                                     pinTitle: PiShortcutImport.pinTitle)
            reviewingArcGestures = arcGestures
            reviewingArcBindings = file.arcVersionOne
            if url == nil && !arcGestures { new.selected = new.available }
            plan = new
            source = url
            original = data
            message = ""
        } catch { readFailed = true; failure = error.localizedDescription }
    }

    private func apply() {
        guard let plan, let original, reviewingArcGestures || source != nil else { return }
        do {
            let current = try source.map { try PiShortcutFile.read($0) } ?? PiShortcutFile.arcGestures()
            guard current == original,
                  registry.actions + registry.tabActions == plan.actions else {
                throw PiShortcutFile.Problem("The source or available commands changed. Open the file again.")
            }
            let file = try PiShortcutFile(data: original, isPiBackup: source?.lastPathComponent == "keybindings.json")
            var fresh = PiShortcutPlan(file: file, registry: registry, gestures: PiShortcutImport.gestures(), menu: NSApp.mainMenu,
                                     pinTitle: PiShortcutImport.pinTitle)
            fresh.selected = plan.selected
            let result = fresh.result()
            let targetsUnchanged = plan.entries.allSatisfy {
                !plan.selected.contains($0.id) || fresh.title($0.target) == plan.title($0.target)
            }
            guard targetsUnchanged, fresh.before == plan.before, result.conflicts.isEmpty, result.count > 0 else {
                throw PiShortcutFile.Problem("The preview has changed. Reopen the file to check the selected items.")
            }
            try PiShortcutChange(before: plan.before, after: result.state).commit(
                registry: registry, gestures: PiShortcutImport.gestures, write: PiShortcutImport.writeGestures)
            finish("Applied \(result.count) changes")
        } catch { failure = error.localizedDescription }
    }

    private func reviewUndo() {
        do {
            let last = try PiShortcutChange.last()
            let current = PiShortcutState(keys: registry.importSnapshot, gestures: PiShortcutImport.gestures())
            let review = try last.reviewUndo(current: current, defaults: registry.importDefaults)
            guard !review.restoring.isEmpty || review.keeping.isEmpty else {
                throw PiShortcutFile.Problem("No remaining shortcut can be restored without changing a later edit. Pi kept the undo record.")
            }
            undoReview = review
            confirmUndo = true
        } catch { failure = error.localizedDescription }
    }

    private func undo(_ review: PiShortcutChange.UndoReview) {
        do {
            try review.apply(registry: registry, gestures: PiShortcutImport.gestures, write: PiShortcutImport.writeGestures)
            finish(review.keeping.isEmpty ? "Restored previous shortcuts and gestures" :
                   "Restored \(review.restoring.count) settings · Kept \(review.keeping.count)")
        } catch { failure = error.localizedDescription }
    }

    private func finish(_ summary: String) {
        source = nil
        reviewingArcGestures = false
        reviewingArcBindings = false
        original = nil
        plan = nil
        message = summary
        canUndo = FileManager.default.fileExists(atPath: PiShortcutChange.journal.path)
    }

    private func export() {
        struct Export: Encodable {
            let format = "pi.shortcuts.v1"
            let shortcuts: KeyBindingOverrides
            let gestures: [String: Bool]
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Pi Shortcuts.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(Export(shortcuts: registry.importSnapshot, gestures: PiShortcutImport.gestures()))
            try data.write(to: url, options: .atomic)
        } catch { failure = error.localizedDescription }
    }
}

extension PiShortcutPlan {
    func counts() -> PiImportCounts {
        var counts = PiImportCounts(.shortcuts)
        let changes = result()
        for entry in entries {
            let id = entry.target
            let category: PiImportCounts.Item = PiShortcutFile.gestures[id] != nil ? .gestures : .shortcuts
            if reason(entry) != nil {
                counts.record(category, PinnedTabShortcut.tabID(for: id) != nil ? .unresolved : .unsupported)
            } else if !selected.contains(entry.id) { counts.record(category, .exclude) }
            else if !changes.conflicts.isEmpty { counts.record(category, .unresolved) }
            else if before.gestures[id] == changes.state.gestures[id] &&
                    before.keys.shortcuts[id] == changes.state.keys.shortcuts[id] &&
                    before.keys.priorities[id] == changes.state.keys.priorities[id] {
                counts.record(category, .existing)
            } else { counts.record(category, .replace) }
        }
        return counts
    }
}
