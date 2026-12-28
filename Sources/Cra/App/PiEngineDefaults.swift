import Foundation

enum PiEngineDefaults {
    /// Only the Chromium omnibox AI integration and its model catalog. Pi's
    /// local AI, web sign-in, secure DNS, component and Safe Browsing updates
    /// are independent. The empty catalog supplies no paths to executable assets.
    static func additions(arguments: [String], catalog: String) -> [String] {
        let flags = arguments.dropFirst()
        var result: [String] = []
        let configured = flags.contains { flag in
            guard flag.hasPrefix("--enable-features=") || flag.hasPrefix("--disable-features=") else { return false }
            return flag.drop(while: { $0 != "=" }).dropFirst().split(separator: ",").contains { feature in
                feature.prefix(while: { $0 != "<" && $0 != ":" })
                    .trimmingCharacters(in: .whitespaces) == "AimEnabled"
            }
        }
        if !configured {
            result.append("--disable-features=AimEnabled")
        }
        if !flags.contains(where: { $0.hasPrefix("--optimization-guide-manifest-override=") }) {
            result.append("--optimization-guide-manifest-override=" + catalog)
        }
        return result
    }

    static func apply() {
        guard Bundle.main.bundleIdentifier == "local.pi.desktop",
              let executable = Bundle.main.executablePath,
              let catalog = Bundle.main.path(forResource: "PiModels", ofType: "json"),
              ProcessInfo.processInfo.environment[UpdatePrewarm.environmentKey] != "1" else { return }
        let arguments = CommandLine.arguments
        if let mode = arguments.dropFirst().first,
           ["--cli", "--mcp", ChromiumFilterLists.origin].contains(mode) || mode.hasPrefix("--type=") { return }
        let extra = additions(arguments: arguments, catalog: catalog)
        guard !extra.isEmpty else { return }
        // Replace this process once, retaining its PID, original raw arguments
        // and LaunchServices registration. Never spawn a second browser.
        var argv = Array(UnsafeBufferPointer(start: CommandLine.unsafeArgv, count: Int(CommandLine.argc)))
        let appended = extra.map { strdup($0) }
        defer { for item in appended { free(item) } }
        guard !appended.contains(where: { $0 == nil }) else { return }
        argv.insert(contentsOf: appended, at: arguments.dropFirst().firstIndex(of: "--") ?? argv.count)
        argv.append(nil)
        _ = argv.withUnsafeMutableBufferPointer { execv(executable, $0.baseAddress!) }
        NSLog("Pi could not apply the optional Chromium startup settings (errno %d)", errno)
    }
}
