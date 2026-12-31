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

/// What the iPhone's own helper for notifications needs to read one: a copy of the pair, in a place of the keychain the
/// app shares with it alone.
public struct NewsKey: Codable, Equatable, Sendable {
    public var pair: Pair
    /// The app asks for Face ID: nothing of a chat shows outside it.
    public var hides: Bool
    public init(pair: Pair, hides: Bool) { self.pair = pair; self.hides = hides }

    private static var item: [CFString: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "ShannonNewsGroup") as? String, !group.isEmpty else { return nil }
        return [kSecClass: kSecClassGenericPassword, kSecAttrService: "Shannon news", kSecAttrAccount: "key", kSecAttrAccessGroup: group, kSecUseDataProtectionKeychain: true]
    }

    public static func load() -> NewsKey? {
        var found: CFTypeRef?
        guard let item, SecItemCopyMatching(item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(NewsKey.self, from: data)
    }

    /// Nil takes it away.
    public static func keep(_ key: NewsKey?) {
        guard let item else { return }
        SecItemDelete(item as CFDictionary)
        guard let key, let data = try? JSONEncoder().encode(key) else { return }
        // Read while the iPhone is locked: that's when they come.
        SecItemAdd(item.merging([kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
    }
}
