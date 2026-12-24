import AppKit
import CraCore

@main @MainActor private enum PiSyncManifestTests {
    typealias Sync = SettingsSyncService
    static let marker = "PI_MARK_"
    static let fm = FileManager.default
    static func transferLegacy(_ data: Data, path: String, host: URL, home: URL) throws -> Data {
        let old = Sync.bundleFolder(in: host)
        try data.write(to: old.appendingPathComponent(path))
        let local = home.appendingPathComponent("prior-download.png")
        let receipt = Sync.PictureWork(steps: [.take(path, in: old, to: local, hash: Sync.hash(data))], known: [:]).run()
        let readBack = try Data(contentsOf: local)
        precondition(receipt.failed == nil && readBack == data)
        let send = Sync.PictureWork(steps: [.send(local, to: path, in: old, onItsWay: false)], known: receipt.hashed).run()
        precondition(send.failed == nil)
        return try Data(contentsOf: old.appendingPathComponent(path))
    }
    static func main() throws {
        let home = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let local = home.appendingPathComponent("app", isDirectory: true)
        guard home.lastPathComponent.hasPrefix("pi-manifest-"),
              AppPaths.supportDir.resolvingSymlinksInPath().path == local.resolvingSymlinksInPath().path
        else { exit(3) }
        let clock = ManualScheduler()
        let store = SidebarStore(clock: clock)
        let sid = store.orderedSpaces.first!.id
        let tab = store.createTab(url: "https://example.test/allowed", title: "Approved page", in: sid)
        let file = store.createTab(url: "file:///synthetic/PI_MARK_FILE_TAB.txt", in: sid)
        let note = store.createTab(url: "pinote:///" + UUID().uuidString, title: marker + "NOTE", in: sid)
        let incognito = store.addIncognitoWindow(frame: marker + "SESSION")
        let hidden = store.createTab(url: "https://example.test/PI_MARK_PRIVATE", in: incognito.focusedSpaceID, window: incognito.id)
        let blank = store.addBlankWindow(frame: marker + "BLANK_FRAME")
        let unsaved = store.createTab(url: "https://example.test/PI_MARK_BLANK", in: blank.focusedSpaceID, window: blank.id)
        precondition(store.isIncognito(item: hidden.id) && store.isBlank(space: blank.focusedSpaceID))
        store.recordVisit(url: "https://example.test/PI_MARK_HISTORY", title: marker + "VISIT", profile: nil)
        store.settings.downloadLocations = ["Default": DownloadLocation(folder: "/synthetic/PI_MARK_DOWNLOAD")]
        store.settings.allowAppleEventsJavaScript = true
        store.settings.sendAnonymousData = true
        store.settings.instantLinks = true
        store.settings.showToolbar = true
        precondition(store.saveQuickAction(alias: "example", action: .javaScript("/* PI_MARK_SCRIPT */")) == nil)
        store.flushSaves()
        // These are inert sentinel files beside the local profile, never real data.
        for key in ["PASSWORD", "COOKIE", "SESSION", "EXTENSION", "AI_TRANSCRIPT", "PERMISSION", "MACHINE"] {
            try Data((marker + key).utf8).write(to: local.appendingPathComponent(marker + key + ".fixture"))
        }
        let keyData = Data(#"{"newTab":[]}"#.utf8)
        try keyData.write(to: AppPaths.file(SettingsSync.keybindingsName))
        let boards = AppPaths.file(SettingsSync.easelsName)
        let imageName = UUID().uuidString + ".png"
        let image = try Data(contentsOf: home.appendingPathComponent("fixture.png"))
        precondition(image.range(of: Data((marker + "IMAGE_METADATA").utf8)) != nil)
        let item = Easel.Item(kind: .image(file: imageName), frame: .init(x: 0, y: 0, width: 40, height: 40))
        let board = Easel(title: "Approved board", items: [item])
        let pictures = boards.appendingPathComponent(board.id.uuidString)
        try fm.createDirectory(at: pictures, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        try enc.encode(board).write(to: boards.appendingPathComponent(board.id.uuidString + ".json"))
        try image.write(to: pictures.appendingPathComponent(imageName))
        try Data((marker + "UNREFERENCED").utf8).write(to: pictures.appendingPathComponent("orphan.png"))
        let sync = Sync(store: store, clock: clock, deviceID: "synthetic-device", easels: boards)
        sync.runPictures = { task, done in done(task.run()) }
        let host = home.appendingPathComponent("paired", isDirectory: true)
        precondition(sync.enable(folder: host) == .synced)
        let root = Sync.bundleFolder(in: host)
        precondition(root.lastPathComponent == "Pi")
        func read(_ path: String) throws -> Data { try Data(contentsOf: root.appendingPathComponent(path)) }
        let manifestData = try read(SettingsSync.manifestName)
        let manifest = try dec.decode(SyncManifest.self, from: manifestData)
        precondition(manifest.version == SyncManifest.currentVersion && manifest.id != nil)
        precondition(manifest.deviceID == "synthetic-device" && manifest.device == "Mac")
        precondition(Set(manifest.files.keys) == Set(SettingsSync.fileNames))
        let jsonPath = "Easels/" + board.id.uuidString + ".json"
        let imagePath = "Easels/" + board.id.uuidString + "/" + imageName
        precondition(Set((manifest.easels ?? [:]).keys) == [jsonPath, imagePath])
        let all = manifest.files.merging(manifest.easels ?? [:]) { a, _ in a }
        var actual = Set<String>(), leaks = [String]()
        let listed = try fm.subpathsOfDirectory(atPath: root.path)
        for path in listed.sorted() {
            let attrs = try fm.attributesOfItem(atPath: root.appendingPathComponent(path).path)
            guard (attrs[.type] as? FileAttributeType) != .typeDirectory else { continue }
            precondition(attrs[.type] as? FileAttributeType == .typeRegular && !path.contains(marker))
            actual.insert(path)
            let bytes = try read(path)
            if path != SettingsSync.manifestName { precondition(all[path] == Sync.hash(bytes)) }
            var scan = String(decoding: bytes, as: UTF8.self)
            for tag in ["FILE_TAB","IMAGE_METADATA"] where scan.contains(marker + tag) {
                leaks.append(tag)
                scan = scan.replacingOccurrences(of: marker + tag, with: "")
            }
            precondition(!scan.contains(marker), "An unexpected private marker reached a bundle file")
        }
        precondition(actual == Set(all.keys).union([SettingsSync.manifestName]))
        let doc = try dec.decode(SidebarDocument.self, from: read(SettingsSync.sidebarName))
        let ids = Set(doc.items.map(\.id))
        precondition(ids.contains(tab.id) && doc.spaceOrder == [sid])
        precondition(ids.isDisjoint(with: [note.id, hidden.id, unsaved.id]))
        precondition(ids.contains(file.id) == leaks.contains("FILE_TAB"))
        let settings = try dec.decode(AppSettings.self, from: read(SettingsSync.settingsName))
        precondition(settings.showToolbar && !settings.instantLinks && !settings.sendAnonymousData)
        precondition(!settings.allowAppleEventsJavaScript && settings.downloadLocations.isEmpty)
        let sentKeys = try read(SettingsSync.keybindingsName)
        precondition(sentKeys == keyData)
        let sentBoard = try dec.decode(Easel.self, from: read(jsonPath))
        precondition(sentBoard.id == board.id && sentBoard.items.first?.id == item.id)
        print("PASS  All six files inventoried, five payload hashes checked, stable Space, tab, board and card IDs, generic Mac label")
        print("PASS  Private and blank window tabs, Notes, history, scripts, download folder, local approvals, orphan picture and external sentinel files excluded")
        func accepts(_ value: SyncManifest) throws -> Bool {
            try enc.encode(value).write(to: root.appendingPathComponent(SettingsSync.manifestName), options: .atomic)
            var found: Bool?
            sync.summary(ofBundleIn: host) { summary in found = summary != nil }
            return found!
        }
        let baseline = try accepts(manifest)
        precondition(baseline)
        var newer = manifest
        newer.version += 1
        let acceptedNewer = try accepts(newer)
        precondition(!acceptedNewer)
        var bad = manifest
        bad.easels?["Easels/../outside.png"] = all[imagePath]
        let acceptedBad = try accepts(bad)
        precondition(!acceptedBad)
        var extra = manifest
        extra.files["unexpected.json"] = all[SettingsSync.settingsName]
        let acceptedExtra = try accepts(extra)
        precondition(!acceptedExtra)
        let restored = try accepts(manifest)
        precondition(restored)
        print("PASS  Folder reader accepted the original, rejected a newer version, an unsafe picture path and an unexpected file and accepted the restored manifest")
        // Decode raw, unmodified RGB pixel samples from both PNGs.
        let transferred = try read(imagePath)
        func pixel(_ png: Data) -> [UInt8] {
            let bitmap = NSBitmapImageRep(data: png)!
            precondition(bitmap.pixelsWide == 1 && bitmap.pixelsHigh == 1 && bitmap.bitsPerSample == 8)
            return Array(UnsafeBufferPointer(start: bitmap.bitmapData!, count: 3))
        }
        let sourceAfter = try Data(contentsOf: pictures.appendingPathComponent(imageName))
        precondition(pixel(transferred) == pixel(image) && sourceAfter == image)
        let exported = home.appendingPathComponent("export")
        var saved = false
        sync.export(to: exported) { error in saved = error == nil }
        precondition(saved)
        let again = try Data(contentsOf: Sync.bundleFolder(in: exported).appendingPathComponent(imagePath))
        precondition(again == transferred)
        print("PASS  Original pixels and local metadata intact, cached repeat export identical")
        if leaks.isEmpty {
            print("PASS  No planted private marker found")
        } else {
            print("PRIVACY GAP  Planted markers found in the outgoing folder bundle — " + leaks.sorted().joined(separator: ", "))
            exit(1)
        }
        let legacy = Data("Opaque legacy payload".utf8)
        func transfer(_ raw: Data) -> Sync.PictureWork.Result {
            let localImage = home.appendingPathComponent("candidate.png")
            try! raw.write(to: localImage, options: .atomic)
            return Sync.PictureWork(steps: [.send(localImage, to: imagePath, in: Sync.bundleFolder(in: exported), onItsWay: false)], known: [:]).run()
        }
        precondition(transfer(transferred).sent[imagePath] == Sync.hash(transferred))
        precondition(transfer(Data(image.prefix(22))).failed != nil)
        precondition(transfer(legacy).sent[imagePath] == Sync.hash(legacy))
        print("PASS  Plain PNG was byte stable, truncated PNG rejected and opaque legacy bytes preserved")
        let payload = Data("PI_MARK_COMMENT".utf8)
        let baseJPEG = NSBitmapImageRep(data: image)!.representation(using: .jpeg, properties: [:])!
        let withText = Data(baseJPEG.prefix(2)) + Data([255,254,0,UInt8(2+payload.count)]) + payload + Data(baseJPEG.dropFirst(2))
        let jpegResult = transfer(withText)
        let newImage = try Data(contentsOf: Sync.bundleFolder(in: exported).appendingPathComponent(imagePath))
        precondition(jpegResult.sent[imagePath] == Sync.hash(newImage))
        precondition(newImage.range(of: payload) == nil)
        precondition(NSBitmapImageRep(data: newImage)?.pixelsWide == 1 && NSBitmapImageRep(data: newImage)?.pixelsHigh == 1)
        precondition(transfer(Data(withText.prefix(16))).failed != nil)
        print("PASS  ImageIO removed a JPEG comment, retained dimensions and rejected a truncated JPEG")
        let oldBytes = try transferLegacy(image, path: imagePath, host: exported, home: home)
        precondition(oldBytes == transferred)
        print("PASS  A metadata-bearing legacy download was sanitized when re-exported")
        var peer = doc
        peer.spaces[0].title = "New name from peer"
        let peerBytes = try enc.encode(peer)
        var remote = manifest
        remote.id = UUID()
        remote.parentIDs = [manifest.id!]
        remote.device = "Peer"
        remote.deviceID = "synthetic-peer"
        remote.writtenAt = manifest.writtenAt.addingTimeInterval(5)
        remote.files[SettingsSync.sidebarName] = Sync.hash(peerBytes)
        try peerBytes.write(to: root.appendingPathComponent(SettingsSync.sidebarName), options: .atomic)
        try enc.encode(remote).write(to: root.appendingPathComponent(SettingsSync.manifestName), options: .atomic)
        clock.advance(by: 10)
        sync.poll()
        precondition(store.space(sid)?.title == "New name from peer")
        precondition(store.item(file.id)?.tab?.url == file.tab?.url && store.item(note.id)?.tab?.url == note.tab?.url)
        precondition(store.item(tab.id)?.tab?.url == tab.tab?.url && store.integrityProblems().isEmpty)
        sync.disable()
        print("PASS  Synthetic peer rename applied without losing local file, Note or approved tab")
    }
}
