import Foundation
import CraCore

/// Each invocation has a separate app home. Only the provider folder crosses devices.
@main @MainActor private enum Pairing {
    typealias Sync = SettingsSyncService
    static let fs = FileManager.default
    static let encoder: JSONEncoder = {
        let json = JSONEncoder()
        json.dateEncodingStrategy = .iso8601
        return json
    }()
    static let decoder: JSONDecoder = {
        let json = JSONDecoder()
        json.dateDecodingStrategy = .iso8601
        return json
    }()

    static func check(_ condition: Bool, _ why: String, line: UInt = #line) {
        if !condition {
            print("FAIL  Pairing.swift line \(line)  \(why)")
            exit(1)
        }
    }

    static func read<T: Decodable>(_ type: T.Type, _ root: URL, _ path: String) throws -> T {
        try decoder.decode(type, from: Data(contentsOf: root.appendingPathComponent(path)))
    }

    /// Sync remembers an unanswered choice in its own files. Check the user data separately.
    static func snapshot(_ root: URL, profile: Bool = false) throws -> [String: Data] {
        var result: [String: Data] = [:]
        for path in try fs.subpathsOfDirectory(atPath: root.path) {
            if profile && !SettingsSync.fileNames.contains(path) && !path.hasPrefix("Easels/") { continue }
            let url = root.appendingPathComponent(path)
            if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                result[path] = try Data(contentsOf: url)
            }
        }
        return result
    }

    static func seed(_ store: SidebarStore, device: String) throws {
        let studio = device == "Studio"
        let space = store.createSpace(title: device, emoji: studio ? "🎛️" : "💻")
        _ = store.createTab(url: "https://example.test/\(device)", title: device, in: space.id)
        store.settings.setDownloadLocation(DownloadLocation(folder: "/synthetic/\(device)"), profileID: nil)
        let keys = studio
            ? KeyBindingOverrides(shortcuts: ["find": [chord("f")], "newWindow": [chord("n")]],
                                  priorities: ["find": .preferWebsites, "newWindow": .useBoth])
            : KeyBindingOverrides(shortcuts: ["find": [chord("g")], "newTab": []], priorities: ["find": .preferCra])
        try encoder.encode(keys).write(to: AppPaths.file(SettingsSync.keybindingsName))
        if studio {
            let name = UUID().uuidString + ".png"
            let image = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
            let item = Easel.Item(kind: .image(file: name), frame: .init(x: 0, y: 0, width: 40, height: 40))
            let board = Easel(title: "Studio board", items: [item])
            let boards = AppPaths.file(SettingsSync.easelsName)
            let pictures = boards.appendingPathComponent(board.id.uuidString)
            try fs.createDirectory(at: pictures, withIntermediateDirectories: true)
            try image.write(to: pictures.appendingPathComponent(name))
            try encoder.encode(board).write(to: boards.appendingPathComponent(board.id.uuidString + ".json"))
        } else {
            _ = store.createTab(url: "pinote:///" + UUID().uuidString, title: "Laptop only", in: space.id)
        }
        store.flushSaves()
    }

    static func chord(_ key: String) -> KeyChord {
        KeyChord(key: key, modifiers: KeyChord.Modifiers.command.rawValue)
    }

    static func preview(_ sync: Sync, localTabs: Int, remoteSpaces: Int) -> UUID {
        guard let view = sync.pairingPreview else { fatalError("Missing first-pair preview") }
        check(sync.pendingChoice?.device == "Studio" && !sync.isEnabled, "An answer is required")
        check(view.localSpaces == 2 && view.remoteSpaces == remoteSpaces && view.mergedSpaces == 2 + remoteSpaces,
              "Preserve distinct Space IDs, even when both devices have a Personal Space")
        let remoteTabs = remoteSpaces - 1
        check(view.localTabs == localTabs && view.remoteTabs == remoteTabs && view.mergedTabs == localTabs + remoteTabs,
              "Counts include the current web tabs and exclude the private Note")
        check(view.localEasels == 0 && view.remoteEasels == 1 && view.mergedEasels == 1, "Preview counts the shared board once")
        check(view.localShortcuts == 2 && view.remoteShortcuts == 2 && view.mergedShortcuts == 3,
              "Preview counts the conflict once and includes a disabled action")
        return view.id
    }

    static func checkReviewGuards(_ sync: Sync, app: URL, bundle: URL) throws {
        let keys = app.appendingPathComponent(SettingsSync.keybindingsName)
        let original = try Data(contentsOf: keys)
        let published = try snapshot(bundle)
        var changed = try decoder.decode(KeyBindingOverrides.self, from: original)
        changed.priorities["find"] = .useBoth
        let updated = try encoder.encode(changed)
        // Changing only priority keeps every count identical. Both replace actions must still stop.
        for (action, bytes) in [(Sync.PairingAction.useLocal, updated), (.useRemote, original)] {
            let before = preview(sync, localTabs: 1, remoteSpaces: 2)
            try bytes.write(to: keys, options: .atomic)
            sync.resolvePairing(before, action)
            try check(preview(sync, localTabs: 1, remoteSpaces: 2) != before && Data(contentsOf: keys) == bytes,
                      "Replace checks the reviewed contents even with identical counts")
        }
        let current = preview(sync, localTabs: 1, remoteSpaces: 2)
        let badKeys = Data(#"{"find":"bad chord"}"#.utf8)
        try badKeys.write(to: keys, options: .atomic)
        sync.mergeBoth(current)
        guard let invalid = sync.pairingPreview else { fatalError("Expected unreadable shortcut warning") }
        check(invalid.localShortcuts == nil && invalid.mergedShortcuts == nil, "Unreadable overrides have unknown counts")
        sync.mergeBoth(invalid.id)
        try check(sync.error != nil && Data(contentsOf: keys) == badKeys && snapshot(bundle) == published,
                  "Malformed shortcut data blocks approval without writing")
        try original.write(to: keys, options: .atomic)
        sync.mergeBoth(invalid.id)
        let valid = preview(sync, localTabs: 1, remoteSpaces: 2)
        let manifest = bundle.appendingPathComponent(SettingsSync.manifestName)
        let bytes = try Data(contentsOf: manifest)
        try fs.removeItem(at: manifest)
        sync.mergeBoth(valid)
        check(sync.error != nil && !fs.fileExists(atPath: manifest.path) && sync.bundleWrites == 0,
              "An incomplete bundle cannot be replaced by a stale approval")
        try bytes.write(to: manifest, options: .atomic)
        print("PASS  Same-count shortcut changes, malformed overrides and missing manifest all require review")
    }

    static func main() throws {
        let args = CommandLine.arguments
        let home = URL(fileURLWithPath: args[1], isDirectory: true)
        let device = args[2], step = args[3]
        let app = home.appendingPathComponent(device + "/app")
        guard home.lastPathComponent.hasPrefix("pi12-sync."), ["Studio", "Laptop"].contains(device),
              app.resolvingSymlinksInPath().path == AppPaths.supportDir.resolvingSymlinksInPath().path else { exit(3) }
        let host = home.appendingPathComponent("Shared")
        let bundle = Sync.bundleFolder(in: host), next = home.appendingPathComponent("Next")
        let clock = ManualScheduler()
        let store = SidebarStore(clock: clock)
        let sync = Sync(store: store, clock: clock, device: device, deviceID: device)
        sync.hasDriveIdentity = { false }
        sync.runPictures = { task, done in done(task.run()) }
        defer {
            store.flushSaves()
            sync.flushSaves()
        }
        if step.hasPrefix("selected") {
            try selected(sync, store: store, clock: clock, host: host, device: device,
                         step: step, mask: Int(args[4])!)
            return
        }
        switch step {
        case "publish":
            try seed(store, device: device)
            check(sync.enable(folder: host) == .synced, "First Mac publishes")
            // Stage two complete generations from the same sender. Deliver the newer one during review.
            let initial = home.appendingPathComponent("Initial")
            try fs.copyItem(at: bundle, to: initial)
            clock.advance(by: 10)
            let space = store.createSpace(title: "Later", emoji: "🌙")
            _ = store.createTab(url: "https://example.test/later", in: space.id)
            sync.poll()
            try fs.moveItem(at: bundle, to: next)
            try fs.moveItem(at: initial, to: bundle)
        case "preview":
            try seed(store, device: device)
            let original = try snapshot(app, profile: true), published = try snapshot(bundle)
            guard case .bundleFound = sync.enable(folder: host) else { fatalError("Expected first-pair choice") }
            let cancelled = preview(sync, localTabs: 1, remoteSpaces: 2)
            sync.disable()
            sync.mergeBoth(cancelled)
            check(sync.location == nil && sync.pendingChoice == nil && sync.pairingPreview == nil, "Cancel invalidates the choice")
            guard case .bundleFound = sync.enable(folder: host) else { fatalError("Expected new choice") }
            sync.mergeBoth(cancelled)
            check(preview(sync, localTabs: 1, remoteSpaces: 2) != cancelled, "Old confirmation cannot approve a new preview")
            try checkReviewGuards(sync, app: app, bundle: bundle)
            store.flushSaves()
            try check(snapshot(app, profile: true) == original && snapshot(bundle) == published, "Preview and cancel preserve both sides")
            print("PASS  Cancel, reopen and leave an unanswered preview on disk")
        case "merge":
            sync.start()
            let prior = preview(sync, localTabs: 1, remoteSpaces: 2)
            let original = try snapshot(app, profile: true)
            try fs.moveItem(at: bundle, to: home.appendingPathComponent("Previous"))
            try fs.moveItem(at: next, to: bundle)
            let remote = try snapshot(bundle)
            sync.mergeBoth(prior)
            let updated = preview(sync, localTabs: 1, remoteSpaces: 3)
            store.flushSaves()
            try check(prior != updated && snapshot(app, profile: true) == original && snapshot(bundle) == remote,
                      "A new remote revision requires fresh approval")
            _ = store.createTab(url: "https://example.test/local-edit", in: store.orderedSpaces.last!.id)
            store.flushSaves()
            let edited = try snapshot(app, profile: true), local = store.document, settings = store.settings
            sync.mergeBoth(updated)
            let approved = preview(sync, localTabs: 2, remoteSpaces: 3)
            check(approved != updated, "A new local tab invalidates the preview")
            print("PASS  Relaunch and refresh the review after changes on either Mac")

            // Interrupt an actual transfer after hashing. Restore the provider before retry.
            var deliverFailure: (@MainActor () -> Void)?
            sync.runPictures = { task, done in
                for step in task.steps {
                    guard case let .take(path, folder, _, _) = step else { continue }
                    let source = folder.appendingPathComponent(path), held = home.appendingPathComponent("Held.png")
                    try! fs.moveItem(at: source, to: held)
                    let result = task.run()
                    try! fs.moveItem(at: held, to: source)
                    check(result.failed != nil && deliverFailure == nil, "Exactly one transfer failed")
                    deliverFailure = { done(result) }
                    return
                }
                done(task.run())
            }
            sync.mergeBoth(approved)
            check(sync.pairingBusy && deliverFailure != nil, "Picture transfer in progress")
            sync.mergeBoth(approved)
            sync.resolvePairing(approved, .useLocal)
            sync.resolvePairing(approved, .useRemote)
            check(sync.pairingBusy && sync.bundleWrites == 0, "Competing approvals wait for the transfer")
            deliverFailure?()
            deliverFailure = nil
            store.flushSaves()
            check(!sync.pairingBusy && sync.error != nil && sync.bundleWrites == 0, "Failed picture copy stops publication")
            check(store.document == local && store.settings == settings, "No partial application in memory")
            try check(snapshot(app, profile: true) == edited && snapshot(bundle) == remote, "Both sides remain intact after interruption")
            print("PASS  Interrupted picture leaves the sidebar, settings, shortcuts and shared files intact")

            let retry = preview(sync, localTabs: 2, remoteSpaces: 3)
            var successfulCopies = 0
            sync.runPictures = { task, done in
                let result = task.run()
                if result.failed == nil {
                    for step in task.steps {
                        if case .take = step { successfulCopies += 1 }
                    }
                }
                done(result)
            }
            let received = try read(SidebarDocument.self, bundle, SettingsSync.sidebarName)
            sync.mergeBoth(retry)
            check(sync.isEnabled && sync.error == nil && sync.pendingChoice == nil && sync.pairingPreview == nil, "Retry succeeds")
            let expectedSpaces = Set(local.spaceOrder + received.spaceOrder)
            let expectedTabs = Set((local.items + received.items).filter(\.isTab).map(\.id))
            check(Set(store.document.spaceOrder) == expectedSpaces && Set(store.document.items.filter(\.isTab).map(\.id)) == expectedTabs,
                  "All original Space and tab IDs survive")
            let photo = remote.first { $0.key.hasSuffix(".png") }!
            try check(Data(contentsOf: app.appendingPathComponent(photo.key)) == photo.value, "Exact picture arrived")
            let merged = try snapshot(bundle)
            let writes = sync.bundleWrites
            sync.mergeBoth(retry)
            sync.poll()
            clock.advance(by: 10)
            try check(successfulCopies == 1 && writes == sync.bundleWrites && snapshot(bundle) == merged,
                      "Repeated approval issues no extra write")
            print("PASS  Retry preserves stable IDs and copies the original picture once")
        case "keysOnly":
            // These devices have already converged. Pair again with the same
            // IDs and a shortcut-only edit. The winner must be published even
            // when the sidebar and settings need no changes.
            let change = AppPaths.file(SettingsSync.keybindingsName)
            var wanted = try read(KeyBindingOverrides.self, app, SettingsSync.keybindingsName)
            wanted.shortcuts["find"] = [chord("y")]
            try encoder.encode(wanted).write(to: change, options: .atomic)
            clock.advance(by: 120)
            guard case .bundleFound = sync.enable(folder: host), let p = sync.pairingPreview else {
                fatalError("Expected review on a new pairing")
            }
            check(p.localSpaces == 5 && p.remoteSpaces == 5 && p.mergedSpaces == 5, "Identical Space IDs count once")
            check(p.localTabs == 4 && p.remoteTabs == 4 && p.mergedTabs == 4, "Identical tabs count once")
            check(p.localShortcuts == 3 && p.remoteShortcuts == 3 && p.mergedShortcuts == 3, "Shared action IDs count once")
            check(p.mergedEasels == 1, "Identical Easel counts once")
            let previous = try read(SyncManifest.self, bundle, SettingsSync.manifestName)
            var preparatoryTasks = 0
            sync.runPictures = { task, done in
                // bundleWrites counts entries into writeBundle, including the
                // preliminary step that hands an uncached picture to the worker.
                let result = task.run()
                if task.steps.contains(where: { if case .send = $0 { return true }; return false }) {
                    preparatoryTasks += 1
                    let during = try! read(SyncManifest.self, bundle, SettingsSync.manifestName)
                    check(during == previous, "Picture preparation must not publish a manifest")
                }
                done(result)
            }
            sync.mergeBoth(p.id)
            let remoteKeys = try read(KeyBindingOverrides.self, bundle, SettingsSync.keybindingsName)
            let updated = try read(SyncManifest.self, bundle, SettingsSync.manifestName)
            check(updated.id != previous.id && updated.deviceID == device && updated.parentIDs == [previous.id!],
                  "One generation descends directly from the shared manifest")
            check(sync.bundleWrites == 1 + preparatoryTasks && remoteKeys == wanted,
                  "Shortcut-only edit is published")
            let committed = try snapshot(bundle)
            for _ in 0..<3 { sync.poll() }
            try check(sync.bundleWrites == 1 + preparatoryTasks && sync.error == nil && snapshot(bundle) == committed,
                      "No repeat publication")
            print("PASS  Identical IDs counted once and shortcut-only edits published once")
        case "keysReplay":
            sync.start()
            sync.poll()
            let actual = try read(KeyBindingOverrides.self, app, SettingsSync.keybindingsName)
            try check(actual.shortcuts["find"] == [chord("y")] && read(KeyBindingOverrides.self, bundle, SettingsSync.keybindingsName) == actual,
                      "Other Mac received the shortcut-only edit")
            check(store.orderedSpaces.count == 5 && store.integrityProblems().isEmpty,
                  "Other Mac completed replay without duplicate Spaces")
            print("PASS  Other Mac received the new key without duplicating Spaces")
        case "replay":
            let merged = try snapshot(bundle)
            sync.start()
            clock.advance(by: 10)
            sync.poll()
            sync.poll(afterFolderChange: true)
            check(sync.isEnabled && sync.pendingChoice == nil && sync.error == nil, "Restart recognizes approved pairing")
            try check(sync.bundleWrites == 0 && snapshot(bundle) == merged, "Replayed manifest is read-only on \(device)")
        default: fatalError("Unknown step")
        }
        if step == "merge" || step == "replay" {
            try verifyMerged(store, device: device, app: app, bundle: bundle)
            print("PASS  \(device) \(step) retained all Spaces, tabs, key choices and private data boundaries")
        }
    }

    static func verifyMerged(_ store: SidebarStore, device: String, app: URL, bundle: URL) throws {
        let doc = try read(SidebarDocument.self, bundle, SettingsSync.sidebarName)
        let manifest = try read(SyncManifest.self, bundle, SettingsSync.manifestName)
        check(manifest.deviceID == "Laptop" && manifest.id != nil && manifest.parentIDs?.isEmpty == false,
              "Merged manifest descends from the reviewed sender")
        check(doc.spaceOrder.count == 5 && Set(doc.spaceOrder).count == 5 && Set(store.document.spaceOrder) == Set(doc.spaceOrder),
              "Five distinct Spaces on disk and in memory")
        let tabs = store.document.items.filter(\.isTab)
        let notes = tabs.filter { $0.tab!.url.hasPrefix("pinote:") }
        let shared = tabs.filter { $0.tab!.url.hasPrefix("https:") }
        check(notes.count == (device == "Laptop" ? 1 : 0) && shared.count == 4 && tabs.count == shared.count + notes.count,
              "The private Note remains on Laptop")
        check(doc.items.filter(\.isTab).count == 4 && Set(doc.items.filter(\.isTab).map(\.id)) == Set(shared.map(\.id)),
              "Shared sidebar has exactly the four web tabs")
        check(store.integrityProblems().isEmpty, "Sidebar integrity")
        check(store.settings.downloadLocation(profileID: nil).folder == "/synthetic/\(device)", "Download folder remains private")
        let wanted = KeyBindingOverrides(shortcuts: ["find": [chord("g")], "newWindow": [chord("n")], "newTab": []],
                                         priorities: ["find": .preferCra, "newWindow": .useBoth])
        for root in [app, bundle] {
            try check(read(KeyBindingOverrides.self, root, SettingsSync.keybindingsName) == wanted,
                      "Local find wins, remote new window and local disabled new tab survive")
        }
        let images = (manifest.easels ?? [:]).filter { $0.key.hasSuffix(".png") }
        check(images.count == 1 && manifest.easels?.count == 2, "One Easel and one picture")
        for (path, hash) in manifest.files.merging(manifest.easels ?? [:], uniquingKeysWith: { first, _ in first }) {
            try check(Sync.hash(Data(contentsOf: bundle.appendingPathComponent(path))) == hash, "Published bytes match \(path)")
        }
    }
}
