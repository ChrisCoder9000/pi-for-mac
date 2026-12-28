import Foundation
import CraCore

@main @MainActor private enum PiSelectedSyncTests {
    static let fs = FileManager.default
    static func snapshot(_ root: URL) throws -> [String:Data] {
        var result: [String:Data] = [:]
        for name in try fs.subpathsOfDirectory(atPath: root.path) {
            let item = root.appendingPathComponent(name)
            if try item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                result[name] = try Data(contentsOf: item)
            } else { result[name] = Data() }
        }
        return result
    }
    static func main() async throws {
        let local = AppPaths.supportDir
        guard local.path.contains("/pi-selection-"), local.lastPathComponent == "app" else { exit(3) }
        let parent = local.deletingLastPathComponent()
        let folder = parent.appendingPathComponent("destination", isDirectory: true)
        let full = folder.appendingPathComponent("Pi", isDirectory: true)
        try fs.createDirectory(at: full, withIntermediateDirectories: true)
        let marker = "LOCAL_ONLY"
        let original = Data("Already here".utf8)
        try original.write(to: full.appendingPathComponent("manifest.json"))
        let clock = ManualScheduler()
        let store = SidebarStore(clock: clock)
        let home = store.orderedSpaces.first!
        let second = store.createProfile(name: marker)
        let omit = store.createSpace(title: marker, emoji: "")
        store.setProfile(second.id, forSpace: omit.id)
        let pin = store.createTab(url: "https://example.test/keep", in: home.id, pinned: true)
        let today = store.createTab(url: "https://example.test/today", in: home.id)
        _ = store.createTab(url: "https://example.test/LOCAL_ONLY", in: omit.id, pinned: true)
        _ = store.createTab(url: "file:///synthetic/LOCAL_ONLY", in: home.id)
        _ = store.createTab(url: "pinote:///" + UUID().uuidString, title: marker, in: home.id)
        let privateWindow = store.addIncognitoWindow(frame: nil)
        _ = store.createTab(url: "https://example.test/LOCAL_ONLY", in: privateWindow.focusedSpaceID, window: privateWindow.id)
        for id in [home.id, omit.id] {
            let title = id == home.id ? "Archive item" : marker
            store.appendArchived(ArchivedItem(archivedAt: clock.now, reason: .manual, sourceSpaceID: id, wasPinned: false,
                                             item: .tab("https://example.test/archive", title: title, parent: nil)))
        }
        store.touchAfterImport()
        store.flushSaves()
        let noteStore = PiNoteStore(root: local, profile: nil)
        let approved = try noteStore.create(title: "Approved", body: "Text π")
        _ = try PiNoteStore(root: local, profile: second.id).create(title: marker, body: marker)
        var boost = Boost(host: "www.example.test", name: "Visual")
        boost.css = marker
        boost.js = marker
        boost.zapped = [marker]
        boost.enabled = true
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try enc.encode([boost]).write(to: AppPaths.file("boosts.json"))
        try enc.encode(KeyBindingOverrides(shortcuts: ["newWindow":[],"extension-LOCAL_ONLY":[]])).write(to: AppPaths.file("keybindings.json"))
        let fileName = UUID().uuidString + ".png"
        let picture = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        var capture = Easel.Capture(url: "https://example.test", title: "Test", image: fileName, captured: clock.now)
        capture.live = true
        let board = Easel(title: "Board", items: [.init(kind: .capture(capture), frame: .init(x: 0,y: 0,width: 100,height: 100))])
        let easels = AppPaths.file(SettingsSync.easelsName)
        let pictures = easels.appendingPathComponent(board.id.uuidString)
        try fs.createDirectory(at: pictures, withIntermediateDirectories: true)
        try picture.write(to: pictures.appendingPathComponent(fileName))
        try enc.encode(board).write(to: easels.appendingPathComponent(board.id.uuidString + ".json"))
        let sync = SettingsSyncService(store: store, clock: clock, deviceID: "test-device")
        let feed = PiSelectiveSync()
        feed.start(sync)
        let before = try snapshot(local)
        let remoteBefore = try snapshot(folder)
        var scope = PiSyncScope(deviceID: sync.deviceID, alias: "Lab Mac", destination: folder,
                                spaces: [home.id,omit.id])
        scope.spaces.remove(omit.id)
        let plan = try await feed.payload(scope)
        precondition(plan.counts["Web pages"] == 1 && plan.counts["Spaces"] == 1)
        precondition(plan.files.count == 2 && feed.job == nil && sync.device == "Mac")
        let cancelled = try snapshot(local)
        let afterCancel = try snapshot(folder)
        precondition(cancelled == before && remoteBefore == afterCancel)
        print("PASS  Deselected a Space, previewed pins only and cancelled without local or destination writes")
        let decode = JSONDecoder()
        scope.today = true
        scope.appearance = true
        scope.archive = true
        scope.notes = true
        scope.shortcuts = true
        scope.easels = true
        scope.boosts = true
        let reviewed = try await feed.payload(scope)
        let manifest = try decode.decode(PiScopePayload.Manifest.self, from: reviewed.files["Selected Manifest.json"]!)
        precondition(manifest.version == 1 && manifest.alias == scope.alias && manifest.categories.count == 8)
        precondition(manifest.spaces == [home.id] && manifest.profiles == [home.id.uuidString:"Default"])
        precondition(Set(manifest.sidebarItems) == [pin.id,today.id])
        precondition(reviewed.counts["Web pages"] == 2 && reviewed.counts["Notes"] == 1 && reviewed.counts["Archive entries"] == 1)
        precondition(reviewed.counts["Shortcut overrides"] == 1 && reviewed.counts["Visual Boosts"] == 1 && reviewed.counts["Easels"] == 1)
        for (name,data) in reviewed.files {
            precondition(!String(decoding: data, as: UTF8.self).contains(marker), name)
            if name != "Selected Manifest.json" { precondition(manifest.hashes[name] == SettingsSyncService.hash(data)) }
        }
        let keys = try decode.decode(KeyBindingOverrides.self, from: reviewed.files["Shortcuts.json"]!)
        precondition(keys.shortcuts["newWindow"] == [] && keys.shortcuts["extension-LOCAL_ONLY"] == nil)
        print("PASS  Explicit shortcut clear survived the selected archive. Unavailable extension shortcuts stayed local.")
        let spaces = try decode.decode(PiSpaceFile.self, from: reviewed.files["Spaces.json"]!)
        let restored = try spaces.plan()
        precondition(restored.tabCount == 2 && restored.spaces.count == 1)
        let visual = try decode.decode(PiDocumentArchive.self, from: reviewed.files["Visual Boosts.json"]!).boosts[0]
        precondition(!visual.enabled && visual.id == boost.id && visual.js.isEmpty && visual.css.isEmpty && visual.zapped.isEmpty)
        let savedBoard = try decode.decode(PiDocumentArchive.self, from: reviewed.files["Easel-" + board.id.uuidString + ".json"]!).easels[0]
        guard case .capture(let saved) = savedBoard.easel.items[0].kind, saved.live == false else { fatalError() }
        precondition(savedBoard.pictures.count == 1)
        print("PASS  Eight categories, alias, stable IDs, verified digests, selected profile, web tabs, static capture and inert styles")
        // Vary every independent category, including non-sidebar-only jobs.
        let boardName = "Easel-" + board.id.uuidString + ".json"
        for mask in 1...255 {
            var picked = scope
            func flag(_ bit: Int) -> Bool { (mask & (1 << bit)) != 0 }
            picked.sidebar = flag(0)
            picked.today = flag(1)
            picked.archive = flag(2)
            picked.appearance = flag(3)
            picked.shortcuts = flag(4)
            picked.notes = flag(5)
            picked.easels = flag(6)
            picked.boosts = flag(7)
            let result = try await feed.payload(picked)
            let report = try decode.decode(PiScopePayload.Manifest.self, from: result.files["Selected Manifest.json"]!)
            precondition(report.categories.count == mask.nonzeroBitCount)
            let hasSpaces = picked.sidebar || picked.today || picked.appearance
            precondition((result.files["Spaces.json"] != nil) == hasSpaces)
            precondition((result.files["Archive.json"] != nil) == picked.archive)
            precondition((result.files["Shortcuts.json"] != nil) == picked.shortcuts)
            precondition((result.files["Notes-Default.json"] != nil) == picked.notes)
            precondition((result.files[boardName] != nil) == picked.easels)
            precondition((result.files["Visual Boosts.json"] != nil) == picked.boosts)
            precondition(report.sidebarItems.contains(pin.id) == picked.sidebar)
            precondition(report.sidebarItems.contains(today.id) == picked.today)
            precondition(report.spaces == (hasSpaces || picked.archive || picked.notes ? [home.id] : []))
            for (file, bytes) in result.files {
                precondition(!String(decoding: bytes, as: UTF8.self).contains(marker), file)
            }
        }
        let afterAll = try snapshot(local)
        let beforeBegin = try snapshot(folder)
        precondition(before == afterAll && remoteBefore == beforeBegin)
        print("PASS  All 255 nonempty selections produced the expected categories and files with zero preview writes")
        let linked = parent.appendingPathComponent("redirect")
        try fs.createSymbolicLink(at: linked, withDestinationURL: folder)
        var redirected = scope
        redirected.destination = linked
        do { _ = try reviewed.publish(redirected); fatalError("wrote through a symbolic link") }
        catch { }
        let afterRedirect = try snapshot(folder)
        precondition(afterRedirect == remoteBefore)
        print("PASS  Redirected destination rejected without changing its target")
        do { try await feed.begin(scope, reviewed: plan.fingerprint); fatalError("accepted stale preview") }
        catch { precondition(feed.job == nil) }
        try await feed.begin(scope, reviewed: reviewed.fingerprint)
        precondition(feed.job != nil && sync.device == "Lab Mac")
        let first = try snapshot(folder)
        precondition(first.count > remoteBefore.count && first["Pi/manifest.json"] == original)
        await feed.refresh()
        let repeated = try snapshot(folder)
        precondition(first == repeated)
        let journal = SettingsSyncService.sidebarRecoveryFile
        try Data("interrupted".utf8).write(to: journal)
        do {
            _ = try await feed.payload(scope)
            fatalError("Read a partial sidebar during recovery")
        } catch { precondition((error as NSError).code == NSFileReadNoPermissionError) }
        await feed.refresh()
        let duringUndo = try snapshot(folder)
        precondition(first == duringUndo && feed.message?.contains("Undo Last Sidebar Import") == true)
        try fs.removeItem(at: journal)
        await feed.refresh()
        let afterUndo = try snapshot(folder)
        precondition(first == afterUndo && sync.error == nil)
        print("PASS  Interrupted sidebar undo paused selective sync and preserved its last complete copy")
        let broken = try noteStore.save(approved, title: approved.title, body: "Edited ![missing](pending.png)")
        do {
            _ = try await feed.payload(scope)
            fatalError("Missing picture accepted for publication")
        } catch PiDocumentArchive.Failure.missing {}
        var skipNotes = scope
        skipNotes.notes = false
        let stillAvailable = try await feed.payload(skipNotes)
        precondition(stillAvailable.files["Notes-Default.json"] == nil)
        await feed.refresh()
        let whileMissing = try snapshot(folder)
        precondition(first == whileMissing && feed.message?.contains("missing picture") == true)
        _ = try noteStore.save(broken, title: "Fixed", body: "The complete edited note")
        print("PASS  A missing Note picture blocked publication without a partial revision. Excluding Notes remained possible. The original stayed editable.")
        _ = store.createTab(url: "https://example.test/updated", in: home.id)
        await feed.refresh()
        let updated = try snapshot(folder)
        precondition(updated.count > first.count && first.allSatisfy { updated[$0.key] == $0.value })
        let other = PiSelectiveSync()
        let foreignSync = SettingsSyncService(store: store, clock: clock, deviceID: "another-device")
        other.start(foreignSync)
        precondition(other.job == nil && foreignSync.device == "Mac")
        let restarted = PiSelectiveSync()
        restarted.start(sync)
        precondition(restarted.job?.id == scope.id)
        store.setProfile(second.id, forSpace: home.id)
        await restarted.refresh()
        let protected = try snapshot(folder)
        precondition(protected == updated)
        try restarted.stop()
        let stopped = PiSelectiveSync()
        stopped.start(sync)
        let final = try snapshot(folder)
        precondition(stopped.job == nil && final == updated)
        print("PASS  Stale preview refused, unchanged data skipped, new revision appended, prior data preserved, restart, device isolation, profile change paused and stop retained earlier files")
    }
}
