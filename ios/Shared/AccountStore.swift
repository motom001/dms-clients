import AblagoCore
import Foundation
import Security

/// Address and key of the connected Ablago.
struct Account: Codable, Equatable {
    let address: ServerAddress
    let key: String
}

/// Keeps the account in the keychain: readable only while the iPhone is unlocked, never in a backup or on another device.
/// App and share extension have one keychain group in common (`Config/*.entitlements`), so both find it.
enum AccountStore {
    struct KeychainError: Error { let status: OSStatus }

    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.ablago.account", kSecAttrAccount: "default"]
    }

    /// The iPhone is locked: whether there is an account shows only once it is unlocked.
    static var isLocked: Bool { SecItemCopyMatching(query as CFDictionary, nil) == errSecInteractionNotAllowed }

    static func load() -> Account? {
        var query = query
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Account.self, from: data)
    }

    static func save(_ account: Account) throws {
        delete()
        var query = query
        query[kSecValueData] = try JSONEncoder().encode(account)
        query[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
