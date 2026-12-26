import AppKit
import CryptoKit
import UniformTypeIdentifiers

/// A portable list of window selections. The file never contains pages to navigate to.
/// Restore only points at an existing ordinary Space and, optionally, one of its tabs.
struct PiWorkspaceFile: Codable {
    struct Record: Codable {
        var kind = "regular"
        var spaceID: UUID?
        var spaceTitle: String?
        var profile: String?
        var tabID: UUID?
        var tabMatch: String?
    }
    let piWorkspaceFormat: Int
    var windows: [Record]

    init(windows: [Record]) {
        piWorkspaceFormat = 1
        self.windows = windows
    }

    struct Problem: LocalizedError {
        var errorDescription: String?
        init(_ value: String) { errorDescription = value }
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 1_048_576,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(json.keys) == ["piWorkspaceFormat", "windows"],
              let version = json["piWorkspaceFormat"] as? NSNumber, CFGetTypeID(version) != CFBooleanGetTypeID(),
              version.stringValue == "1", let rows = json["windows"] as? [[String: Any]],
              (1...128).contains(rows.count) else {
            throw Problem("Choose a Pi workspace JSON file with 1–128 windows.")
        }
        let allowed: Set<String> = ["kind", "spaceID", "spaceTitle", "profile", "tabID", "tabMatch"]
        let records = rows.map { row -> Record in
            // Discard fields on excluded windows before even trying to map the Space.
            if let kind = row["kind"] as? String, ["private", "incognito", "blank"].contains(kind) {
                return Record(kind: kind)
            }
            guard Set(row.keys).isSubset(of: allowed),
                  row["kind"] as? String == "regular",
                  let data = try? JSONSerialization.data(withJSONObject: row),
                  let record = try? JSONDecoder().decode(Record.self, from: data),
                  (record.spaceTitle?.count ?? 0) <= 1024, (record.profile?.count ?? 0) <= 512,
                  record.tabMatch.map({ $0.count == 64 && $0.allSatisfy(\.isHexDigit) }) != false
            else { return Record(kind: "unsupported") }
            return record
        }
        return Self(windows: records)
    }

    /// The digest is only a comparison key for imported Spaces with fresh UUIDs. Avoid carrying
    /// raw browsing addresses in portable exports. Space and profile names are still personal.
    static func matchKey(_ address: String) -> String? {
        guard let parts = URLComponents(string: address), let scheme = parts.scheme?.lowercased(),
              ["http", "https"].contains(scheme), parts.host?.isEmpty == false,
              parts.user == nil, parts.password == nil, !address.contains("\\") else { return nil }
        return SHA256.hash(data: Data(address.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    struct Page {
        let id: UUID
        let title: String
        let key: String?
    }

    struct Destination {
        let id: UUID
        let name: String
        let profile: String?
        let pages: [Page]
    }

    struct Decision: Equatable {
        enum Status: Equatable {
            case ready, confirm, missingSpace, ambiguousSpace, missingTab, ambiguousTab, excludedPrivate, excludedBlank, unsupported
        }
        let status: Status
        var space: UUID?
        var tab: UUID?
        var label: String
        var canOpen: Bool { status == .ready || status == .confirm }
    }

    func preview(_ spaces: [Destination]) -> [Decision] {
        windows.map { record in
            switch record.kind {
            case "private", "incognito": return Decision(status: .excludedPrivate, label: "Private window excluded")
            case "blank": return Decision(status: .excludedBlank, label: "Blank Window excluded")
            case "regular": break
            default: return Decision(status: .unsupported, label: "Unsupported window record")
            }
            let title = record.spaceTitle ?? "Unnamed Space"
            let sameID = spaces.first { $0.id == record.spaceID }
            let candidates = spaces.filter { $0.name == record.spaceTitle && $0.profile == record.profile }
            guard let space = sameID ?? (candidates.count == 1 ? candidates.first : nil) else {
                if candidates.count > 1 {
                    return Decision(status: .ambiguousSpace, label: "\(title) · More than one Space matches")
                }
                return Decision(status: .missingSpace, label: "\(title) · Space or profile unavailable")
            }
            let label = "\(space.name) · \(space.profile ?? "Default")"
            var needsConfirmation = sameID == nil || space.profile != record.profile
            var page: Page?
            if record.tabID != nil || record.tabMatch != nil {
                if let exact = space.pages.first(where: { $0.id == record.tabID }) {
                    page = exact
                    if let key = record.tabMatch, exact.key != key { needsConfirmation = true }
                } else {
                    let matches = space.pages.filter { $0.key != nil && $0.key == record.tabMatch }
                    guard matches.count == 1 else {
                        return matches.isEmpty ? Decision(status: .missingTab, label: "\(label) · Tab unavailable")
                            : Decision(status: .ambiguousTab, label: "\(label) · Multiple tabs match")
                    }
                    page = matches.first
                    needsConfirmation = true
                }
            }
            let detail = page.map { $0.title.isEmpty ? "Untitled tab" : $0.title } ?? "No selected tab"
            return Decision(status: needsConfirmation ? .confirm : .ready, space: space.id, tab: page?.id,
                            label: "\(label) · \(detail)" + (needsConfirmation ? " · Confirm match" : ""))
        }
    }
}

extension PiWorkspaceFile {
    static func counts(_ rows: [Decision], selected: Set<Int>) -> PiImportCounts {
        var summary = PiImportCounts(.windows)
        for (index, row) in rows.enumerated() {
            switch row.status {
            case .excludedBlank, .excludedPrivate: summary.record(.windows, .exclude)
            case .unsupported: summary.record(.windows, .unsupported)
            case .ready, .confirm: summary.record(.windows, selected.contains(index) ? .add : .exclude)
            case .missingSpace, .ambiguousSpace, .missingTab, .ambiguousTab: summary.record(.windows, .unresolved)
            }
        }
        return summary
    }
}

@MainActor
enum PiWindowRecovery {
    static func present() {
        guard let app = NSApp.delegate as? AppDelegate else { return }
        let dialog = NSAlert()
        dialog.messageText = "Window workspace"
        dialog.informativeText = "Save your open windows or match a saved workspace to existing Spaces and tabs. Restore the sidebar first if you moved to a different Mac.\n\nPrivate and Blank Windows, passwords, cookies and sign-in sessions are excluded."
        dialog.addButton(withTitle: "Preview Workspace…")
        dialog.addButton(withTitle: "Save Workspace…")
        dialog.addButton(withTitle: "Cancel")
        do {
            switch dialog.runModal() {
            case .alertFirstButtonReturn:
                do { try load(app) }
                catch {
                    let failure = NSAlert()
                    failure.messageText = "Workspace unavailable"
                    failure.informativeText = error.localizedDescription
                    failure.addButton(withTitle: "Cancel")
                    failure.addButton(withTitle: "Counts…")
                    if failure.runModal() == .alertSecondButtonReturn {
                        var counts = PiImportCounts(.windows)
                        counts.record(.source, .failed)
                        PiImportCountReview.show(counts)
                    }
                }
            case .alertSecondButtonReturn: try save(app)
            default: break
            }
        } catch { notify("Workspace unavailable", error.localizedDescription) }
    }

    private static func notify(_ title: String, _ detail: String) {
        let notice = NSAlert()
        notice.messageText = title
        notice.informativeText = detail
        notice.runModal()
    }

    private static func save(_ app: AppDelegate) throws {
        let store = app.store
        let windows = app.mainWindows.compactMap { window -> PiWorkspaceFile.Record? in
            guard !window.isStandalone, window.window?.isVisible == true || window.window?.isMiniaturized == true,
                  let space = store.space(window.focusedSpaceID), !store.isStandalone(space: space.id) else { return nil }
            let id = window.selectedTabID.flatMap { store.isInSpace($0, space.id) ? $0 : nil }
            var key: String?
            if let id, let tab = store.item(id)?.tab {
                key = PiWorkspaceFile.matchKey(store.isPinned(id) && !tab.savedURL.isEmpty ? tab.savedURL : tab.url)
            }
            return .init(spaceID: space.id, spaceTitle: space.title, profile: store.profile(space.profileID)?.name,
                         tabID: id, tabMatch: key)
        }
        guard !windows.isEmpty else { throw PiWorkspaceFile.Problem("No ordinary browser windows are open.") }
        let file = PiWorkspaceFile(windows: windows)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let bytes = try encoder.encode(file)
        _ = try PiWorkspaceFile.decode(bytes)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Pi Workspace.json"
        panel.allowedContentTypes = [.json]
        panel.message = "Includes \(windows.count) regular windows, Space and profile names, local identifiers and tab matching codes. Keep this file private."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try bytes.write(to: url, options: .atomic)
    }

    static func inventory(_ app: AppDelegate) -> [PiWorkspaceFile.Destination] {
        let store = app.store
        return store.orderedSpaces.compactMap { space in
            guard !store.isStandalone(space: space.id) else { return nil }
            let pages = [space.favoritesContainerID, space.pinnedContainerID, space.todayContainerID]
                .flatMap { store.tabs(under: $0) }.compactMap { item -> PiWorkspaceFile.Page? in
                    guard let tab = item.tab else { return nil }
                    let address = store.isPinned(item.id) && !tab.savedURL.isEmpty ? tab.savedURL : tab.url
                    return .init(id: item.id, title: item.displayTitle, key: PiWorkspaceFile.matchKey(address))
                }
            return .init(id: space.id, name: space.title, profile: store.profile(space.profileID)?.name, pages: pages)
        }
    }

    private static func read(_ url: URL) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard url.isFileURL, info.isRegularFile == true, info.isSymbolicLink != true,
              let bytes = info.fileSize, bytes <= 1_048_576 else {
            throw PiWorkspaceFile.Problem("Choose a local Pi workspace file up to 1 MB.")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: 1_048_577) ?? Data()
    }

    private static func load(_ app: AppDelegate) throws {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.prompt = "Preview"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bytes = try read(url)
        let file = try PiWorkspaceFile.decode(bytes)
        let rows = file.preview(inventory(app))
        let available = rows.filter(\.canOpen).count
        let alert = NSAlert()
        alert.messageText = "Review \(rows.count) window records"
        alert.informativeText = "\(available) can open. Select the windows to add. Name-based matches require confirmation. Your existing tabs stay in place."
        let height: CGFloat = 33
        let list = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: height * CGFloat(rows.count)))
        let buttons = rows.enumerated().map { index, row -> NSButton in
            let text = row.label.components(separatedBy: .newlines).joined(separator: " ")
            let box = NSButton(checkboxWithTitle: text, target: nil, action: nil)
            box.frame = NSRect(x: 4, y: list.bounds.height - height * CGFloat(index + 1), width: 418, height: height)
            box.cell?.lineBreakMode = .byTruncatingMiddle
            box.toolTip = text
            box.isEnabled = row.canOpen
            box.state = row.status == .ready && index < 8 ? .on : .off
            list.addSubview(box)
            return box
        }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: min(295, list.frame.height + 4)))
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.documentView = list
        list.scrollToVisible(buttons[0].frame)
        alert.accessoryView = scroll
        if available > 0 { alert.addButton(withTitle: "Open Selected") }
        alert.addButton(withTitle: available > 0 ? "Cancel" : "Done")
        alert.addButton(withTitle: "Counts…")
        let countsButton = alert.buttons.count - 1
        var chosen: [Int]
        while true {
            let response = alert.runModal()
            chosen = rows.indices.filter { rows[$0].canOpen && buttons[$0].state == .on }
            if response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue == countsButton {
                PiImportCountReview.show(PiWorkspaceFile.counts(rows, selected: Set(chosen)))
                continue
            }
            guard response == .alertFirstButtonReturn, available > 0 else { return }
            break
        }
        guard !chosen.isEmpty else { return }
        guard try read(url) == bytes, file.preview(inventory(app)) == rows else {
            throw PiWorkspaceFile.Problem("The file or destination changed. Preview the workspace again.")
        }
        let restored = open(rows, chosen: chosen, in: app)
        notify("Opened \(restored) of \(chosen.count) selected windows",
               "\(rows.count - chosen.count) records were left out. Close newly opened windows to remove them from this session.")
    }

    /// Open exactly the approved records, checking membership again before each window.
    static func open(_ rows: [PiWorkspaceFile.Decision], chosen: [Int], in app: AppDelegate) -> Int {
        var restored = 0
        for index in chosen where rows.indices.contains(index) && rows[index].canOpen {
            let row = rows[index]
            guard let sid = row.space, !app.store.isStandalone(space: sid),
                  row.tab.map({ app.store.isInSpace($0, sid) }) != false else { continue }
            let window = app.openNewWindow(space: sid, prompt: false)
            guard !window.isStandalone else { continue }
            app.store.selectTab(row.tab, in: sid, window: window.windowID)
            if window.focusedSpaceID == sid && window.selectedTabID == row.tab { restored += 1 }
        }
        return restored
    }
}
