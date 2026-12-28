import Foundation
import Security
import LocalAuthentication

/// Exercise the production SecItem queries in separate processes. The fixture
/// namespace is unique for each invocation and can never be Pi's own service.
@main
struct Probe {
    static let prefix = "local.pi.fixture.keys."
    static let providers = PiAIProvider.allCases.filter { $0 != .apple }

    struct Failure: Error {
        let detail: String
        init(_ text: String) { detail = text }
    }

    static func check(_ provider: PiAIProvider, present: Bool) throws {
        let context = LAContext()
        context.interactionNotAllowed = true
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier! + ".optional-ai",
            kSecAttrAccount as String: provider.host,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecReturnAttributes as String: true,
            kSecUseAuthenticationContext as String: context
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == (present ? errSecSuccess : errSecItemNotFound) else {
            throw Failure("unexpected Keychain probe status \(status)")
        }
        if present {
            guard let attrs = result as? [String: Any],
                  attrs[kSecAttrAccessible as String] as? String == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String,
                  attrs[kSecAttrSynchronizable as String] as? Bool != true else {
                throw Failure("unexpected storage attributes")
            }
        }
    }

    static func main() {
        let args = CommandLine.arguments
        guard args.count == 3, let uuid = UUID(uuidString: args[1]),
              Bundle.main.bundleIdentifier == prefix + uuid.uuidString.lowercased() else { exit(64) }
        do {
            try test(args[2])
            print("PASS \(args[2])")
        } catch {
            print("FAIL \(args[2]) \((error as? Failure)?.detail ?? "provider operation failed")")
            exit(1)
        }
    }

    static func test(_ stage: String) throws {
        switch stage {
        case "denied":
            guard !PiAIKeys.canPersist else { throw Failure("unexpected access group") }
            for provider in providers {
                do {
                    try PiAIKeys.save("fixture-" + provider.host, for: provider)
                    throw Failure("unexpected successful write")
                } catch PiAIError.keychainEntitlement { }
                try check(provider, present: false)
            }
            print("Device Keychain unavailable (errSecMissingEntitlement). Persistence remains unverified.")
        case "empty":
            for provider in providers { try check(provider, present: false) }
        case "insert":
            guard PiAIKeys.canPersist else { throw Failure("fixture lacks an application identifier or Keychain group") }
            for provider in providers {
                try PiAIKeys.save("fixture-" + provider.host, for: provider)
            }
        case "rotate":
            for provider in providers {
                try check(provider, present: true)
                guard try PiAIKeys.load(provider) == "fixture-" + provider.host else { throw Failure("key mismatch") }
            }
            try PiAIKeys.save("fixture-rotated", for: .openAI)
            try PiAIKeys.remove(.anthropic)
        case "relaunch":
            try check(.anthropic, present: false)
            try check(.openAI, present: true)
            try check(.gemini, present: true)
            guard try PiAIKeys.load(.openAI) == "fixture-rotated",
                  try PiAIKeys.load(.gemini) == "fixture-" + PiAIProvider.gemini.host else {
                throw Failure("rotation affected a different provider")
            }
        case "clean":
            var failed = false
            for provider in providers {
                do { try PiAIKeys.remove(provider) } catch { failed = true }
            }
            if failed { throw Failure("cleanup failed") }
        default: throw Failure("unknown stage")
        }
    }
}
