import Foundation

// Only the Chromium preference bridge is simulated. Keep one synthetic file per
// profile and fail if the application attempts any other browser operation.
public enum CraEngineRuntime {
    public static func loadState(ofProfile _: String?) -> Int { 2 }
    private static func preferenceFile(_ key: String, _ path: String?) -> URL {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CRA_DATA_DIR"]!, isDirectory: true)
            .resolvingSymlinksInPath().appendingPathComponent("Chromium", isDirectory: true)
        let dir = path.map { URL(fileURLWithPath: $0, isDirectory: true).resolvingSymlinksInPath() }
            ?? root.appendingPathComponent("Default", isDirectory: true)
        precondition(dir.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path)
        precondition(!key.contains("/") && !key.contains(".."))
        return dir.appendingPathComponent("fixture-" + key + ".json")
    }
    public static func preference(_ key: String, forProfile path: String?) -> String? {
        try? String(contentsOf: preferenceFile(key, path), encoding: .utf8)
    }
    public static func setPreference(_ key: String, json: String, forProfile path: String?) -> Bool {
        let file = preferenceFile(key, path)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try json.write(to: file, atomically: true, encoding: .utf8)
            return true
        } catch { return false }
    }
    public static func deleteHistoryURL(_: String, profilePath _: String?) -> Bool { fatalError("unexpected history deletion") }
    public static func setExtensionEnabled(_: String, enabled _: Bool, profilePath _: String?) -> Bool { fatalError("unexpected extension") }
    public static func searchHistory(_: String, profilePath _: String?, maxCount _: Int, completion: @escaping ([[String: Any]]) -> Void) {
        fatalError("unexpected history request")
    }
}
