import Foundation

@MainActor @main enum Checks {
    static func until(_ condition: () -> Bool) async throws {
        for _ in 0..<650 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("Timed out waiting for fixture")
    }
    static func main() async throws {
        let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func mode(_ value: String) throws {
            try Data(value.utf8).write(to: scratch.appendingPathComponent("mode"), options: .atomic)
        }
        func requests() -> [String] {
            ((try? String(contentsOf: scratch.appendingPathComponent("requests"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        let plugins = LiveFolderPluginStore.shared
        let manager = LiveFolderManager.shared
        let store = SidebarStore()
        manager.isAppActive = { false }
        manager.start(store: store)
        try await until { plugins.loaded }
        guard let entry = plugins.entries["cra.github"] else { fatalError("\(plugins.failures)") }
        func configure(_ filters: [String], sso: Bool = false) throws -> UUID {
            var folder = SidebarItem.folder("Fixture", parent: nil)
            folder.liveFolder = LiveFolderData()
            folder.liveFolder?.plugin = try LiveFolderManager.configuration(entry: entry,
                settings: ["signInRequired":sso ? "true" : "false"], filters: filters)
            store.liveFolders = [folder]
            return folder.id
        }
        let id = try configure(["authored"])
        let context = store.liveRequestContext(id)!
        try mode("control")
        precondition(manager.setAccess(true, for: id, context: context))
        try await until { manager.refreshing.isEmpty }
        let items = store.items
        precondition(store.snapshots == 1 && !items.isEmpty && Set(items).count == items.count)
        print("PASS bundled GitHub provider, real plugin host and loopback dashboard yielded \(items.count) distinct rows")
        try mode("held")
        manager.refresh(id, force: true)
        try await until { requests().contains("held /pulls") }
        precondition(manager.setAccess(false, for: id, context: context))
        try await until { manager.refreshing.isEmpty }
        try mode("out")
        precondition(manager.setAccess(true, for: id, context: context))
        try await until { manager.refreshing.isEmpty }
        precondition(store.failures == ["notSignedIn"])
        try Data().write(to: scratch.appendingPathComponent("release"))
        try await until { FileManager.default.fileExists(atPath: scratch.appendingPathComponent("done-held").path) }
        try await Task.sleep(nanoseconds: 180_000_000)
        precondition(store.failures == ["notSignedIn"] && store.snapshots == 1 && store.items == items)
        precondition(requests() == ["control /pulls","held /pulls","out /pulls"])
        print("PASS revoked held response, regranted, 401 received then old success ignored without applying a stale snapshot")
        for (scenario, failure) in [("redirect","notSignedIn"),("limited","rateLimited")] {
            try mode(scenario)
            let count = store.failures.count
            manager.refresh(id, force: true)
            try await until { manager.refreshing.isEmpty }
            precondition(store.failures.count == count + 1 && store.failures.last == failure)
            precondition(store.snapshots == 1 && store.items == items)
        }
        try mode("recover")
        manager.refresh(id, force: true)
        try await until { manager.refreshing.isEmpty }
        precondition(store.snapshots == 2 && store.items == items && manager.diagnostics.isEmpty)
        print("PASS login redirect and rate limit failed without replacing good rows, then recovered the same item IDs in order")

        var passed = true
        for (scenario, reason) in [("fallback","notSignedIn"),("fallback-limited","rateLimited")] {
            try mode(scenario)
            let before = store.failures.count
            manager.refresh(id, force: true)
            try await until { manager.refreshing.isEmpty }
            let correct = store.snapshots == 2 && store.items == items &&
                store.failures.count == before + 1 && store.failures.last == reason
            print(correct ? "PASS" : "FAIL", reason, "on fallback search must preserve prior rows. Snapshots", store.snapshots, "rows", store.items.count)
            passed = passed && correct
        }
        for (scenario, reason) in [("all-out","notSignedIn"),("all-limited","rateLimited")] {
            try mode(scenario)
            let all = try configure(["authored", "review", "teamReview"])
            let before = store.failures.count
            precondition(manager.setAccess(true, for: all, context: store.liveRequestContext(all)!))
            try await until { manager.refreshing.isEmpty }
            let count = requests().filter { $0.hasPrefix(scenario + " ") }.count
            let correct = count == 1 && store.failures.count == before + 1 && store.failures.last == reason
            print(correct ? "PASS" : "FAIL", "stop all three filters on first", reason, "observed requests", count)
            passed = passed && correct
        }
        for (scenario, reason) in [("sso-out","notSignedIn"),("sso-limited","rateLimited"),("sso-json","notSignedIn")] {
            try mode(scenario)
            let folder = try configure(["authored"], sso: true)
            let before = store.failures.count
            precondition(manager.setAccess(true, for: folder, context: store.liveRequestContext(folder)!))
            try await until { manager.refreshing.isEmpty }
            let count = requests().filter { $0.hasPrefix(scenario + " ") }.count
            let correct = count == 2 && store.failures.count == before + 1 &&
                store.failures.last == reason && store.snapshots == 2
            print(correct ? "PASS" : "FAIL", scenario, "during SSO must discard the partial dashboard")
            passed = passed && correct
        }
        print("Observed loopback requests", requests())
        manager.stop()
        if !passed { exit(1) }
    }
}
