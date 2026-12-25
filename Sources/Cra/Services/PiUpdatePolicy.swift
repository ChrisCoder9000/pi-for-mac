import Foundation

/// Only installed Apple silicon releases participate. In particular a checkout, the mounted
/// installer, a scenario, and a fork with an inherited feed cannot update over the user's app.
enum PiUpdatePolicy {
    static let feed = "https://pi-browser.chrisss.me/updates/arm64.xml"
    static let publicKey = "yCKraAwxKFfxmen7rdNi0OyI+65OidaAarqnJfWfF6I="
    static let testIdentifier = "local.pi.desktop.updatetest"

    static func fixtureAllowed(bundle: URL, environment: [String: String]) -> Bool {
        let root = bundle.deletingLastPathComponent().deletingLastPathComponent().resolvingSymlinksInPath()
        guard root.lastPathComponent.hasPrefix("pi13-update."),
              ["/private/var/folders/", "/var/folders/", "/private/tmp/", "/tmp/"].contains(where: { root.path.hasPrefix($0) }),
              environment["CRA_TEST_BACKGROUND"] == "1" else { return false }
        let paths = ["CRA_COMMAND_FILE": "commands", "CRA_DATA_DIR": "data", "CFFIXED_USER_HOME": "home", "HOME": "home"]
        return paths.allSatisfy { name, component in
            guard let value = environment[name], value.hasPrefix("/") else { return false }
            return URL(fileURLWithPath: value).resolvingSymlinksInPath().path == root.appendingPathComponent(component).path
        }
    }

    static var isFixture: Bool {
        Bundle.main.bundleIdentifier == testIdentifier &&
            fixtureAllowed(bundle: Bundle.main.bundleURL, environment: ProcessInfo.processInfo.environment)
    }

    static func endpoint(info: [String: Any], bundlePath: String, home: String, environment: [String: String]) -> String? {
        guard let id = info["CFBundleIdentifier"] as? String,
              let url = info["SUFeedURL"] as? String,
              let key = info["SUPublicEDKey"] as? String, Data(base64Encoded: key)?.count == 32,
              info["SUSendProfileInfo"] as? Bool == false,
              info["SUAllowsKeyRotationBeforeExtraction"] as? Bool == false,
              info["SURequireSignedFeed"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              info["SUEnableAutomaticChecks"] as? Bool == true,
              info["SUAutomaticallyUpdate"] as? Bool == true else { return nil }

        if id == testIdentifier {
            guard fixtureAllowed(bundle: URL(fileURLWithPath: bundlePath), environment: environment),
                  let port = URL(string: url)?.port, (1024...65535).contains(port),
                  url == "http://127.0.0.1:\(port)/arm64.xml" else { return nil }
            return url
        }

        guard id == "local.pi.desktop", url == feed, key == publicKey,
              info["SUScheduledCheckInterval"] as? Int == 28_800,
              let version = info["CFBundleShortVersionString"] as? String,
              version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+-pi\.[0-9]+$"#, options: .regularExpression) != nil,
              let preview = Int(version.split(separator: ".").last ?? ""), preview >= 13,
              bundlePath == "/Applications/Pi.app" || bundlePath == home + "/Applications/Pi.app",
              ["CRA_DATA_DIR", "PI_DATA_DIR", "CRA_COMMAND_FILE", "CRA_TEST_BACKGROUND", "CRA_SCENARIO_DATA"]
                  .allSatisfy({ environment[$0] == nil }) else { return nil }
        return feed
    }

    static var endpoint: String? {
        endpoint(info: Bundle.main.infoDictionary ?? [:], bundlePath: Bundle.main.bundlePath,
                 home: NSHomeDirectory(), environment: ProcessInfo.processInfo.environment)
    }

    /// The pending marker is written on staging or installation. An unsuccessful restart
    /// into the old build, a fresh install and an unrelated replacement must not claim success.
    static func shouldCelebrate(current: String, pending: String?, seen: String?) -> Bool {
        !current.isEmpty && current == pending && current != seen
    }

    static func notes(_ text: String?) -> String? {
        guard let text, text.utf8.count <= 16_384 else { return nil }
        let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }
}
