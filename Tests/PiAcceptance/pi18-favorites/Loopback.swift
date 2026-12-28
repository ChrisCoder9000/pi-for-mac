import Foundation

/// Replace the engine boundary, keeping the production plugin, origin checks,
/// process bridge, refresh queue and access tokens. No request goes to GitHub.
public final class CraEngineRuntime: NSObject, URLSessionTaskDelegate {
    @objc public static func piChecksPluginRedirects() -> Bool { true }
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config, delegate: CraEngineRuntime(), delegateQueue: .main)
    }()

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    public static func fetchPluginURL(_ url: String, headers: [String: String]?, profilePath: String?,
                                      completion: @escaping (Int, String, String, String) -> Void) {
        let target = URL(string: url)!
        precondition(target.scheme == "https" && target.host == "github.com" && profilePath == nil)
        let port = UInt16(ProcessInfo.processInfo.environment["PI_FIXTURE_PORT"]!)!
        let local = URL(string: "http://127.0.0.1:\(port)" + target.path)!
        session.dataTask(with: local) { data, reply, error in
            guard let http = reply as? HTTPURLResponse, error == nil else { fatalError("loopback failed") }
            let next = http.value(forHTTPHeaderField: "Location") ?? url
            completion(http.statusCode, next, "", String(decoding: data ?? Data(), as: UTF8.self))
        }.resume()
    }
    public static func postPluginURL(_ url: String, json: String, headers: [String: String]?, profilePath: String?,
                                     completion: @escaping (Int, String, String, String) -> Void) {
        fatalError("unexpected POST")
    }
}
