import CraEngine
import Foundation
import ObjectiveC

/// Check the linked engine, including when a developer supplies a custom
/// framework. The older bridge implements fetchPluginURL but follows hops
/// before its caller can inspect them. Version strings cannot distinguish it.
enum PiRestrictedFetch {
    static let canCheckRedirects: Bool = supportsChecks(CraEngineRuntime.self)

    static func supportsChecks(_ type: AnyClass) -> Bool {
        let selector = NSSelectorFromString("piChecksPluginRedirects")
        guard let method = class_getClassMethod(type, selector),
              method_getNumberOfArguments(method) == 2 else { return false }
        let result = method_copyReturnType(method)
        defer { free(result) }
        guard ["B", "c"].contains(String(cString: result)) else { return false }
        typealias Check = @convention(c) (AnyClass, Selector) -> ObjCBool
        let check = unsafeBitCast(method_getImplementation(method), to: Check.self)
        return check(type, selector).boolValue
    }

    /// One public feed hop. Only the host can start the suspended task, after
    /// checking that the grant is current. No automatic replay on redirects.
    static func feed(_ url: URL, accept: String?, completion: @escaping (Int, String, String, String) -> Void) -> URLSessionDataTask {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let delegate = FeedHop(url, completion: completion)
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil).dataTask(with: request)
    }
}

/// One URLSession per hop. Its private serial delegate queue owns all fields.
private final class FeedHop: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit = 4 * 1024 * 1024
    private let requested: URL
    private let completion: (Int, String, String, String) -> Void
    private var redirect: (Int, URL)?
    private var data = Data()
    private var response: HTTPURLResponse?

    init(_ url: URL, completion: @escaping (Int, String, String, String) -> Void) {
        requested = url
        self.completion = completion
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection reply: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if reply.url == requested, let target = request.url {
            redirect = (reply.statusCode, target)
        }
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive reply: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = reply as? HTTPURLResponse, http.url == requested,
              http.expectedContentLength <= limit else { completionHandler(.cancel); return }
        response = http
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        guard redirect == nil, response != nil else { return }
        guard chunk.count <= limit - data.count else {
            response = nil
            data.removeAll()
            dataTask.cancel()
            return
        }
        data.append(chunk)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        let reply: (Int, String, String, String)
        if error == nil, let redirect {
            reply = (redirect.0, redirect.1.absoluteString, "", "")
        } else if error == nil, let response, !(300..<400).contains(response.statusCode) {
            reply = (response.statusCode, requested.absoluteString, response.mimeType ?? "", String(decoding: data, as: UTF8.self))
        } else {
            reply = (0, requested.absoluteString, "", "")
        }
        DispatchQueue.main.async { [completion] in completion(reply.0, reply.1, reply.2, reply.3) }
    }
}
