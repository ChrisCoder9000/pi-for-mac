import Foundation
import Translation

if #available(macOS 26, *) {
    for code in ["fr", "de", "ru"] {
        let source = Locale.Language(identifier: code)
        let target = Locale.Language(identifier: "en")
        let availability = await LanguageAvailability().status(from: source, to: target)
        switch availability {
        case .installed:
            let ready = await TranslationSession(installedSource: source, target: target).isReady
            print(code, ready ? "installed" : "unready")
        case .supported: print(code, "missing")
        default: print(code, "unsupported")
        }
    }
} else { print("SKIP installed-model checks require macOS 26") }
