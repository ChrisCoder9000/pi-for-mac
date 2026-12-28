import Foundation

private final class Disabled: NSObject {
    @objc static func piChecksPluginRedirects() -> Bool { false }
}

private final class New: NSObject {
    @objc static func piChecksPluginRedirects() -> Bool { true }
}

private final class Wrong: NSObject {
    @objc static func piChecksPluginRedirects() -> String { "no" }
}

@main @MainActor enum Check {
    static func until(_ condition: () -> Bool) async throws {
        for _ in 0..<800 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("Timed out waiting for fixture")
    }

    static func main() async throws {
        precondition(!PiRestrictedFetch.canCheckRedirects && !PiRestrictedFetch.supportsChecks(Disabled.self))
        precondition(!PiRestrictedFetch.supportsChecks(Wrong.self) && PiRestrictedFetch.supportsChecks(New.self))
        print("PASS missing, disabled, wrong signature and supported redirect markers")
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let port = UInt16(try String(contentsOf: root.appendingPathComponent("port"), encoding: .utf8))!
        let origin = "http://127.0.0.1:\(port)"
        func requests() -> [String] {
            ((try? String(contentsOf: root.appendingPathComponent("requests"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        let plugins = LiveFolderPluginStore.shared
        let store = SidebarStore()
        let manager = LiveFolderManager.shared
        manager.isAppActive = { false }
        manager.start(store: store)
        try await until { plugins.loaded }
        guard let github = plugins.entries["cra.github"], let rss = plugins.entries["cra.rss"] else { fatalError("\(plugins.failures)") }
        func folder(_ entry: LiveFolderPluginStore.Entry, settings: [String: String]) throws -> UUID {
            let config = try LiveFolderManager.configuration(entry: entry, settings: settings, filters: ["authored"])
            var item = SidebarItem.folder("Fixture", parent: nil)
            item.liveFolder = LiveFolderData()
            item.liveFolder?.plugin = config
            store.liveFolders = [item]
            precondition(manager.setAccess(true, for: item.id, context: store.liveRequestContext(item.id)!))
            return item.id
        }
        let blocked = try folder(github, settings: [:])
        try await until { manager.refreshing.isEmpty }
        precondition(store.failures == ["engineUpdate"] && store.snapshots == 0 && requests().isEmpty, "\(store.failures)")
        precondition(manager.diagnostics[blocked]?.contains("paused") == true)
        store.liveFolders[0].liveFolder?.lastError = .engineUpdate
        manager.refresh(blocked)
        precondition(manager.refreshing.isEmpty)
        print("PASS granted GitHub refresh blocked before dispatch, error surfaced, no snapshot replaced")
        func feed(_ path: String) async throws {
            _ = try folder(rss, settings: ["feed": origin + path])
            try await until { manager.refreshing.isEmpty }
        }
        try await feed("/feed")
        precondition(store.snapshots == 1 && requests() == ["/feed False", "/news False"], "\(store.failures) \(requests())")
        print("PASS public RSS parsed after a reviewed same-origin redirect without accepting cookies")
        for path in ["/other", "/loop", "/large"] { try await feed(path) }
        precondition(store.snapshots == 1 && store.failures.count == 4)
        precondition(requests() == ["/feed False", "/news False", "/other False", "/loop False", "/back False", "/large False"])
        print("PASS no cross-origin follow, no repeated hop, oversized response rejected")
        for path in ["/challenge", "/stream"] { try await feed(path) }
        precondition(store.snapshots == 1 && store.failures.count == 6)
        precondition(requests().suffix(2) == ["/challenge False", "/stream False"])
        print("PASS no authentication retry or credentials, size limit enforced without Content-Length")
        let held = try folder(rss, settings: ["feed": origin + "/held"])
        try await until { requests().last == "/held False" }
        precondition(manager.setAccess(false, for: held, context: store.liveRequestContext(held)!))
        try Data().write(to: root.appendingPathComponent("release"))
        try await until { manager.refreshing.isEmpty }
        try await Task.sleep(nanoseconds: 200_000_000)
        precondition(requests().count == 9 && store.snapshots == 1 && store.failures.count == 6)
        manager.stop()
        print("PASS revocation during a held request prevented the next hop and retained the last snapshot")
    }
}
