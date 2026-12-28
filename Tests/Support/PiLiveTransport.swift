import Foundation

// Stand in for the pinned engine's one-hop, callback-based request. This uses
// real loopback HTTP without storing cookies or credentials or following redirects.
public final class CraEngineRuntime: NSObject, URLSessionTaskDelegate {
    @objc public static func piChecksPluginRedirects() -> Bool { true }
    private static let session = URLSession(configuration: .ephemeral, delegate: CraEngineRuntime(), delegateQueue: .main)

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    public static func fetchPluginURL(_ url: String, headers: [String: String]?, profilePath: String?,
                                      completion: @escaping (Int, String, String, String) -> Void) {
        let target = URL(string: url)!
        precondition(target.host == "127.0.0.1" && profilePath == nil)
        session.dataTask(with: target) { data, reply, error in
            guard let http = reply as? HTTPURLResponse, error == nil else { fatalError("Loopback request failed") }
            let next = http.value(forHTTPHeaderField: "Location") ?? url
            completion(http.statusCode, next, "", String(decoding: data ?? Data(), as: UTF8.self))
        }.resume()
    }

    public static func postPluginURL(_ url: String, json: String, headers: [String: String]?, profilePath: String?,
                                     completion: @escaping (Int, String, String, String) -> Void) {
        fatalError("Unexpected POST")
    }
}
