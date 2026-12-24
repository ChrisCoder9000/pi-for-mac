import Foundation

/// Each hop uses a fresh anonymous session. Validate the first URL and every subsequent target.
@MainActor
final class LinkSummaryFetch {
    struct Page { var html: String; var url: URL }
    struct Response {
        var status: Int
        var url: String
        var location: String = ""
        var mime: String = "text/html"
        var body: String = ""
        var receivedBytes: Int
    }
    /// (target, reserved and always nil, bytes left, seconds left, completion) → cancel.
    typealias Start = (URL, String?, Int, TimeInterval, @escaping @MainActor (Response) -> Void) -> (@MainActor () -> Void)
    private let clock: Scheduler
    private let start: Start

    init(clock: Scheduler? = nil, start: Start? = nil, protocolClasses: [AnyClass]? = nil) {
        self.clock = clock ?? LiveScheduler.shared
        self.start = start ?? { url, _, remaining, seconds, done in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
            configuration.urlCredentialStorage = nil
            configuration.urlCache = nil
            configuration.httpAdditionalHeaders = nil
            configuration.timeoutIntervalForResource = seconds
            if let protocolClasses { configuration.protocolClasses = protocolClasses }
            let session = URLSession(configuration: configuration, delegate: NoIdentity(), delegateQueue: nil)
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: seconds)
            request.httpShouldHandleCookies = false
            request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
            let work = Task.detached(priority: .utility) {
                defer { session.invalidateAndCancel() }
                let failure = Response(status: 0, url: url.absoluteString, receivedBytes: 0)
                do {
                    let (stream, raw) = try await session.bytes(for: request)
                    guard let reply = raw as? HTTPURLResponse, reply.url == url,
                          reply.expectedContentLength <= Int64(remaining) else { throw URLError(.badServerResponse) }
                    var body = Data()
                    for try await byte in stream {
                        guard body.count < remaining else { throw URLError(.dataLengthExceedsMaximum) }
                        if body.count % 4096 == 0 { try Task.checkCancellation() }
                        body.append(byte)
                    }
                    guard !Task.isCancelled else { return }
                    let data = Response(status: reply.statusCode, url: url.absoluteString,
                                        location: reply.value(forHTTPHeaderField: "Location") ?? "",
                                        mime: reply.mimeType ?? "", body: String(decoding: body, as: UTF8.self),
                                        receivedBytes: body.count)
                    await done(data)
                } catch {
                    if !Task.isCancelled { await done(failure) }
                }
            }
            return { work.cancel(); session.invalidateAndCancel() }
        }
    }

    private final class NoIdentity: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            // Return the original 3xx. Operation validates the Location and budgets the next hop.
            completionHandler(nil)
        }

        // Only normal TLS server validation is allowed. No client certificate, proxy, HTTP or negotiated sign-in.
        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                              ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            urlSession(session, didReceive: challenge, completionHandler: completionHandler)
        }

    }

    func load(_ request: LinkSummaryRequest) async -> Page? {
        let operation = Operation(request: request, clock: clock, start: start)
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Page?, Never>) in
                // Cancellation may have won before the continuation was registered.
                guard !operation.ended else { continuation.resume(returning: nil); return }
                operation.continuation = continuation
                if Task.isCancelled { operation.finish(nil) } else { operation.begin() }
            }
        } onCancel: {
            Task { @MainActor in operation.finish(nil) }
        }
        return Task.isCancelled ? nil : result
    }

    /// Concrete per-load ownership: one continuation, one active hop and one aggregate deadline.
    @MainActor private final class Operation {
        let request: LinkSummaryRequest
        let clock: Scheduler
        let start: Start
        var continuation: CheckedContinuation<Page?, Never>?
        var cancelHop: (@MainActor () -> Void)?
        var timer: ScheduledWork?
        var ended = false
        var hop = 0
        var redirects = 0
        var receivedBytes = 0
        var visited: Set<URL> = []
        let expires: Date

        init(request: LinkSummaryRequest, clock: Scheduler, start: @escaping Start) {
            self.request = request
            self.clock = clock
            self.start = start
            self.expires = clock.now.addingTimeInterval(LinkSummaryFetchPolicy.timeout)
        }

        func begin() {
            timer = clock.after(LinkSummaryFetchPolicy.timeout) { [weak self] in self?.finish(nil) }
            guard let url = LinkSummaryFetchPolicy.target(request.link.absoluteString, httpsOnly: request.httpsOnly) else { finish(nil); return }
            fetch(url)
        }

        func fetch(_ url: URL) {
            let remaining = expires.timeIntervalSince(clock.now)
            guard !ended, remaining > 0, receivedBytes < LinkSummaryFetchPolicy.maximumBytes,
                  visited.insert(url).inserted else { finish(nil); return }
            hop += 1
            let current = hop
            let cancel = start(url, nil, LinkSummaryFetchPolicy.maximumBytes - receivedBytes, remaining) { [weak self] response in
                guard let self, !self.ended, self.hop == current else { return }
                self.cancelHop = nil
                self.receive(response)
            }
            // Create can fail/complete synchronously, including a whole redirect chain. Never
            // overwrite its next active handle or retain a finished handle in that race.
            if ended || hop != current { cancel() } else { cancelHop = cancel }
        }

        func receive(_ response: Response) {
            guard clock.now < expires, response.receivedBytes >= 0,
                  response.receivedBytes <= LinkSummaryFetchPolicy.maximumBytes - receivedBytes,
                  let finalURL = LinkSummaryFetchPolicy.target(response.url, httpsOnly: false),
                  !request.httpsOnly || finalURL.scheme == "https" else { finish(nil); return }
            receivedBytes += response.receivedBytes
            if [301, 302, 303, 307, 308].contains(response.status) {
                guard redirects < LinkSummaryFetchPolicy.maximumRedirects, !response.location.isEmpty,
                      let next = LinkSummaryFetchPolicy.target(response.location, relativeTo: finalURL, httpsOnly: request.httpsOnly) else { finish(nil); return }
                redirects += 1
                fetch(next)
                return
            }
            let mime = response.mime.lowercased().split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
            guard (200..<300).contains(response.status), mime.isEmpty || mime == "text/html" || mime == "application/xhtml+xml",
                  !response.body.isEmpty else { finish(nil); return }
            finish(Page(html: response.body, url: finalURL))
        }

        func finish(_ page: Page?) {
            guard !ended else { return }
            ended = true
            timer?.cancel()
            timer = nil
            let cancel = cancelHop
            cancelHop = nil
            let done = continuation
            continuation = nil
            cancel?()
            done?.resume(returning: page)
        }
    }
}
