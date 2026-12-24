import Foundation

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
    var title: String { french ? "Aide de Pi" : "Pi Help" }
    var shortcuts: String { french ? "Raccourcis clavier" : "Keyboard Shortcuts" }
    var guide: String {
        if french {
            return """
            Dans les réglages, choisissez les profils et les catégories à importer. Vérifiez les avertissements avant de confirmer. Conservez une copie des données d’origine.

            La barre de commandes permet de rechercher un onglet ou une action. Les réglages des raccourcis permettent de modifier une touche ou de la supprimer.

            Pi utilise Cra et Chromium. Cette version locale ne se met pas à jour automatiquement. Utilisez un profil de test.
            """
        }
        return """
        Choose Import from Another Browser to review profiles, categories and warnings before importing. Keep a backup of the original data.

        Use the Command Bar to find a tab or action. In Settings, choose Shortcuts to assign or clear keys. Open Keyboard Shortcuts below to see your current bindings.

        Pi uses Cra and Chromium. This local build has no automatic updater. Use a test profile.
        """
    }
    var release: String {
        if french {
            return "La recherche utilise vos raccourcis pour passer au résultat précédent ou suivant. Les sauvegardes Pi incomplètes signalent les images manquantes avant la restauration.\n\nCette version locale de Chromium ne se met pas à jour automatiquement."
        }
        return "Find Next and Find Previous use your chosen keys in the search field. Restore checks Pi backups for missing Note images before saving.\n\nThis build uses a bundled Chromium engine. It has no automatic update service. Install a reviewed new build to receive security fixes."
    }
}
