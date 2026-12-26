import CraEngine
import Observation

/// Settings ▸ Privacy ▸ Secure DNS (#133): Chromium's own setting in Local State, read live and
/// written back, with no copy in settings.json. AppDelegate refreshes it when Chromium reports
/// a change, wherever it was made (chrome://settings/security too).
@MainActor
@Observable
final class SecureDNSSetting {
    static let shared = SecureDNSSetting()

    /// What Chromium holds now; nil until Chromium is ready.
    private(set) var prefs: SecureDNSPrefs?
    /// A policy sets it, so the menu is read-only.
    private(set) var isManaged = false

    var inEffect: SecureDNS? { prefs.map { SecureDNS(mode: $0.mode, templates: $0.templates) } }

    /// Unknown modes can be introduced by a newer engine or a policy. Showing
    /// "System DNS" in their place would imply a fallback that never happened.
    var hasKnownMode: Bool {
        guard let prefs else { return false }
        switch prefs.mode {
        case "", "off", "automatic", "secure": return true
        default: return false
        }
    }

    var canEdit: Bool { hasKnownMode && !isManaged }

    var footnote: String {
        let detail: String
        if prefs == nil {
            detail = L10n.tr("Secure DNS is unavailable right now.")
        } else if !hasKnownMode {
            detail = L10n.tr("Pi can’t edit this DNS mode.")
        } else if let summary = inEffect?.summary, !summary.isEmpty {
            detail = summary
        } else {
            detail = L10n.tr("Encrypted lookups of site addresses.")
        }
        return isManaged ? L10n.tr("Set by your organization. \(detail)") : detail
    }

    private init() {}

    func refresh() {
        prefs = CraEngineRuntime.secureDNSMode().map { SecureDNSPrefs(mode: $0, templates: CraEngineRuntime.secureDNSTemplates() ?? "") }
        isManaged = CraEngineRuntime.secureDNSIsManaged()
    }

    /// False when Chromium refused it (not ready, managed, write failed).
    @discardableResult
    func apply(_ new: SecureDNSPrefs) -> Bool {
        // A policy may have arrived while the popup or editor was open.
        // Confirm the two effective values after writing, including on reset.
        refresh()
        guard canEdit, SecureDNSPrefs(new.choice, custom: new.templates) == new else { return false }
        let accepted = CraEngineRuntime.setSecureDNSMode(new.mode, templates: new.templates)
        refresh()
        return accepted && prefs == new
    }
}
