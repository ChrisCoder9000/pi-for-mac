import Foundation
import CraCore

extension PiImportCounts {
    /// Count links from the same raw selection the link inspector presents.
    /// Archive overflow is outside the write set even though the row is visible.
    mutating func sidebar(_ original: ImportPlan, picked: ImportPlan, previous: [ArchivedItem], overflow: Int) {
        let archive = PiArchiveReview(picked.archive, previous: previous)
        let selected = PiImportInventory(plan: picked, archive: archive, previous: previous)
        let originalReport = original.report(includeArchive: true)
        let omitted = ImportKind.allCases.reduce(0) { $0 + originalReport[$1].skipped.count }
        let available = original.tabCount + original.archive.count + omitted
        selection(.spaces, picked.spaces.count, of: original.spaces.count)
        selection(.folders, picked.folderCount, of: original.folderCount)
        links(available: available, selected: selected.entries.count, shared: selected.shared,
              existing: selected.existingArchive, unsupported: selected.unsupported, overflow: overflow)
    }

    mutating func mappings(_ original: ImportPlan, picked: ImportPlan, choices: PiImportChoices,
                           review: PiImportReview, existing: [LinkRoute], linkedSites: Set<String>) {
        for source in review.targets.keys {
            switch picked.piDestinations[source] {
            case .create: record(.profiles, .add)
            case .existing: record(.profiles, .existing)
            default: record(.profiles, .exclude)
            }
        }
        let source = original.settings
        var seen = Set(existing.map { [$0.match.rawValue, $0.text.lowercased()] })
        for (index, route) in source.linkRoutes.enumerated() {
            let key = "route\(index)"
            if !choices.routing { record(.rules, .exclude) }
            else if route.text.isEmpty { record(.rules, .unsupported) }
            else if !seen.insert([route.match.rawValue, route.text.lowercased()]).inserted { record(.rules, .existing) }
            else if review.excluded.contains(key) { record(.rules, .exclude) }
            else if review.route(key, route.destination, originalSpaces: original.spaces, chosen: picked.spaces) == nil {
                record(.rules, .unresolved)
            } else { record(.rules, .add) }
        }
        if source.defaultLinkDestination != nil {
            if !choices.routing || review.excluded.contains("default") { record(.rules, .exclude) }
            else { record(.rules, picked.settings.defaultLinkDestination == nil ? .unresolved : .replace) }
        }
        for item in source.siteProfiles {
            if !choices.routing || !review.allowed(item.folder) || review.excluded.contains("site-" + item.site) { record(.sites, .exclude) }
            else { record(.sites, linkedSites.contains(item.site) ? .existing : .add) }
        }
        selection(.picks, picked.commandBarPicks.count, of: original.commandBarPicks.count)
    }

    mutating func package(installed: Bool, readable: Bool, compatible: Bool, selected: Bool,
                          eligibleProfiles: Int, availableProfiles: Int) {
        if installed { record(.packages, .existing) }
        else if !readable { record(.packages, .unreadable) }
        else if !compatible { record(.packages, .unsupported) }
        else { record(.packages, selected ? .approval : .exclude) }
        selection(.assignments, selected ? eligibleProfiles : 0, of: availableProfiles, action: .approval)
    }
}
