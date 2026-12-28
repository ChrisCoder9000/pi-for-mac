import AppKit

/// Local content only. Dynamic values come from the installed bundle and its engine.
struct PiHelp {
    let french: Bool
    let version: String
    let build: String

    init(info: [String: Any] = Bundle.main.infoDictionary ?? [:], language: String = L10n.language) {
        french = language.hasPrefix("fr")
        version = info["CFBundleShortVersionString"] as? String ?? "dev"
        build = info["CFBundleVersion"] as? String ?? ""
    }

    var identification: String { "Pi " + version + (build.isEmpty ? "" : " (\(build))") }
    var title: String { french ? "Aide de Pi" : L10n.tr("Pi Help") }
    var shortcuts: String { french ? "Raccourcis clavier" : L10n.tr("Keyboard Shortcuts") }
    var guide: String {
        if french {
            return """
            Dans les réglages, choisissez les profils et les catégories à importer. Vérifiez les avertissements avant de confirmer. Conservez une copie des données d’origine.

            La barre de commandes permet de rechercher un onglet ou une action. Les réglages des raccourcis permettent de modifier une touche ou de la supprimer.

            Pi utilise Cra et Chromium. Gérez les mises à jour dans Réglages → Général. Utilisez un profil de test.
            """
        }
        return [
            L10n.tr("Use the command bar to find a tab or action. Assign or clear keys in Settings → Shortcuts. Choose Keyboard Shortcuts below to see your current bindings."),
            L10n.tr("Import from Another Browser lets you review profiles and categories. Keep a backup. Use a disposable Mac account and sample data in this preview."),
            L10n.tr("Manage updates in Settings → General. Open Help → Release Notes for changes in this build."),
        ].joined(separator: "\n\n")
    }

    /// Help is available offline and does not send a site, query or profile to another browser’s help center.
    enum Topic: CaseIterable {
        case searchPrivacy, protectedMedia, agents, reporting

        var title: String {
            switch self {
            case .searchPrivacy: L10n.tr("Search suggestions")
            case .protectedMedia: L10n.tr("Protected media")
            case .agents: L10n.tr("How agents use Pi")
            case .reporting: L10n.tr("Diagnostics and privacy")
            }
        }

        var detail: String {
            switch self {
            case .searchPrivacy:
                L10n.tr("Search suggestions can send what you type to your search engine before you press Return. Turn off search suggestions in Settings to keep those lookups off. Submitting a search still sends the query.")
            case .protectedMedia:
                L10n.tr("Some services require protected playback. Where available, you can switch a site to Safari’s engine from Site Controls. Switching reloads the page and may transfer its sign-in cookies. Playback depends on the service and your account.")
            case .agents:
                L10n.tr("A connected agent can read pages and act in signed-in tabs. Only approve agents you trust. Review access in Settings → AI → Agents and turn off the connection when you finish.")
            case .reporting:
                L10n.tr("Automatic usage reporting is disabled in this preview. In Help → Troubleshooting → Export Diagnostics, inspect the files and exclude anything private. Pi saves the archive on this Mac. You decide whether to share it.")
            }
        }

        @MainActor func panel() -> NSAlert {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = detail
            alert.addButton(withTitle: L10n.tr("OK"))
            return alert
        }

        @MainActor func show() {
            panel().runModal()
        }
    }
}
