import AppKit
import CraEngine
import Observation

@MainActor
@Observable
final class LiveFolderPluginStore {
    private(set) var entries: [String: Entry] = [:]

    private(set) var packages: [LiveFolderPluginPackage] = []

    private(set) var failures: [String] = []

    private(set) var loaded = false

    private(set) var reloading = false

    private(set) var disabled: Set<String>

    @ObservationIgnored private let disabledFile = JSONStore<[String]>("disabled-live-folder-plugins.json")

    private init() { disabled = Set(disabledFile.load(or: { [] })) }

    @ObservationIgnored private var reloadTask: Task<Void, Never>?

    @ObservationIgnored private var reloadAgain = false

    // A single invocation can issue many session requests, including redirects.
    // Revoke the whole invocation even if the user immediately grants access again.
    @ObservationIgnored private var sessions: [UUID: PluginSession] = [:]

    func cancelInvalidSessions(removing id: String? = nil) {
        for session in sessions.values where session.pluginID == id || !session.isCurrent() {
            session.cancel()
        }
    }
}

extension LiveFolderPluginStore {
    struct Entry {
        let package: LiveFolderPluginPackage
        let presentation: LiveFolderPluginPresentation
        let icon: NSImage
        /// What the app shows: the plugin's words in Cra's language.
        var shown: LiveFolderPluginPresentation { presentation.localized }
        var shownName: String { L10n.lookup(package.manifest.name) }
    }

    static let shared = LiveFolderPluginStore()

    func isEnabled(_ id: String) -> Bool { !disabled.contains(id) }

    func isBundled(_ package: LiveFolderPluginPackage) -> Bool {
        package.isInside(Bundle.main.resourceURL!)
    }

    /// The sites `configuration`'s folder may be read from with the user's session.
    func origins(_ configuration: LiveFolderPluginConfiguration, _ package: LiveFolderPluginPackage) throws -> [LiveFolderSessionOrigin] {
        try configuration.allowedOrigins(package.manifest, bundled: isBundled(package)).map { try LiveFolderSessionOrigin($0) }
    }

    func setEnabled(_ enabled: Bool, id: String) async {
        if enabled { disabled.remove(id) } else { disabled.insert(id) }
        if !enabled { cancelInvalidSessions(removing: id) }
        disabledFile.saveNow(disabled.sorted())
        await reload()
        await LiveFolderManager.shared.migrateFolders()
        LiveFolderManager.shared.refreshStale()
    }

    func install(_ directory: URL) async throws {
        let package = try LiveFolderPluginPackage(directory: directory)
        guard !packages.contains(where: { $0.manifest.id == package.manifest.id }) else {
            throw LiveFolderPluginError.invalidManifest("A plugin with this ID is already installed")
        }
        guard !package.manifest.needsBundledPackage else {
            throw LiveFolderPluginError.invalidManifest("Legacy migration metadata and POST requests are reserved for bundled plugins")
        }
        let data = try await invoke(package, method: "describe", input: Data("{}".utf8), origins: [], profile: nil)
        let presentation = try JSONDecoder().decode(LiveFolderPluginPresentation.self, from: data)
        try presentation.validate()
        guard NSImage(contentsOf: try package.resource(presentation.icon)) != nil else {
            throw LiveFolderPluginError.invalidManifest("Invalid plugin icon")
        }
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        let staging = Self.directory.appendingPathComponent(".install-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        try FileManager.default.copyItem(at: directory, to: staging)
        try FileManager.default.moveItem(at: staging, to: Self.directory.appendingPathComponent(package.manifest.id, isDirectory: true))
        await reload()
    }

    func remove(_ package: LiveFolderPluginPackage) async throws {
        guard !isBundled(package), package.directory.deletingLastPathComponent() == Self.directory.resolvingSymlinksInPath().standardizedFileURL else {
            throw LiveFolderPluginError.invalidManifest("Only installed user plugins can be removed")
        }
        try FileManager.default.trashItem(at: package.directory, resultingItemURL: nil)
        entries[package.manifest.id] = nil
        cancelInvalidSessions(removing: package.manifest.id)
        await reload()
    }

    static var directory: URL { AppPaths.supportDir.appendingPathComponent("LiveFolderPlugins", isDirectory: true) }

    func entry(for live: LiveFolderData) -> Entry? {
        if let id = live.plugin?.id { return entries[id] }
        return entries.values.first { $0.package.manifest.legacySource == live.source.rawValue }
    }

    func entry(forCommand id: String) -> Entry? {
        entries.values.first { isEnabled($0.package.manifest.id) && Self.commandID($0) == id }
    }

    static func commandID(_ entry: Entry) -> String {
        entry.package.manifest.legacyCommand ?? "liveFolderPlugin:" + entry.package.manifest.id
    }

    private static var executable: URL {
        Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("CraPluginHost")
    }

    /// Reads both plugin folders again. A call while one runs waits for a second pass that starts
    /// after it, so an install or a toggle never returns before its plugin is (or isn't) loaded.
    func reload() async {
        if let running = reloadTask {
            reloadAgain = true
            await running.value
            return
        }
        let task = Task { @MainActor in
            reloading = true
            repeat {
                reloadAgain = false
                await loadPackages()
            } while reloadAgain
            reloading = false
        }
        reloadTask = task
        await task.value
        reloadTask = nil
    }

    private func loadPackages() async {
        let builtin = Bundle.main.resourceURL!.appendingPathComponent("live-folder-plugins", isDirectory: true)
        let userDir = Self.directory
        let scanned: (packages: [LiveFolderPluginPackage], errors: [String]) = await Task.detached(priority: .utility) {
            var directories: [URL] = []
            var errors: [String] = []
            for root in [builtin, userDir] {
                do {
                    guard FileManager.default.fileExists(atPath: root.path) else { continue }
                    directories += try FileManager.default.contentsOfDirectory(at: root,
                        includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
                        .filter { try $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true }
                        .sorted { $0.lastPathComponent < $1.lastPathComponent }
                } catch { errors.append(error.localizedDescription) }
            }
            let catalog = LiveFolderPluginCatalog(directories: directories)
            errors += catalog.failures.map { "\($0.directory.lastPathComponent): \($0.message)" }
            return (catalog.packages, errors)
        }.value
        packages = scanned.packages
        var errors = scanned.errors
        var loadedEntries: [String: Entry] = [:]
        for package in scanned.packages {
            do {
                if !package.isInside(builtin), package.manifest.needsBundledPackage {
                    throw LiveFolderPluginError.invalidManifest("Legacy migration metadata and POST requests are reserved for bundled plugins")
                }
                guard isEnabled(package.manifest.id) else { continue }
                let data = try await invoke(package, method: "describe", input: Data("{}".utf8), origins: [], profile: nil)
                let presentation = try JSONDecoder().decode(LiveFolderPluginPresentation.self, from: data)
                try presentation.validate()
                let iconURL = try package.resource(presentation.icon)
                guard let icon = NSImage(contentsOf: iconURL) else {
                    throw LiveFolderPluginError.invalidManifest("Invalid plugin icon")
                }
                icon.isTemplate = true
                loadedEntries[package.manifest.id] = Entry(package: package, presentation: presentation, icon: icon)
            } catch { errors.append("\(package.manifest.id): \(error.localizedDescription)") }
        }
        entries = loadedEntries
        cancelInvalidSessions()
        KeyBindingRegistry.shared.setPluginActions(loadedEntries.values.sorted { $0.package.manifest.name < $1.package.manifest.name }.map { entry in
            let manifest = entry.package.manifest
            return KeyAction(id: Self.commandID(entry), name: manifest.command?.title ?? L10n.tr("Add \(manifest.name) Live Folder"),
                             section: .file, shortcuts: [], triggers: manifest.command?.triggers ?? [manifest.name])
        })
        failures = errors
        loaded = true
    }

    func invoke(_ package: LiveFolderPluginPackage, method: String, input: Data,
                origins: [LiveFolderSessionOrigin], profile: String?,
                isCurrent: @escaping @MainActor @Sendable () -> Bool = { true }) async throws -> Data {
        let executable = Self.executable
        let id = package.manifest.id
        let posts = isBundled(package) ? package.manifest.sessionPosts ?? [] : []
        let session = PluginSession(pluginID: id, publicFeed: id == "cra.rss" && isBundled(package)) { [weak self] in
            guard let self, self.isEnabled(id), let current = self.entries[id]?.package,
                  current.directory == package.directory, current.manifest == package.manifest, current.script == package.script else { return false }
            return isCurrent()
        }
        let key = UUID()
        if !origins.isEmpty {
            guard session.isCurrent() else { throw CancellationError() }
            sessions[key] = session
        }
        defer { sessions[key] = nil }

        // The helper blocks on a pipe and session replies. Never occupy a cooperative
        // executor thread while waiting. Cancellation also wakes a blocked worker.
        let result: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                Self.queue.async {
                    continuation.resume(with: Result {
                        try session.checkCancellation()
                        return try LiveFolderPluginProcess.invoke(executable: executable, script: package.script, method: method,
                            input: input, origins: origins, posts: posts) { request in
                                try Self.fetch(request, origins: origins, profile: profile, session: session)
                            }
                    })
                }
            }
        } onCancel: { session.cancel() }
        try session.checkCancellation()
        if !origins.isEmpty, !session.isCurrent() { throw CancellationError() }
        return result
    }

    nonisolated private static let queue = DispatchQueue(label: "cra.live-folder-plugins", qos: .utility, attributes: .concurrent)

    /// CRA_LIVE_FOLDER_DEBUG=1 writes every session response a plugin gets to <data dir>/live-folder-debug/.
    nonisolated private static let debug = ProcessInfo.processInfo.environment["CRA_LIVE_FOLDER_DEBUG"] == "1"

    nonisolated private static func dump(_ method: String, _ request: String, _ response: LiveFolderPluginResponse, pluginID: String) {
        let dir = AppPaths.file("live-folder-debug")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let text = "\(method) \(request)\nstatus \(response.status)\nfinal \(response.url)\n\n\(response.body)"
        let file = dir.appendingPathComponent("\(pluginID)-\(Int(Date().timeIntervalSince1970 * 1000)).txt")
        try? text.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    nonisolated private static func fetch(_ request: LiveFolderPluginRequest,
                                          origins: [LiveFolderSessionOrigin], profile: String?,
                                          session: PluginSession) throws -> LiveFolderPluginResponse {
        var address = request.url
        var visited = Set<String>()
        for _ in 0..<10 {
            guard let url = URL(string: address), origins.contains(where: { $0.permits(url) }) else {
                return LiveFolderPluginResponse(status: 401, url: request.url, body: "")
            }
            guard visited.insert(address).inserted else {
                throw LiveFolderPluginError.executionFailed("Repeated session redirect")
            }
            let useFeed = !PiRestrictedFetch.canCheckRedirects
            if useFeed && (!session.publicFeed || request.json != nil) { throw LiveFolderError.engineUpdate }
            let pending = try session.begin()
            let target = address
            DispatchQueue.main.async {
                guard session.isCurrent(), session.isPending(pending) else {
                    session.cancel()
                    return
                }
                // The pinned engine has no handle for an already transmitted
                // request. Never dispatch another hop or retain a revoked reply.
                let answer: (Int, String, String, String) -> Void = { [weak session] status, finalURL, _, body in
                    guard let session else { return }
                    guard session.isCurrent() else { session.cancel(); return }
                    session.resolve(pending, with: LiveFolderPluginResponse(status: status, url: finalURL, body: body))
                }
                if useFeed {
                    // This fallback is only for the bundled feed reader. It
                    // receives no Chromium, Keychain or URLSession credentials.
                    let task = PiRestrictedFetch.feed(url, accept: request.headers?["Accept"], completion: answer)
                    session.start(task, for: pending)
                } else if let json = request.json {
                    CraEngineRuntime.postPluginURL(target, json: json, headers: request.headers, profilePath: profile, completion: answer)
                } else {
                    CraEngineRuntime.fetchPluginURL(target, headers: request.headers, profilePath: profile, completion: answer)
                }
            }
            let response = try session.wait(for: pending)
            if [301, 302, 303, 307, 308].contains(response.status) {
                // What was posted never follows a redirect to an address the manifest didn't name.
                if request.json != nil || response.url == target {
                    return LiveFolderPluginResponse(status: 401, url: request.url, body: "")
                }
                address = response.url
                continue
            }
            // Older engines may follow a redirect inside a single call.
            // Never disclose a response from an unreviewed hop to a plug-in
            // or its diagnostics. Only the engine can prevent the request.
            if response.status == 0 { return LiveFolderPluginResponse(status: 0, url: request.url, body: "") }
            guard URL(string: response.url) == url else {
                return LiveFolderPluginResponse(status: 401, url: request.url, body: "")
            }
            if debug { dump(request.json == nil ? "GET" : "POST", target, response, pluginID: session.pluginID) }
            return response
        }
        throw LiveFolderPluginError.executionFailed("Too many session redirects")
    }
}

/// The plugin host issues synchronous requests, one at a time. Only the worker
/// waits. A fresh semaphore identifies each hop so late callbacks cannot wake
/// a subsequent request. All mutable fields are protected by the same lock.
private final class PluginSession: @unchecked Sendable {
    let pluginID: String
    let publicFeed: Bool
    let isCurrent: @MainActor @Sendable () -> Bool

    private let lock = NSLock()
    private var cancelled = false
    private var pending: DispatchSemaphore?
    private var response: LiveFolderPluginResponse?
    private var feedTask: URLSessionDataTask?

    init(pluginID: String, publicFeed: Bool, isCurrent: @escaping @MainActor @Sendable () -> Bool) {
        self.pluginID = pluginID
        self.publicFeed = publicFeed
        self.isCurrent = isCurrent
    }

    func cancel() {
        let task = lock.withLock {
            cancelled = true
            response = nil
            pending?.signal()
            pending = nil
            defer { feedTask = nil }
            return feedTask
        }
        task?.cancel()
    }

    func start(_ task: URLSessionDataTask, for signal: DispatchSemaphore) {
        let allowed = lock.withLock {
            guard !cancelled, pending === signal else { return false }
            feedTask = task
            return true
        }
        if allowed { task.resume() } else { task.cancel() }
    }

    func checkCancellation() throws {
        if lock.withLock({ cancelled }) { throw CancellationError() }
    }

    func begin() throws -> DispatchSemaphore {
        try lock.withLock {
            guard !cancelled else { throw CancellationError() }
            let signal = DispatchSemaphore(value: 0)
            pending = signal
            return signal
        }
    }

    func isPending(_ signal: DispatchSemaphore) -> Bool {
        lock.withLock { pending === signal }
    }

    func resolve(_ signal: DispatchSemaphore, with value: LiveFolderPluginResponse) {
        lock.withLock {
            guard pending === signal else { return }
            pending = nil
            feedTask = nil
            response = value
            signal.signal()
        }
    }

    func wait(for signal: DispatchSemaphore) throws -> LiveFolderPluginResponse {
        guard signal.wait(timeout: .now() + 40) == .success else {
            cancel()
            throw LiveFolderPluginError.executionFailed("Session request timed out")
        }
        return try lock.withLock {
            guard !cancelled else { throw CancellationError() }
            guard let response else { throw LiveFolderPluginError.executionFailed("Missing session response") }
            self.response = nil
            return response
        }
    }
}
