import Foundation

/// What the command bar suggests from the archive and from history: only what was browsed on the
/// profile of the space the bar is in, the way a space's history is its profile's (Chromium keeps
/// one per profile, and so did Arc). Before, a space on one profile was offered the other profiles'
/// archived tabs and visited pages (#609). Open tabs stay across spaces, as in Arc, and Library ▸
/// Archived Tabs keeps every space's, as Arc's archive (with its "Where was the tab?" filter) does.
public enum CommandBarProfileScope {
    /// A profile as history records it: its id, or "default" for the Default profile (nil).
    public static func key(_ profile: UUID?) -> String { profile?.uuidString ?? "default" }

    /// Whether a history entry is suggested in a bar on `profile`: one visited there, or one saved
    /// before Cra kept profiles (it can't tell whose it was).
    public static func suggests(_ entry: HistoryEntry, on profile: UUID?) -> Bool {
        entry.profiles.map { $0.contains(key(profile)) } ?? true
    }

    /// Whether an archived tab is suggested in a bar on `profile`. `source` is the profile of the
    /// space it was closed in, nil when it has none (closed in a Little Window): that one is suggested
    /// everywhere, as before.
    public static func suggests(archivedFrom source: UUID??, on profile: UUID?) -> Bool {
        guard let source else { return true }
        return source == profile
    }

    /// Whether an archived tab is suggested in a bar on `profile`: by the profile of the space it was closed in
    /// (`spaceProfile`, for its sourceSpaceID), else by the profile a Little Window recorded for it (#1019), else
    /// everywhere (a Little Window page archived before Cra kept its profile).
    public static func suggests(_ entry: ArchivedItem, spaceProfile: (UUID) -> UUID?, on profile: UUID?) -> Bool {
        if let space = entry.sourceSpaceID { return suggests(archivedFrom: .some(spaceProfile(space)), on: profile) }
        if let source = entry.sourceProfile { return source == key(profile) }
        return true
    }
}

public extension HistoryEntry {
    /// A visit by a second profile must not give it the first profile's typed completion.
    func typedCount(in profile: UUID?) -> Int {
        guard CommandBarProfileScope.suggests(self, on: profile) else { return 0 }
        if let counts = typedCountsByProfile { return counts[CommandBarProfileScope.key(profile)] ?? 0 }
        return typedCount ?? 0
    }

    mutating func setTypedCount(_ count: Int, in profile: UUID?) {
        var counts = typedCountsByProfile ?? [:]
        if typedCountsByProfile == nil, let total = typedCount, total > 0 {
            for key in profiles ?? [] { counts[key] = total }
        }
        let key = CommandBarProfileScope.key(profile)
        counts[key] = count > 0 ? count : nil
        typedCountsByProfile = counts
        typedCount = counts.values.max()
    }

    /// The entry after a visit in `profile`.
    mutating func visited(in profile: UUID?) {
        let k = CommandBarProfileScope.key(profile)
        var known = profiles ?? []
        if !known.contains(k) {
            if typedCountsByProfile == nil, !known.isEmpty, (typedCount ?? 0) > 0 {
                setTypedCount(0, in: profile)
            }
            known.append(k)
        }
        profiles = known
    }
}

public extension CommandBarProfileScope {
    /// History saved before #609 has no profiles, so every profile's bar suggested it (#729). The
    /// profiles' own Chromium histories know whose each page was: `chromiumURLs` holds, per profile
    /// (`key`), the addresses its `History` has. An entry with no profiles gets those that have its
    /// page; one that none has (older than Chromium's 90 days) gets every profile there is, which is
    /// what it was suggested on before. Entries that have profiles are left as they are. Returns the
    /// entries that changed.
    static func attributing(_ entries: [HistoryEntry], chromiumURLs: [String: Set<String>]) -> [HistoryEntry] {
        let everyone = chromiumURLs.keys.sorted { ($0 == key(nil) ? 0 : 1, $0) < ($1 == key(nil) ? 0 : 1, $1) }
        guard !everyone.isEmpty else { return [] }
        return entries.compactMap { e in
            guard e.profiles == nil else { return nil }
            var out = e
            let found = everyone.filter { chromiumURLs[$0]?.contains(e.url) == true }
            out.profiles = found.isEmpty ? everyone : found
            return out
        }
    }
}

extension HistoryEntry {
    struct ProfileVisit: Codable, Equatable {
        var title: String
        var count: Int
        /// A numeric timestamp survives both the ISO-date history file and import undo receipts.
        var time: TimeInterval
    }

    /// Legacy files and imported counts may already be at the integer limit.
    private static func addingCounts(_ first: Int, _ second: Int) -> Int {
        let a = max(first, 0), b = max(second, 0)
        return a + min(Int.max - a, b)
    }

    private var aggregateVisit: ProfileVisit {
        ProfileVisit(title: title, count: visitCount, time: lastVisit.timeIntervalSince1970)
    }

    /// The caller still maintains the aggregate for older versions and global history trimming.
    /// Split the original row before a second profile changes its title or last visit.
    public mutating func recordProfileVisit(in profile: UUID?, title: String, at date: Date,
                                            count: Int = 1, importing: Bool = false) {
        let key = CommandBarProfileScope.key(profile)
        let old = profiles ?? []
        visited(in: profile)
        guard profileVisits != nil || (profiles?.count ?? 0) > 1 else { return }
        var visits = profileVisits ?? [:]
        // An older shared aggregate cannot identify which owner contributed its title.
        if profileVisits == nil, old.count == 1 { visits[old[0]] = aggregateVisit }
        let time = date.timeIntervalSince1970
        var current = visits[key] ?? ProfileVisit(title: "", count: 0, time: time)
        if !title.isEmpty && (current.title.isEmpty || (!importing && time >= current.time)) { current.title = title }
        current.count = importing ? max(current.count, count) : Self.addingCounts(current.count, count)
        current.time = max(current.time, time)
        visits[key] = current
        profileVisits = visits
    }

    public func suggestion(on profile: UUID?) -> HistoryEntry? {
        guard CommandBarProfileScope.suggests(self, on: profile) else { return nil }
        var row = self
        guard let visit = profileVisits?[CommandBarProfileScope.key(profile)] else {
            // A legacy shared row proves the URL belonged to this profile, but
            // the aggregate title could be the other owner's latest edit.
            if (profiles?.count ?? 0) > 1 || profileVisits != nil {
                row.title = ""
                row.visitCount = 0
            }
            return row
        }
        row.title = visit.title
        row.visitCount = visit.count
        row.lastVisit = Date(timeIntervalSince1970: visit.time)
        return row
    }

    /// For a caller allowed to see only one profile. Never expose the aggregate title
    /// of an older shared row, sibling identifiers or other profiles' typed counts.
    public func attributedSuggestion(on profile: UUID?) -> HistoryEntry? {
        let key = CommandBarProfileScope.key(profile)
        guard let owners = profiles, owners.contains(key),
              (owners.count == 1 && profileVisits == nil) || profileVisits?[key] != nil,
              var row = suggestion(on: profile) else { return nil }
        row.profiles = [key]
        if let counts = typedCountsByProfile { row.typedCount = counts[key] }
        else if owners.count > 1 { row.typedCount = nil }
        row.typedCountsByProfile = nil
        row.profileVisits = nil
        return row
    }

    func removingVisits(in profile: UUID?) -> HistoryEntry? {
        let key = CommandBarProfileScope.key(profile)
        guard let owners = profiles else { return nil }
        guard owners.contains(key) else { return self }
        let remaining = owners.filter { $0 != key }
        guard !remaining.isEmpty else { return nil }
        var row = self
        if row.typedCountsByProfile != nil { row.setTypedCount(0, in: profile) }
        row.profiles = remaining
        row.profileVisits?[key] = nil
        if let latest = row.profileVisits?.values.max(by: { $0.time < $1.time }) {
            row.title = latest.title
            row.lastVisit = Date(timeIntervalSince1970: latest.time)
            row.visitCount = row.profileVisits?.values.reduce(0) { Self.addingCounts($0, $1.count) } ?? latest.count
        } else {
            // Keep surviving URLs without assigning an unowned old title to them.
            row.profileVisits = [:]
            row.title = ""
            row.visitCount = 0
        }
        if remaining.count == 1 && row.profileVisits?[remaining[0]] != nil { row.profileVisits = nil }
        return row
    }

    /// Navigation may start while history.json is still loading. Preserve each side's
    /// profile ownership when merging that live row with its persisted predecessor.
    public mutating func mergeLiveVisits(_ live: HistoryEntry) {
        if let owners = live.profiles {
            // The first live owner might be the only saved owner. Start recording
            // before a second owner arrives so the first live edit survives too.
            if owners.count > 1 && profileVisits == nil {
                if let saved = profiles, saved.count == 1 { profileVisits = [saved[0]: aggregateVisit] }
                else { profileVisits = [:] }
            }
            for owner in owners {
                let profile = UUID(uuidString: owner)
                guard CommandBarProfileScope.key(profile) == owner else { continue }
                let visit = live.profileVisits?[owner] ?? live.aggregateVisit
                let typed = live.typedCount(in: profile)
                recordProfileVisit(in: profile, title: visit.title, at: Date(timeIntervalSince1970: visit.time), count: visit.count)
                if typed > 0 { setTypedCount(Self.addingCounts(typedCount(in: profile), typed), in: profile) }
            }
        }
        visitCount = Self.addingCounts(visitCount, live.visitCount)
        if live.lastVisit > lastVisit { lastVisit = live.lastVisit }
        if !live.title.isEmpty { title = live.title }
    }
}
