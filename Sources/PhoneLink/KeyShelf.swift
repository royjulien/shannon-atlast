import Foundation
import Security

/// Where each end keeps its pairs: the keychain, on this device only.
public struct KeyShelf: Sendable {
    let service: String
    public init(service: String) { self.service = service }

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "pairs", kSecUseDataProtectionKeychain: true]
    }

    /// Nil when it can't be read, which isn't the same as empty.
    public func load() -> [Pair]? {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &found)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode([Pair].self, from: data)
    }

    @discardableResult
    public func save(_ pairs: [Pair]) -> Bool {
        if pairs.isEmpty { return [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(item as CFDictionary)) }
        guard let data = try? JSONEncoder().encode(pairs) else { return false }
        // It's read while the device is locked too, to answer in the background.
        let kept: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(item as CFDictionary, kept as CFDictionary)
        return status == errSecSuccess || (status == errSecItemNotFound && SecItemAdd(item.merging(kept) { $1 } as CFDictionary, nil) == errSecSuccess)
    }
}
