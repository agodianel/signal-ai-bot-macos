import Foundation
import Security

/// API keys live in the macOS Keychain, never in the settings file. Each service has its own.
nonisolated enum Keychain {
    static let claude = "claude-api-key"

    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            "Keychain: " + ((SecCopyErrorMessageString(status, nil) as String?) ?? "error \(status)")
        }
    }

    private static func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: AppFiles.testHome == nil ? "Signal Bot" : "Signal Bot (test)",
         kSecAttrAccount: name]
    }

    /// Checks without reading the secret, so macOS doesn't ask for permission.
    static func hasKey(_ name: String = claude) -> Bool {
        #if TESTHOOKS
        if let testKeys { return testKeys[name] != nil }
        #endif
        return SecItemCopyMatching(query(name) as CFDictionary, nil) == errSecSuccess
    }

    #if TESTHOOKS
    /// Made-up keys, so tests never touch the Keychain or make macOS ask for permission.
    private static let testKeys = ProcessInfo.processInfo.environment["SIGNALBOT_KEYS"].flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) }
    #endif

    static func read(_ name: String = claude) throws -> String? {
        #if TESTHOOKS
        if let testKeys { return testKeys[name] }
        #endif
        var q = query(name)
        q[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String, as name: String = claude) throws {
        let data = Data(key.utf8)
        var status = SecItemUpdate(query(name) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(name)
            q[kSecValueData] = data
            q[kSecAttrLabel] = name == claude ? "Signal Bot: Claude API key" : "Signal Bot: \(name)"
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    static func delete(_ name: String = claude) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
