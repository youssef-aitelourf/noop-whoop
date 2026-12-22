import Foundation
import Security

public enum KeychainStoreError: LocalizedError, Sendable, Equatable {
    case encodingFailed
    case unexpectedStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return coreText("Impossible d'encoder la valeur en UTF-8 pour le trousseau iOS.")
        case .unexpectedStatus(let status):
            return coreText("Erreur Keychain iOS (OSStatus \(String(status))).")
        }
    }
}

public final class KeychainStore: Sendable {
    public enum Keys {
        public static let aiApiKey = "noop.ai.api_key"
        public static let whoopClientId = "noop.whoop.client_id"
        public static let whoopClientSecret = "noop.whoop.client_secret"
        public static let whoopTokens = "noop.whoop.oauth_tokens"
        public static let serverToken = "noop.server.token"
    }

    public static let shared = KeychainStore()

    public let service: String
    private let lock = NSLock()

    public init(service: String = "com.youssefaitelourf.noop") {
        self.service = service
    }

    public func save(_ value: String, forKey key: String) throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainStoreError.encodingFailed
        }

        lock.lock()
        defer { lock.unlock() }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus == errSecSuccess {
                return
            }
            if addStatus == errSecDuplicateItem {
                let retryStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
                if retryStatus == errSecSuccess {
                    return
                }
                throw KeychainStoreError.unexpectedStatus(retryStatus)
            }
            throw KeychainStoreError.unexpectedStatus(addStatus)
        }

        throw KeychainStoreError.unexpectedStatus(updateStatus)
    }

    public func read(forKey key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func delete(forKey key: String) {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        _ = SecItemDelete(query as CFDictionary)
    }
}
