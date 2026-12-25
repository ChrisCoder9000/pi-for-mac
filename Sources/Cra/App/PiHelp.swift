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

            Pi utilise Cra et Chromium. Gérez les mises à jour dans Réglages → Général. Utilisez un profil de test.
            """
        }
        return """
        Choose Import from Another Browser to review profiles, categories and warnings before importing. Keep a backup of the original data.

        Use the Command Bar to find a tab or action. In Settings, choose Shortcuts to assign or clear keys. Open Keyboard Shortcuts below to see your current bindings.

        Pi uses Cra and Chromium. Manage updates in Settings → General and read about changes in Help → Release Notes. Use a test profile.
        """
    }
}
