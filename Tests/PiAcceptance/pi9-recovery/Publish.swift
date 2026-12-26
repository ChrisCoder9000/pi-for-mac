import Foundation
import CryptoKit
import CraCore

@main @MainActor private enum Publish {
    static func sidebar(_ root: URL, action: String) throws {
        let local = AppPaths.supportDir
        precondition(root.lastPathComponent.hasPrefix("pi9-offline.") && local.lastPathComponent == "clean")
        let folder = URL(fileURLWithPath: try String(contentsOf: root.appendingPathComponent("snapshot.path"), encoding: .utf8))
        precondition(folder.path.hasPrefix(root.appendingPathComponent("destination").path + "/"))
        let source = folder.appendingPathComponent("Spaces.json")
        let bytes = try PiDocumentArchive.bytes(source)
        let portable = try JSONDecoder().decode(PiSpaceFile.self, from: bytes)
        var plan = try portable.plan()
        plan.piSourceFile = source
        plan.piSourceHash = Data(SHA256.hash(data:bytes))
        for i in plan.spaces.indices { plan.spaces[i].piSourceID = "fixture.\(i)" }
        let notes = PiNoteStore(root: local, profile: nil)
        let before = try notes.index().entries
        precondition((2...3).contains(before.count) && before.contains { $0.title == "Kept locally" })
        let store = AppComposition(clock: ManualScheduler()).store
        if action == "restoreSidebar" {
            precondition(!PiSidebarHistory.available && store.orderedSpaces.count == 1)
            let original = store.orderedSpaces.first!
            let expected = plan.spaces.map { $0.title == original.title ? $0.title + " 2" : $0.title }
            let result = try PiSidebarHistory.commit(plan, in:store, expected:PiSidebarHistory.revision(in:store))
            precondition(result.spaceIDs.count == 2 && store.orderedSpaces.count == 3)
            let names = result.spaceIDs.compactMap { store.space($0)?.title }
            precondition(names == expected && store.space(original.id)?.title == original.title)
            precondition(store.orderedSpaces.filter { result.spaceIDs.contains($0.id) }.map(\.id) == result.spaceIDs)
            store.flushSaves()
            print("PASS Restored two ordered Spaces through the production sidebar checkpoint")
        } else {
            precondition(PiSidebarHistory.available && store.orderedSpaces.count == 3)
            try PiSidebarHistory.undo(in:store)
            precondition(store.orderedSpaces.count == 1)
            let after = try notes.index().entries
            precondition(after == before)
            print("PASS Sidebar undo survived restart. Separately restored Notes remained unchanged")
        }
    }

    static func main() async throws {
        let local = AppPaths.supportDir
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        if CommandLine.arguments.count == 3 { try sidebar(root,action:CommandLine.arguments[2]); return }
        precondition(root.lastPathComponent.hasPrefix("pi9-offline.") && local.lastPathComponent == "source")
        let fs = FileManager.default
        let target = root.appendingPathComponent("destination")
        let marker = "HIDDEN_SYNTHETIC_9"
        let clock = ManualScheduler()
        let store = SidebarStore(clock: clock)
        let home = store.orderedSpaces.first!
        let second = store.createProfile(name: "Travel")
        let travel = store.createSpace(title: "Away", emoji: "🌊")
        store.setProfile(second.id, forSpace: travel.id)
        store.setFavoritesShared(true)
        let favorite = store.createTab(url: "https://example.test/tile", in: home.id)
        store.addToFavorites(favorite.id, in: home.id)
        for (index, space) in [home, travel].enumerated() {
            _ = store.createTab(url: "https://example.test/pin/\(index)", in: space.id, pinned: true)
            _ = store.createTab(url: "https://example.test/today/\(index)", in: space.id)
            store.appendArchived(ArchivedItem(archivedAt: clock.now, reason: .manual, sourceSpaceID: space.id,
                wasPinned: false, item: .tab("https://example.test/closed/\(index)", title: "Closed", parent: nil)))
        }
        let profile = second.id.uuidString
        _ = store.createTab(url: "file:///synthetic/" + marker, title: marker, in: home.id)
        _ = store.createTab(url: "https://user:" + marker + "@example.test/path", title: marker, in: travel.id)
        let privateWindow = store.addIncognitoWindow(frame: nil)
        _ = store.createTab(url: "https://example.test/" + marker, title: marker,
                            in: privateWindow.focusedSpaceID, window: privateWindow.id)
        store.touchAfterImport()
        store.flushSaves()
        let picture = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        _ = try PiNoteStore(root: local, profile: nil).create(title: "Notebook", body: "Offline π ![map](map.png)",
                                                            pictures: ["map.png":picture])
        _ = try PiNoteStore(root: local, profile: second.id).create(title: "Notebook", body: "Second profile")
        var boost = Boost(host: "example.test", name: "Visual")
        boost.css = marker
        boost.js = marker
        boost.zapped = [marker]
        boost.enabled = true
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode([boost]).write(to: AppPaths.file("boosts.json"))
        try encoder.encode(KeyBindingOverrides(shortcuts: ["newWindow":[],"extension-" + marker:[]])).write(to: AppPaths.file("keybindings.json"))
        let name = "canvas.png"
        let board = Easel(title: "Board", items: [.init(kind: .image(file: name), frame: .init(x: 0,y: 0,width: 100,height: 100))])
        let easels = AppPaths.file(SettingsSync.easelsName)
        let pictures = easels.appendingPathComponent(board.id.uuidString)
        try fs.createDirectory(at: pictures, withIntermediateDirectories: true)
        try picture.write(to: pictures.appendingPathComponent(name))
        try encoder.encode(board).write(to: easels.appendingPathComponent(board.id.uuidString + ".json"))
        try Data(marker.utf8).write(to: local.appendingPathComponent("external-grants.txt"))
        let sync = SettingsSyncService(store: store, clock: clock, deviceID: "test-device")
        let feed = PiSelectiveSync()
        feed.start(sync)
        let scope = PiSyncScope(deviceID: sync.deviceID, alias: "Offline", destination: target,
            spaces: [home.id, travel.id], sidebar:true, today:true, archive:true, appearance:true,
            shortcuts:true, notes:true, easels:true, boosts:true)
        let decoder = JSONDecoder()
        let all = try await feed.payload(scope)
        let manifest = try decoder.decode(PiScopePayload.Manifest.self, from: all.files["Selected Manifest.json"]!)
        print("Full review", manifest.counts, "identity count", manifest.sidebarItems.count)
        let first = try decoder.decode(PiSpaceFile.self, from: all.files["Spaces.json"]!)
        let plan = try first.plan()
        print("Shared lists", plan.spaces.map { $0.favorites.count }, "omitted", first.omitted)
        var one = scope
        one.spaces.remove(travel.id)
        let partial = try await feed.payload(one)
        let selected = try decoder.decode(PiScopePayload.Manifest.self, from: partial.files["Selected Manifest.json"]!)
        print("After removing Travel", selected.counts, "identity count", selected.sidebarItems.count)
        precondition(!partial.files.keys.contains("Notes-" + profile + ".json"))
        precondition(selected.spaces == [home.id] && selected.profiles == [home.id.uuidString:"Default"])
        precondition(manifest.spaces == store.orderedSpaces.filter { scope.spaces.contains($0.id) }.map(\.id))
        precondition(manifest.profiles == [home.id.uuidString:"Default",travel.id.uuidString:profile])
        precondition(manifest.version == 1 && manifest.categories.count == 8)
        let initial = try fs.contentsOfDirectory(atPath: target.path)
        precondition(initial.isEmpty)
        precondition(selected.counts["Notes"] == 1 && selected.counts["Archive entries"] == 1 && selected.counts["Web pages"] == 3)
        try Inventory.check(store: store, root: root, payload: all, plan: plan, manifest: manifest,
                            active: store.orderedSpaces.filter { scope.spaces.contains($0.id) }, picture: picture)
        let localCopy = try await feed.payload(scope, offline: true)
        precondition(feed.job == nil && localCopy.fingerprint != all.fingerprint)
        precondition(localCopy.files.keys.filter { $0.hasSuffix("/Note.md") }.count == 2)
        precondition(localCopy.files.keys.contains(where: { $0.hasSuffix("/map.png") && localCopy.files[$0] == picture }))
        let html = String(decoding: localCopy.files["Bookmarks.html"]!, as: UTF8.self)
        precondition(html.components(separatedBy: "<A HREF=").count - 1 == 5)
        precondition(localCopy.files["Read Me.txt"] != nil)
        let subset = try await feed.payload(one, offline: true)
        precondition(!subset.files.keys.contains { $0.contains(profile) })
        do {
            _ = try await feed.exportOnce(scope, reviewed: subset.fingerprint)
            preconditionFailure("An approval for one profile exported both profiles")
        } catch let error as CocoaError {
            precondition(error.code == .fileReadUnknown)
        }
        let cancelled = Task { @MainActor in
            try await feed.exportOnce(scope, reviewed: localCopy.fingerprint)
        }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            preconditionFailure("A cancelled approval was published")
        } catch is CancellationError {}
        let afterCancel = try fs.contentsOfDirectory(atPath: target.path)
        precondition(afterCancel == initial && feed.job == nil && !feed.busy)
        print("PASS Different reviewed scope and cancelled export wrote no files and saved no recurring approval")
        let originalFolder = try await feed.exportOnce(scope, reviewed: localCopy.fingerprint)
        precondition(feed.job == nil)
        let ledger = try decoder.decode(PiScopePayload.Manifest.self, from: localCopy.files["Selected Manifest.json"]!)
        for (name,data) in localCopy.files {
            let bytes = try Data(contentsOf: originalFolder.appendingPathComponent(name))
            precondition(bytes == data && !String(decoding: bytes, as: UTF8.self).contains(marker), name)
            if name != "Selected Manifest.json" { precondition(ledger.hashes[name] == SettingsSyncService.hash(bytes)) }
        }
        print("PASS Single archive preserved original media, readable Markdown, web bookmarks and omissions. No recurring approval was saved.")
        let published = try all.publish(scope)
        try Data(published.path.utf8).write(to: root.appendingPathComponent("snapshot.path"))
        for (name,data) in all.files {
            let bytes = try Data(contentsOf: published.appendingPathComponent(name))
            precondition(bytes == data && !String(decoding: bytes, as: UTF8.self).contains(marker), name)
            if name != "Selected Manifest.json" { precondition(manifest.hashes[name] == SettingsSyncService.hash(bytes)) }
        }
        print("PASS Validated published records, identities, folder digests, Space order, selection changes and private marker exclusion")
    }
}
