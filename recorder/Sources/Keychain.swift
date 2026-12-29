// The key of the database, kept in the login keychain.

import CryptoKit
import Foundation
import Security

// MARK: - The key

/// The secret key lives in the macOS Keychain, never next to the data.
struct KeychainKey {
    /// The app was first called Recorder. This and the folder keep that name, or saved data could not be opened any
    /// more.
    var service = "local.startup1.recorder"

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "database key"]
    }

    /// Returns nil only if there is no key. If macOS refuses to hand it over, that is an error.
    func load() throws -> SymmetricKey? {
        var item: CFTypeRef?
        var search = query
        search[kSecReturnData] = true
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, data.count == 32 else {
            var problem = StoreError(
                "macOS did not give out the key to your saved data (\(status)). Nothing is lost. Quit and open the app again, and choose Always Allow when macOS asks about the Keychain."
            )
            problem.isLocked = true
            throw problem
        }
        return SymmetricKey(data: data)
    }

    func create() throws -> SymmetricKey {
        let key = SymmetricKey(size: .bits256)
        var item = query
        item[kSecValueData] = key.withUnsafeBytes { Data($0) }
        item[kSecAttrLabel] = "Recorder database key"
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw StoreError("The Keychain did not save the key (\(status)).") }
        return key
    }

    /// After an update, macOS may refuse to delete a key that an older build made, but it does let us replace it.
    /// The old key is gone for good either way.
    func delete() throws {
        var status = SecItemDelete(query as CFDictionary)
        if status == errSecInvalidOwnerEdit {
            let new = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            status = SecItemUpdate(query as CFDictionary, [kSecValueData: new] as CFDictionary)
        }
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw StoreError("The Keychain did not delete the key (\(status)).")
        }
    }
}
