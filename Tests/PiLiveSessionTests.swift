import AppKit

// The manager, registry, plugin host, transport loop and access store are real.
// The sidebar fixture has one folder and records every attempt to apply results.
@MainActor final class SidebarStore {
    struct LiveRequestContext: Equatable {
        var plugin: LiveFolderPluginConfiguration?
        var serverURL: String?
        var profile: String
    }
    let clock = ManualScheduler()
    var settings = AppSettings()
    var liveFolders: [SidebarItem] = []
    var profile = "Default"
    var liveFolderChanged: (UUID) -> Void = { _ in }
    var onChange: [@MainActor () -> Void] = []
    var firstGoneLiveItem: Date? { nil }
    var snapshots = 0

    func item(_ id: UUID) -> SidebarItem? { liveFolders.first { $0.id == id } }
    func liveFolder(containing id: UUID) -> SidebarItem? { item(id) }
    func profilePath(item id: UUID) -> String? { nil }
    func liveRequestContext(_ id: UUID) -> LiveRequestContext? {
        guard let live = item(id)?.liveFolder else { return nil }
        return LiveRequestContext(plugin: live.plugin, profile: profile)
    }
    func liveRepositories(_ id: UUID, fetched: [String]? = nil) -> [String] { [] }
    func expireLiveItems(olderThan age: TimeInterval) {}
    func updateLiveFolder(_ id: UUID, _ change: (inout LiveFolderData) -> Void) {}
    func applyPluginResults(_ snapshot: LiveFolderPluginSnapshot, to id: UUID, context: LiveRequestContext) {
        snapshots += 1
    }
    func applyLiveFailure(_ error: LiveFolderError, to id: UUID, context: LiveRequestContext) { fatalError("Unexpected error: \(error)") }
    func rename(_ id: UUID, to title: String) {}
    func tabs(under id: UUID) -> [SidebarItem] { [] }
}

struct KeyAction {
    enum Section { case file }
    init(id: String, name: String, section: Section, shortcuts: [String], triggers: [String]) {}
}
final class KeyBindingRegistry {
    static let shared = KeyBindingRegistry()
    func setPluginActions(_ actions: [KeyAction]) {}
}
struct AppDialog {
    init(title: String, message: String, actions: [DialogAction] = []) {}
    @discardableResult func runModal(over window: NSWindow?) -> NSApplication.ModalResponse { fatalError("Unexpected alert") }
}

@main @MainActor enum PiLiveSessionTests {
    static func until(_ condition: () -> Bool, _ why: String) async throws {
        for _ in 0..<400 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError(why)
    }

    static func main() async throws {
        let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let log = scratch.appendingPathComponent("requests")
        func requests() -> [String] {
            ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        let plugins = LiveFolderPluginStore.shared
        let manager = LiveFolderManager.shared
        let store = SidebarStore()
        manager.isAppActive = { false }
        manager.start(store: store)
        try await until({ plugins.loaded }, "Plugin registry did not load")
        let plugin = "pi.fixture"
        guard let entry = plugins.entries[plugin] else { fatalError("\(plugins.failures)") }
        let statuses = [200, 403, 503]
        let finalPaths = ["same", "path", "origin"].flatMap { mode in
            statuses.map { "/final-\(mode)-\($0)" }
        }
        for mode in ["control", "revoke", "profile", "remove", "disable", "stop"] {
            store.profile = "Default"
            var folder = SidebarItem.folder("Fixture", parent: nil)
            folder.liveFolder = LiveFolderData()
            folder.liveFolder?.plugin = try LiveFolderManager.configuration(entry: entry, settings: ["mode": mode], filters: [])
            store.liveFolders = [folder]
            let context = store.liveRequestContext(folder.id)!

            if mode == "control" {
                let item = LiveFolderPluginItem(id: "issue", url: "https://example.test/issue", title: "Example")
                precondition(store.settings.pullRequestPreviews && manager.accessToken(folder.id) == nil)
                manager.fetchChecks(for: item, tab: folder.id)
                try await Task.sleep(nanoseconds: 200_000_000)
                precondition(requests().isEmpty && manager.checks(for: item, tab: folder.id) == nil)
                precondition(!manager.reservesChecksSlot(for: item, tab: folder.id))
                print("PASS U18 offline PR preview left the transport idle before local approval")
            }
            precondition(manager.setAccess(true, for: folder.id, context: context))
            try await until({ requests().contains("/\(mode)") }, "No first request for \(mode)")
            switch mode {
            case "revoke": precondition(manager.setAccess(false, for: folder.id, context: context))
            case "profile":
                store.profile = "Office"
                store.onChange.forEach { $0() }
            case "remove":
                store.liveFolders = []
                store.onChange.forEach { $0() }
            case "disable": await plugins.setEnabled(false, id: plugin)
            case "stop": manager.stop()
            default: break
            }
            // The server holds every non-control reply. Cancellation must end the
            // plugin call *before* the reply or the 20s Chromium timeout.
            try await until({ manager.refreshing.isEmpty }, "Connector was still waiting after \(mode)")
            if mode == "disable" { await plugins.setEnabled(true, id: plugin) }
            try Data().write(to: scratch.appendingPathComponent("release-" + mode))
            try await until({ FileManager.default.fileExists(atPath: scratch.appendingPathComponent("done-" + mode).path) },
                            "Server did not reply for \(mode)")
            precondition(store.snapshots == 1 && manager.diagnostics.isEmpty)
            if mode == "control" {
                let item = LiveFolderPluginItem(id: "issue", url: "https://example.test/issue", title: "Example")
                manager.fetchChecks(for: item, tab: folder.id)
                try await until({ requests().contains("/checks") }, "Missing preview request")
                store.settings.pullRequestPreviews = false
                store.onChange.forEach { $0() }
                manager.fetchChecks(for: item, tab: folder.id)
                try Data().write(to: scratch.appendingPathComponent("release-checks"))
                try await until({ FileManager.default.fileExists(atPath: scratch.appendingPathComponent("done-checks").path) },
                                "Held checks response not released")
                store.settings.pullRequestPreviews = true
                try await until({
                    manager.fetchChecks(for: item, tab: folder.id)
                    return manager.checks(for: item, tab: folder.id)?.passed == 1
                }, "Re-enabling did not permit a fresh check for the same item")

                struct Receipt: Decodable {
                    var status: Int
                    var original: Bool
                    var body: String
                }
                let origins = try plugins.origins(context.plugin!, entry.package)
                let data = try await plugins.invoke(entry.package, method: "finalResponses",
                    input: JSONEncoder().encode(finalPaths), origins: origins, profile: nil)
                let replies = try JSONDecoder().decode([Receipt].self, from: data)
                precondition(replies.count == finalPaths.count)
                for (i, reply) in replies.enumerated() {
                    let allowed = i < statuses.count
                    precondition(reply.original && reply.status == (allowed ? statuses[i] : 401))
                    precondition(reply.body == (allowed ? "fixture-body" : ""))
                }
                print("PASS U18 200, 403 and 503 retained at the approved URL, sanitized on unreviewed paths and origins")
            }
        }
        try await Task.sleep(nanoseconds: 200_000_000)
        let expected = ["/control", "/control-redirect", "/control-second",
                        "/checks", "/checks", "/checks-redirect"] + finalPaths +
                       ["/revoke", "/profile", "/remove", "/disable", "/stop"]
        precondition(requests() == expected, "Unexpected requests: \(requests())")
        precondition(store.snapshots == 1)
        print("PASS B32 — disabled PR preview dropped the held redirect. Re-enabled preview fetched the same revision exactly once.")
        print("PASS B27 — loopback HTTP and real plugin host. Control followed redirect and second fetch. Revocation, profile change, removal, disable/re-enable and shutdown each stopped before a held reply with no further requests.")
    }
}
