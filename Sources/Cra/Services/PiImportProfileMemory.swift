import Foundation

/// A destination is meaningful only inside this Pi data directory. Changing
/// HOME does not guarantee a separate macOS preferences domain for signed apps.
/// Never read browser mappings from UserDefaults or replicate them via sync.
@MainActor
enum PiImportProfileMemory {
    private static let mappings = JSONStore<[String: [String: String]]>("pi-import-profiles.json")

    static func destinations(for browser: String, available: Set<String>) -> [String: String] {
        let saved = mappings.load(or: { [:] })[browser] ?? [:]
        return saved.filter { $0.value == "Default" || available.contains($0.value) }
    }

    /// Called only after committing a reviewed selection. Preserve mappings for
    /// sources omitted this time. Other browsers can use the same folder names.
    @discardableResult
    static func remember(_ selected: [String: String], for browser: String) -> Bool {
        guard !browser.isEmpty, !selected.isEmpty else { return true }
        var all = mappings.load(or: { [:] })
        all[browser, default: [:]].merge(selected) { _, latest in latest }
        return mappings.saveNow(all)
    }
}
