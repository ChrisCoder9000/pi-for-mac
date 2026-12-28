import Foundation

/// This fixture has the old networking methods and no redirect capability.
public final class CraEngineRuntime: NSObject {
    public static func fetchPluginURL(_ url: String, headers: [String: String]?, profilePath: String?,
                                      completion: @escaping (Int, String, String, String) -> Void) {
        fatalError("Dispatched a session request on the old engine")
    }

    public static func postPluginURL(_ url: String, json: String, headers: [String: String]?, profilePath: String?,
                                     completion: @escaping (Int, String, String, String) -> Void) {
        fatalError("Dispatched a session POST on the old engine")
    }
}
