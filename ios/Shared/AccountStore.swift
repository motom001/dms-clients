import AblagoCore
import Foundation
import Security

/// Keeps the libraries in the keychain: readable only while the iPhone is unlocked, never in a backup or on another device.
/// App and share extension have one keychain group in common (`Config/*.entitlements`), so both find them.
enum AccountStore {
    struct KeychainError: Error { let status: OSStatus }

    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.ablago.account", kSecAttrAccount: "default"]
    }

    /// The iPhone is locked: whether there is an account shows only once it is unlocked.
    static var isLocked: Bool { SecItemCopyMatching(query as CFDictionary, nil) == errSecInteractionNotAllowed }

    static func load() -> Accounts {
        var query = query
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return Accounts() }
        return (try? JSONDecoder().decode(Accounts.self, from: data)) ?? Accounts()
    }

    /// Changes them in place: a write that fails must not cost the access to the other libraries.
    static func save(_ accounts: Accounts) throws {
        guard !accounts.all.isEmpty else { return delete() }
        let values: [CFString: Any] = [
            kSecValueData: try JSONEncoder().encode(accounts), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(values) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
