import AppKit

/// An optional manager-owned transfer, independent of Pi's browser import.
@MainActor
enum PiPasswordManager {
    static func present() {
        let options: [(String, String)] = [
            ("Passwords", "com.apple.Passwords"), ("1Password", "com.1password.1password"),
            ("Bitwarden", "com.bitwarden.desktop")
        ]
        let installed = options.compactMap { name, bundle in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { (name, $0) }
        }
        let alert = NSAlert()
        guard !installed.isEmpty else {
            alert.messageText = "No supported password manager found"
            alert.informativeText = "Open your preferred password manager to use its import tools. Some sites may require a new sign-in."
            alert.runModal()
            return
        }
        alert.messageText = "Import using your password manager"
        alert.informativeText = "Choose a manager, then use its Import command. This action opens the manager without sending passwords or files to Pi. You may need to sign in again on some sites. Pi can’t undo changes made in another app."
        let choice = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 250, height: 26), pullsDown: false)
        choice.addItems(withTitles: installed.map { $0.0 })
        alert.accessoryView = choice
        alert.addButton(withTitle: "Open Manager")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, installed.indices.contains(choice.indexOfSelectedItem) else { return }
        NSWorkspace.shared.openApplication(at: installed[choice.indexOfSelectedItem].1, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { DispatchQueue.main.async { NSApp.presentError(error) } }
        }
    }
}
