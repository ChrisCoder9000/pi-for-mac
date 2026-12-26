import Foundation
import Observation

/// Every Boost (Arc's per-site restyles): the user's own in boosts.json in the data folder, then the ones
/// built into Cra (BuiltInBoosts), whose switches are kept in disabled-built-in-boosts.json.
@MainActor
@Observable
final class BoostStore {
    static let shared = BoostStore()
    // Existing unscoped files belong to Default. Never borrow Default's scripts when
    // opening a new profile, and keep built-in switches separate too.
    private static var named: [UUID: BoostStore] = [:]
    static func profile(_ id: UUID?) -> BoostStore {
        guard let id else { return shared }
        if let store = named[id] { return store }
        let store = BoostStore(profileID: id)
        named[id] = store
        return store
    }

    let profileID: UUID?
    @ObservationIgnored private let file: JSONStore<[Boost]>
    @ObservationIgnored private let offFile: JSONStore<[UUID]>
    private(set) var boosts: [Boost]

    private init(profileID: UUID? = nil) {
        self.profileID = profileID
        let suffix = profileID.map { "-" + $0.uuidString } ?? ""
        let personal = JSONStore<[Boost]>("boosts\(suffix).json")
        let disabled = JSONStore<[UUID]>("disabled-built-in-boosts\(suffix).json")
        file = personal
        offFile = disabled
        boosts = BuiltInBoosts.merged(personal.load(or: { [] }), off: Set(disabled.load(or: { [] })))
    }

    // Unknown paths are not Default. A container belongs to its owning profile.
    static func resolve(privatePage: Bool, path: String?, profile: (String) -> UUID?, container: (String) -> UUID??) -> BoostStore? {
        guard !privatePage else { return nil }
        guard let path, !path.isEmpty else { return shared }
        if let id = profile(path) { return Self.profile(id) }
        if let owner = container(path) { return Self.profile(owner) }
        return nil
    }

    func boost(_ id: UUID) -> Boost? { boosts.first { $0.id == id } }
    /// The site's own Boost: a built-in is never the one New Boost opens, as only its switch is kept.
    func boost(forHost host: String) -> Boost? {
        boosts.first { $0.host == Boost.siteHost(host) && !BuiltInBoosts.isBuiltIn($0.id) }
    }

    /// Whether a page can have a boost: a website.
    static func canBoost(_ url: String) -> Bool {
        guard let address = URL(string: url), let host = address.host, !host.isEmpty,
              let scheme = address.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    func editorBoost(for url: String, id: UUID?) -> Boost? {
        guard Self.canBoost(url) else { return nil }
        guard let id else { return newBoost(for: url) }
        guard let found = boost(id), !BuiltInBoosts.isBuiltIn(id), !Boost.onSite(of: url, from: [found]).isEmpty else { return nil }
        return found
    }

    /// New Boost: a Boost of its own for the site, the one on (#1857, Victor 17 Dec 2026: several per site, one on
    /// at a time; Arc and #1041 opened the one a site had). The site's Boosts it turns off are kept for `editorClosed`.
    func newBoost(for url: String) -> Boost? {
        guard Self.canBoost(url), let host = URL(string: url)?.host else { return nil }
        let b = Boost(host: host, name: Boost.newName(forHost: host, in: boosts))
        let wasOn = boosts.filter { $0.host == b.host && $0.enabled && !BuiltInBoosts.isBuiltIn($0.id) }.map(\.id)
        boosts = Boost.turningOn(b.id, in: boosts + [b], keeping: Self.builtInIDs)
        fresh = (b.id, wasOn)
        save(b.id)
        notify(b.host, true)
        return b
    }

    /// A switch (the Site Control Center's row, Library ▸ Boosts): on turns the site's other Boosts off (#1857).
    func setEnabled(_ id: UUID, _ on: Bool) {
        guard var b = boost(id) else { return }
        // A switch pressed beside an open editor decides what the page shows, until the next edit.
        if let p = previewing.flatMap(boost), p.host == b.host { previewing = nil }
        if on {
            boosts = Boost.turningOn(id, in: boosts, keeping: Self.builtInIDs)
            save(id)
            notify(b.host, true)
        } else {
            b.enabled = false
            update(b)
        }
    }

    /// The Boost open in the editor: while it is off, its site's pages show its look, but don't run its JavaScript
    /// (Boost.showing, #2320).
    @ObservationIgnored private(set) var previewing: UUID?

    func editorOpened(_ id: UUID) { preview(id) }

    private func preview(_ id: UUID?) {
        let was = previewing
        guard was != id else { return }
        previewing = id
        // Only a Boost that is off looks different with the editor open on it.
        for host in Set([was, id].compactMap { $0.flatMap(boost) }.filter { !$0.enabled }.map(\.host)) { notify(host, false) }
    }

    /// An edit in the editor. The switch stays as it is now: it may have been pressed since the editor opened, and
    /// Reset all Edits makes the Boost anew.
    func edit(_ boost: Boost) {
        guard let now = self.boost(boost.id), now.host == boost.host else { return }
        var b = boost
        b.enabled = now.enabled
        previewing = b.id
        update(b)
    }

    /// The editor closed on `id`: its pages stop showing it if it is off. The Boost New Boost made goes again if
    /// nothing was set in it, and the site's Boosts it turned off come back on.
    func editorClosed(_ id: UUID) {
        preview(nil)
        guard let f = fresh, f.id == id else { return }
        fresh = nil
        let host = boost(id)?.host
        let kept = Boost.droppingUntouched(id, restoring: f.turnedOff, in: boosts)
        guard kept != boosts else { return }
        boosts = kept
        save(id)
        if let host { notify(host, true) }
    }

    /// Cra's own Boosts, which keep their switch when another on their site goes on (#1857).
    private static let builtInIDs = Set(BuiltInBoosts.all.map(\.id))

    /// The Boost New Boost made and the site's Boosts it turned off, until its editor closes.
    @ObservationIgnored private var fresh: (id: UUID, turnedOff: [UUID])?

    /// The Boost New Boost made, which the editor's closing drops if it is left untouched (#1857).
    func isFresh(_ id: UUID) -> Bool { fresh?.id == id }

    func update(_ boost: Boost) {
        guard let i = boosts.firstIndex(where: { $0.id == boost.id }), boosts[i].host == boost.host else { return }
        boosts[i] = boost
        save(boost.id)
        notify(boost.host, boost.enabled)
    }

    /// A boost from a link or the gallery (BoostInstall): added, or put in place of the one with its id; on, it is
    /// the site's one on (#1857).
    func add(_ boost: Boost) {
        if let i = boosts.firstIndex(where: { $0.id == boost.id }) { boosts[i] = boost } else { boosts.append(boost) }
        if boost.enabled && !BuiltInBoosts.isBuiltIn(boost.id) { boosts = Boost.turningOn(boost.id, in: boosts, keeping: Self.builtInIDs) }
        save(boost.id)
        notify(boost.host, true)
    }

    /// Only visual controls are eligible for preview. Keep any imported code inert until
    /// separately reviewed in the site's editor. Never notify live pages during recovery.
    static func prepareAppearance(_ original: Boost) throws -> Boost {
        var recovered = try PiDocumentArchive.disabledAppearance(original)
        let saved = original.pendingSource
        var selectors = original.zapped
        var seen = Set(selectors)
        for selector in saved?.zapped ?? [] where seen.insert(selector).inserted { selectors.append(selector) }
        let pending = Boost.PendingSource(
            css: [original.css, saved?.css ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"),
            zapped: selectors,
            js: [original.js, saved?.js ?? ""].filter { !$0.isEmpty }.joined(separator: "\n;\n"))
        guard pending.css.utf8.count <= 1_048_576, pending.js.utf8.count <= 1_048_576,
              selectors.count <= 2_000, selectors.allSatisfy({ $0.utf8.count <= 8_192 }) else {
            throw PiDocumentArchive.Failure.size
        }
        recovered.pendingSource = pending.isEmpty ? nil : pending
        return recovered
    }

    func recoverAppearance(_ original: Boost) throws {
        try applyRecovery([Self.prepareAppearance(original)], undo: false)
    }

    /// Persist once per target profile. Matching the entire value preserves
    /// subsequently edited Boosts and protects unrelated rules for the site.
    func applyRecovery(_ copies: [Boost], undo: Bool) throws {
        var next = boosts
        for copy in copies {
            guard !copy.enabled, copy.css.isEmpty, copy.js.isEmpty, copy.zapped.isEmpty,
                  !BuiltInBoosts.isBuiltIn(copy.id) else { throw PiDocumentArchive.Failure.unsafe }
            if let i = next.firstIndex(where: { $0.id == copy.id }) {
                guard next[i] == copy else { throw PiDocumentArchive.Failure.save }
                if undo { next.remove(at: i) }
            } else if !undo { next.append(copy) }
        }
        guard next != boosts else { return }
        guard file.saveNow(BuiltInBoosts.saved(next)) else {
            // saveNow cancels any pending editor write, even on failure.
            file.save(BuiltInBoosts.saved(boosts))
            throw PiDocumentArchive.Failure.save
        }
        boosts = next
    }

    /// A built-in Boost isn't deleted: Library ▸ Boosts offers Turn Off for it.
    func delete(_ id: UUID) {
        let kept = BuiltInBoosts.deleting(id, from: boosts)
        guard kept.count != boosts.count else { return }
        let removed = boost(id)
        boosts = kept
        save(id)
        if let removed, removed.enabled || previewing == id { notify(removed.host, removed.enabled) }
    }

    /// A built-in's change keeps its switch only; the user's own Boosts are kept whole.
    private func save(_ id: UUID) {
        if BuiltInBoosts.isBuiltIn(id) { offFile.save(BuiltInBoosts.off(in: boosts)) } else { file.save(BuiltInBoosts.saved(boosts)) }
    }

    /// The pages on a host get their boost again (set by the app: BrowserManager re-applies). `scripts`: whether the
    /// JavaScript of the Boosts that are on runs again too, false when only a Boost that is off changed.
    private func notify(_ host: String, _ scripts: Bool) {
        Self.scopedChanged?(self, host, scripts)
        Self.changed?(host, scripts)
    }
    @ObservationIgnored static var scopedChanged: ((BoostStore, String, Bool) -> Void)?
    @ObservationIgnored static var changed: ((_ host: String, _ scripts: Bool) -> Void)?
}
