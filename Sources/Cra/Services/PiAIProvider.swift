import Foundation
import Security

/// API access is independent of the web login. No endpoint, credential or prompt
/// comes from a page, a browser profile, imported settings, or a sync bundle.
enum PiAIProvider: String, CaseIterable, Identifiable, Sendable {
    case apple = "Apple Intelligence"
    case openAI = "OpenAI API"
    case anthropic = "Claude API"
    case gemini = "Gemini API"

    /// Stored and window-only keys must be suitable for a single HTTP header.
    func validateKey(_ key: String) throws {
        guard self != .apple, !key.isEmpty, key.utf8.count < 4096,
              key.utf8.allSatisfy({ (33...126).contains($0) }) else { throw PiAIError.invalidKey }
    }

    var id: String { rawValue }
    var host: String {
        switch self {
        case .apple: return "This Mac"
        case .openAI: return "api.openai.com"
        case .anthropic: return "api.anthropic.com"
        case .gemini: return "generativelanguage.googleapis.com"
        }
    }
}

enum PiAIError: LocalizedError {
    case permission, invalidKey, invalidModel, invalidText, unavailable, credentials, keychainEntitlement, missingKey, rateLimit, rejected, offline, tooLarge, noAnswer, blocked, timedOut, modelUnavailable
    var errorDescription: String? {
        switch self {
        case .permission: return "Review this request again before sending."
        case .invalidKey: return "Enter an API key issued by the selected provider."
        case .invalidModel: return "Enter a valid model ID for your API account."
        case .invalidText: return "Enter a question. Keep the question, excerpt and instructions under 32 KB combined."
        case .unavailable: return "The on-device model is unavailable. Check Apple Intelligence in System Settings or try a shorter question."
        case .credentials: return "Pi could not access the device Keychain. Check that this Mac is unlocked and try again."
        case .keychainEntitlement: return "This build can only use an API key for the current window. Pi cannot save or remove keys on this Mac."
        case .missingKey: return "There is no saved API key for this provider."
        case .rateLimit: return "The provider reported a limit. Check your API usage or billing before trying again."
        case .rejected: return "The provider declined this request. Check the model, key permissions and request length."
        case .offline: return "The request failed or timed out. Pi will not retry automatically."
        case .tooLarge: return "The response exceeded Pi’s size limit."
        case .blocked: return "The provider blocked this response. No other provider was contacted."
        case .timedOut: return "The request timed out. Pi did not retry it."
        case .modelUnavailable: return "The provider could not find this model for your account. Check the model ID and access."
        case .noAnswer: return "The provider returned no usable text. No other provider was contacted."
        }
    }
}

struct PiAIRequest: Equatable, Sendable {
    let provider: PiAIProvider
    let model: String
    let question: String
    let excerpt: String

    var instructions = ""

    static func commandQuestion(_ query: String) -> String? {
        let trimmed = query.drop(while: { $0.isWhitespace })
        let prefix = "ask pi"
        guard trimmed.prefix(prefix.count).lowercased() == prefix else { return nil }
        let remaining = trimmed.dropFirst(prefix.count)
        guard remaining.isEmpty || remaining.first?.isWhitespace == true else { return nil }
        return String(remaining.drop(while: { $0.isWhitespace }))
    }

    var text: String {
        var result = question
        if !excerpt.isEmpty { result += "\n\nSelected text\n" + excerpt }
        if !instructions.isEmpty { result += "\n\nInstructions\n" + instructions }
        return result
    }

    func validate() throws {
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= 32_000 else { throw PiAIError.invalidText }
        if provider != .apple {
            guard !model.isEmpty, model.utf8.count <= 128,
                  model.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                          (97...122).contains($0) || [45, 46, 95].contains($0) }),
                  !model.hasPrefix(".") else { throw PiAIError.invalidModel }
        }
    }

    /// The caller can only send a snapshot after a separate review step.
    fileprivate func request(key: String) throws -> URLRequest {
        try validate()
        try provider.validateKey(key)
        let path: String, body: [String: Any], headers: [String: String]
        switch provider {
        case .apple: throw PiAIError.permission
        case .openAI:
            path = "/v1/responses"
            headers = ["Authorization": "Bearer " + key]
            body = ["model": model, "input": text, "store": false, "max_output_tokens": 2048]
        case .anthropic:
            path = "/v1/messages"
            headers = ["x-api-key": key, "anthropic-version": "2023-06-01"]
            body = ["model": model, "messages": [["role": "user", "content": text]], "max_tokens": 2048]
        case .gemini:
            path = "/v1beta/models/" + model + ":generateContent"
            headers = ["x-goog-api-key": key]
            body = ["contents": [["role": "user", "parts": [["text": text]]]],
                    "generationConfig": ["maxOutputTokens": 2048]]
        }
        guard let url = URL(string: "https://" + provider.host + path), url.host == provider.host else { throw PiAIError.invalidModel }
        var result = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
        result.httpMethod = "POST"
        result.httpShouldHandleCookies = false
        result.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (field, value) in headers { result.setValue(value, forHTTPHeaderField: field) }
        result.httpBody = try JSONSerialization.data(withJSONObject: body)
        return result
    }

    fileprivate func response(_ data: Data, status: Int) throws -> String {
        guard (200...299).contains(status) else {
            switch status {
            case 401, 403: throw PiAIError.invalidKey
            case 404: throw PiAIError.modelUnavailable
            case 408, 504: throw PiAIError.timedOut
            case 429: throw PiAIError.rateLimit
            case 500...599: throw PiAIError.offline
            default: throw PiAIError.rejected
            }
        }
        typealias Object = [String: Any]
        guard let root = try? JSONSerialization.jsonObject(with: data) as? Object else { throw PiAIError.noAnswer }
        let texts: [String]
        switch provider {
        case .apple: throw PiAIError.permission
        case .openAI:
            texts = (root["output"] as? [Object] ?? []).filter { $0["type"] as? String == "message" }
                .flatMap { $0["content"] as? [Object] ?? [] }
                .filter { $0["type"] as? String == "output_text" }.compactMap { $0["text"] as? String }
        case .anthropic:
            texts = (root["content"] as? [Object] ?? []).filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
        case .gemini:
            let candidate = (root["candidates"] as? [Object])?.first
            if let reason = (root["promptFeedback"] as? Object)?["blockReason"] as? String,
               !reason.isEmpty, reason != "BLOCK_REASON_UNSPECIFIED" { throw PiAIError.blocked }
            if let finish = candidate?["finishReason"] as? String,
               ["SAFETY", "BLOCKLIST", "PROHIBITED_CONTENT", "SPII", "RECITATION", "IMAGE_SAFETY"].contains(finish) {
                throw PiAIError.blocked
            }
            guard ["STOP", "MAX_TOKENS"].contains(candidate?["finishReason"] as? String ?? "STOP") else { throw PiAIError.noAnswer }
            let content = candidate?["content"] as? Object
            texts = (content?["parts"] as? [Object] ?? []).filter { $0["thought"] as? Bool != true }
                .compactMap { $0["text"] as? String }
        }
        let answer = texts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { throw PiAIError.noAnswer }
        return answer
    }
}

protocol PiAITransport: Sendable {
    func post(_ request: URLRequest) async throws -> (Data, Int)
}

struct PiAIHTTPS: PiAITransport {
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    func post(_ request: URLRequest) async throws -> (Data, Int) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse, response.url == request.url else { throw PiAIError.rejected }
        guard (200...299).contains(response.statusCode) else { return (Data(), response.statusCode) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 2 * 1024 * 1024 else { throw PiAIError.tooLarge }
            data.append(byte)
        }
        return (data, response.statusCode)
    }
}

/// One in-memory approval per review. A change to any input or the permission
/// discards it. There are no background sends, automatic retries or fallbacks.
@MainActor
final class PiAIApproval {
    private var reviewed: PiAIRequest?
    private var generation = UUID()
    func cancel() { generation = UUID(); reviewed = nil }
    func review(_ draft: PiAIRequest, enabled: Bool) throws {
        cancel()
        guard enabled, draft.provider != .apple else { throw PiAIError.permission }
        try draft.validate()
        reviewed = draft
    }
    func send(_ draft: PiAIRequest, enabled: Bool, key: String, transport: any PiAITransport = PiAIHTTPS()) async throws -> String {
        let approved = reviewed
        cancel()
        guard enabled, approved == draft else { throw PiAIError.permission }
        let request = try draft.request(key: key)
        try Task.checkCancellation()
        let sent = generation
        let result: (Data, Int)
        do {
            result = try await transport.post(request)
        } catch {
            guard generation == sent, !Task.isCancelled else { throw CancellationError() }
            if (error as? URLError)?.code == .timedOut { throw PiAIError.timedOut }
            throw error
        }
        try Task.checkCancellation()
        guard generation == sent else { throw CancellationError() }
        return try draft.response(result.0, status: result.1)
    }
}

/// A retained key requires an explicit Save. Loading and removal also require a
/// user action. A build lacking keychain entitlements never falls back to disk.
enum PiAIKeys {
    /// Inspect our own signature without attempting a Keychain lookup on startup.
    /// A Developer ID signature alone does not grant a data protection access group.
    static let canPersist: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let identifier = SecTaskCopyValueForEntitlement(task, "com.apple.application-identifier" as CFString, nil) as? String
        let groups = SecTaskCopyValueForEntitlement(task, "keychain-access-groups" as CFString, nil) as? [String]
        return identifier?.isEmpty == false || groups?.contains(where: { !$0.isEmpty }) == true
    }()

    private static func requireSuccess(_ status: OSStatus) throws {
        if status == errSecMissingEntitlement { throw PiAIError.keychainEntitlement }
        if status != errSecSuccess { throw PiAIError.credentials }
    }

    private static func query(_ provider: PiAIProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "pi.local") + ".optional-ai",
         kSecAttrAccount as String: provider.host,
         kSecUseDataProtectionKeychain as String: true,
         kSecAttrSynchronizable as String: false]
    }
    static func save(_ key: String, for provider: PiAIProvider) throws {
        try provider.validateKey(key)
        let attributes: [String: Any] = [kSecValueData as String: Data(key.utf8),
                                         kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let item = query(provider)
        let status = SecItemAdd(item.merging(attributes) { _, rhs in rhs } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            try requireSuccess(SecItemUpdate(item as CFDictionary, attributes as CFDictionary))
        } else { try requireSuccess(status) }
    }

    static func load(_ provider: PiAIProvider) throws -> String {
        guard provider != .apple else { throw PiAIError.invalidKey }
        var item = query(provider)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { throw PiAIError.missingKey }
        try requireSuccess(status)
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8) else { throw PiAIError.credentials }
        try provider.validateKey(key)
        return key
    }

    static func remove(_ provider: PiAIProvider) throws {
        guard provider != .apple else { throw PiAIError.invalidKey }
        let status = SecItemDelete(query(provider) as CFDictionary)
        if status != errSecItemNotFound { try requireSuccess(status) }
    }
}
