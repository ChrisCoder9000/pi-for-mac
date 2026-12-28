import AppKit
import CraCore
import SwiftUI

enum PreviewTrace {
    static var files: Set<String> = []
    static var root: URL!

    static func record(_ url: URL) {
        let path = url.standardizedFileURL.path
        let prefix = root.standardizedFileURL.path + "/"
        if path.hasPrefix(prefix) {
            let relative = String(path.dropFirst(prefix.count))
            let folder = relative.split(separator: "/").first!
            files.insert(relative == "Local State" ? relative : "\(folder)/\(url.lastPathComponent)")
        } else {
            precondition(url.deletingLastPathComponent().standardizedFileURL.path == DiaImporter.supportDir.standardizedFileURL.path)
            files.insert(url.lastPathComponent)
        }
    }

    static func read(contentsOf url: URL, options: Data.ReadingOptions = []) throws -> Data {
        record(url)
        return try Data(contentsOf: url, options: options)
    }

    static func snapshot(copying url: URL) -> SQLiteSnapshot? {
        record(url)
        return SQLiteSnapshot(copying: url)
    }
}

@main @MainActor private enum Check {
    static func preview(_ source: ImportSource, _ profile: ChromiumProfile, _ mask: Int) throws {
        let dia = source.kind == .dia
        let scope = PiChromiumPreview(profiles: [profile], bookmarks: mask & 1 != 0, tabs: mask & 2 != 0,
                                      archive: mask & 32 != 0, icons: mask & 4 != 0, extensions: mask & 8 != 0,
                                      signIns: mask & 16 != 0)
        let discovery = PiSourcePreview(source: source, arc: PiArcPreview(), chromium: scope)
        PreviewTrace.files = []
        precondition(!discovery.needsFullDiskAccess)
        precondition(discovery.credentialProfiles == (scope.signIns ? [profile] : []))
        let packages = discovery.extensions
        precondition(packages.isEmpty != scope.extensions)
        precondition(packages.allSatisfy { Set($0.profiles.keys) == [profile.id] })
        let plan = try discovery.plan()
        var expected: Set<String> = []
        let prefix = profile.id + "/"
        if scope.bookmarks {
            expected.insert(prefix + "Bookmarks")
            if !dia { expected.insert(prefix + "AccountBookmarks") }
        }
        if scope.tabs {
            expected.insert(dia ? "StorableProfileContainers.json" : prefix + "Session_13300000000000000")
        }
        if scope.archive { expected.insert("StorableAutoArchive.json") }
        if scope.extensions {
            expected.formUnion(["Preferences", "Secure Preferences", "manifest.json"].map { prefix + $0 })
        }
        if scope.icons && (scope.tabs || scope.bookmarks || scope.archive) { expected.insert(prefix + "Favicons") }
        precondition(PreviewTrace.files == expected, "Unexpected \(source.name) reads \(mask): \(PreviewTrace.files.symmetricDifference(expected))")
        precondition(plan.spaces.contains { !$0.pinned.isEmpty } == scope.bookmarks)
        precondition(plan.spaces.contains { !$0.today.isEmpty } == scope.tabs)
        precondition(plan.spaces.filter { !$0.pinned.isEmpty }.allSatisfy { $0.historySource == profile.id })
        precondition(!plan.archive.isEmpty == scope.archive)
    }

    static func render(_ source: ImportSource, profiles: [ChromiumProfile], folder: URL) throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        for dark in [false, true] {
            app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            var selection = PiChromiumPreview()
            if dark { selection = .all([profiles[1]]) }
            PreviewTrace.files = []
            let picker = ChromiumPreviewPicker(source: source, preview: selection) { _ in fatalError("Picker auto-applied") }
            let host = NSHostingView(rootView: picker.background(Color(nsColor: .windowBackgroundColor))
                                     .environment(\.colorScheme, dark ? .dark : .light))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = app.appearance
            window.contentView = host
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
            window.setContentSize(host.fittingSize)
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            precondition(PreviewTrace.files == ["Local State"], "Picker read more than profile metadata")
            precondition(host.bounds.width == 440 && host.bounds.height < 630)
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError() }
            host.cacheDisplay(in: host.bounds, to: rep)
            let data = rep.representation(using: .png, properties: [:])!
            let name = source.name + (dark ? "-selected" : "-empty") + ".png"
            try data.write(to: folder.appendingPathComponent(name))
            print("PASS", name, host.bounds.size)
        }
    }

    static func main() throws {
        precondition(ProcessInfo.processInfo.environment["CRA_DIA_DIR"] != nil)
        let root = DiaImporter.supportDir.deletingLastPathComponent().appendingPathComponent("Chromium", isDirectory: true)
        let chrome = ImportSource(id: "test", name: "Chromium", bundleID: "", kind: .chromium, dataDir: root)
        for browser in [chrome, ImportSource.dia] {
            PreviewTrace.root = browser.dataDir
            PreviewTrace.files = []
            let profiles = ChromiumImporter.profiles(userData: browser.dataDir, metadataOnly: true)
            precondition(PreviewTrace.files == ["Local State"])
            precondition(profiles.map(\.name) == ["Personal", "Work"])
            let count = browser.kind == .dia ? 64 : 32
            for profile in profiles {
                for mask in 0..<count { try preview(browser, profile, mask) }
            }
            print("PASS", browser.name, count * 2, "one-profile category combinations including prompts, extensions and icons")
            if let path = ProcessInfo.processInfo.environment["PI_IMPORT_IMAGES"] {
                let folder = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try render(browser, profiles: profiles, folder: folder)
            }
            if browser.kind == .dia {
                try sharedDia(profiles)
                // Only a presence marker. No protected data or unlock operation.
                try Data().write(to: profiles[1].dir.appendingPathComponent("tabs.db"))
                var scope = PiChromiumPreview(profiles: [profiles[1]], tabs: true)
                PreviewTrace.files = []
                precondition(DiaImporter.hasEncryptedSidebar(userData: browser.dataDir, preview: scope))
                let waiting = try PiSourcePreview(source: browser, arc: PiArcPreview(), chromium: scope).plan()
                precondition(waiting.spaces.isEmpty && PreviewTrace.files.isEmpty)
                scope.tabs = false
                precondition(!DiaImporter.hasEncryptedSidebar(userData: browser.dataDir, preview: scope))
                scope = PiChromiumPreview(profiles: [profiles[0]], tabs: true)
                precondition(!DiaImporter.hasEncryptedSidebar(userData: browser.dataDir, preview: scope))
                print("PASS Dia sidebar discovery respects the selected profile and waits for approval without older tab data")
            }
        }
    }
}
