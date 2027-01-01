import Foundation
import Security

/// Stores the paired session. The token never goes to the user defaults or a backup.
nonisolated enum Keychain {
    private static var query: [CFString: Any] { [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "giggletube.session", kSecAttrAccount: "default",
    ] }

    /// Replaces the stored value, or deletes it when nil.
    static func save(_ value: Data?) {
        SecItemDelete(query as CFDictionary)
        guard let value else { return }
        var item = query
        item[kSecValueData] = value
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    /// Reads the stored value.
    static func load() -> Data? {
        var lookup = query
        lookup[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}
