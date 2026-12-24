import SwiftUI

/// A read-only local view of exactly the links submitted to the store. Keep the
/// shared-list identity in step with ImportPlan.report. Do not retain URL lists.
struct PiImportInventory {
    struct Entry: Identifiable {
        let id: Int
        let group: String
        let title: String
        let url: String
        let status: String
        let symbol: String
    }
    var entries: [Entry] = []
    var shared = 0
    var unsupported = 0
    var existingArchive = 0

    /// A partition of displayed link rows. Archive overflow is outside the approved write set.
    /// Counts are computed from the inventory, never by serializing its potentially sensitive cells.
    func receipt(archiveOverflow: Int) -> String {
        let overflow = min(max(archiveOverflow, 0), max(0, entries.count - shared - unsupported - existingArchive))
        let selected = entries.count - shared - unsupported - existingArchive - overflow
        return """
        Link inventory · \(entries.count) rows
        Selected for import · \(selected)
        Shared references counted elsewhere · \(shared)
        Existing or duplicate archive entries · \(existingArchive)
        Unsupported link rows · \(unsupported)
        Archive overflow · \(overflow)
        """
    }

    init(plan: ImportPlan, knownArchive: Set<String>) {
        self.init(plan: plan, known: Set(plan.archive.filter { knownArchive.contains($0.url) }.map { PiArchiveReview.Key(url: $0.url, date: $0.archivedAt) }), overflow: [])
    }

    init(plan: ImportPlan, archive: PiArchiveReview, previous: [ArchivedItem]) {
        let known = Set(previous.compactMap { row in row.item.tab.map { PiArchiveReview.Key(url: $0.url, date: row.archivedAt) } })
        let overflow = Set(archive.overflow.map { PiArchiveReview.Key(url: $0.url, date: $0.archivedAt) })
        self.init(plan: plan, known: known, overflow: overflow)
    }

    private init(plan: ImportPlan, known knownArchive: Set<PiArchiveReview.Key>, overflow: Set<PiArchiveReview.Key>) {
        var seen = Set<[String]>()
        func add(_ group: String, _ title: String, _ url: String, _ status: String, _ icon: String) {
            entries.append(Entry(id: entries.count, group: group, title: title.isEmpty ? url : title,
                                 url: url, status: status, symbol: icon))
        }
        func list(_ items: [ImportedItem], location: String, favoritesList: String? = nil, symbol: String) {
            for item in items {
                let name = item.customTitle ?? item.pageTitle
                if item.isFolder {
                    let part = item.split == nil ? (name.isEmpty ? "Folder" : name) : "Split View"
                    list(item.children, location: location + " › " + part, favoritesList: item.favoritesList ?? favoritesList, symbol: symbol)
                } else if let url = item.url {
                    if let key = item.favoritesList ?? favoritesList, !seen.insert([key, url]).inserted {
                        shared += 1
                        add(location, name, url, "Shared Favorite · counted once", "link")
                    } else {
                        let note = item.piCurrentURL.map { "Current page   " + $0 } ?? "Selected"
                        add(location, name, url, note, symbol)
                    }
                }
            }
        }
        list(plan.favorites, location: "Current Space › Favorites", favoritesList: "", symbol: "star")
        for (index, space) in plan.spaces.enumerated() {
            let key = space.favoritesList.map { "list " + $0 } ?? "space \(index)"
            list(space.favorites, location: space.title + " › Favorites", favoritesList: key, symbol: "star")
            list(space.pinned, location: space.title + " › Pinned", symbol: "pin")
            list(space.today, location: space.title + " › Today", symbol: "rectangle")
        }
        var archiveSeen = knownArchive
        for item in plan.archive {
            let key = PiArchiveReview.Key(url: item.url, date: item.archivedAt)
            let duplicate = !archiveSeen.insert(key).inserted
            let details = item.reason.rawValue + " · " + item.archivedAt.formatted(date: .abbreviated, time: .standard)
            if duplicate { existingArchive += 1 }
            add(item.spaceTitle.map { "Archive › " + $0 } ?? "Archive", item.customTitle ?? item.pageTitle, item.url,
                (duplicate ? "Duplicate archive entry · skipped" : overflow.contains(key) ? "Overflow" : "Selected") + " · " + details, "archivebox")
        }
        let reports = plan.report(includeArchive: true)
        for group in ImportKind.allCases {
            for skip in reports[group].skipped {
                unsupported += 1
                add("Left out", skip.title, skip.url, skip.reason.text, "exclamationmark.triangle")
            }
        }
    }
}

struct PiInventorySheet: View {
    let inventory: PiImportInventory
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    var matches: [PiImportInventory.Entry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty { return inventory.entries }
        return inventory.entries.filter {
            $0.title.localizedCaseInsensitiveContains(term) || $0.url.localizedCaseInsensitiveContains(term) ||
            $0.status.localizedCaseInsensitiveContains(term) || $0.group.localizedCaseInsensitiveContains(term)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review links").font(.title2.bold())
            Text("Shared Favorites count once per list. Existing archive entries are skipped. Pi may also skip Favorites already saved in the destination.")
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            TextField("Filter by title, address, Space or status", text: $query).textFieldStyle(.roundedBorder)
            let rows = matches
            List(rows) { item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.symbol).frame(width: 20).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).fontWeight(.medium).lineLimit(1)
                        Text(item.url).font(.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(item.url)
                        Text(item.group + "  ·  " + item.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }.padding(.vertical, 4)
            }.listStyle(.bordered)
            HStack {
                Text("\(rows.count) rows  ·  \(inventory.shared) shared  ·  \(inventory.existingArchive) already archived  ·  \(inventory.unsupported) left out")
                    .foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 630, height: 470)
    }
}
