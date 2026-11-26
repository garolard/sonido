import Foundation
import Security
import Synchronization

/// Small key → data storage for secrets.
public protocol SecureStore: Sendable {
    func data(for key: String) -> Data?
    func set(_ data: Data?, for key: String)
}

/// Keychain-backed store. Items stay readable after first unlock so background playback
/// can keep talking to the server while the device is locked.
public final class KeychainStore: SecureStore {
    private let service: String

    public init(service: String = "app.sonido") {
        self.service = service
    }

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    public func data(for key: String) -> Data? {
        var query = query(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    public func set(_ data: Data?, for key: String) {
        SecItemDelete(query(key) as CFDictionary)
        guard let data else { return }
        var item = query(key)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}

/// For tests and SwiftUI previews.
public final class InMemorySecureStore: SecureStore {
    private let storage = Mutex<[String: Data]>([:])

    public init() {}

    public func data(for key: String) -> Data? { storage.withLock { $0[key] } }
    public func set(_ data: Data?, for key: String) { storage.withLock { $0[key] = data } }
}
