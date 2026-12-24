import AppKit
import LocalAuthentication
import Security
import WebKit

struct SavedPassword: Codable, Sendable, Hashable {
    /// Chrome's signon realm or origin, e.g. "https://accounts.google.com/".
    let site: String
    let username: String
    let password: String
    let lastUsed: Date?

    var host: String { URL(string: site)?.host() ?? site }
    var login: SavedLogin { SavedLogin(site: site, username: username, lastUsed: lastUsed) }
}

/// The keychain has passwords but didn't hand them over: never to be taken for "there are none".
enum VaultError: LocalizedError {
    case locked(OSStatus)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .locked(let status):
            "Your Mac's keychain didn't let Shannon read your saved passwords (\(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")). Nothing was changed. Try again, and choose Always Allow if macOS asks."
        case .unreadable:
            "Your saved passwords are in the keychain but couldn't be read. Nothing was changed."
        }
    }
}

/// Saved passwords, kept in the macOS keychain (one item per profile). Claude never reads them:
/// only the user can fill one, after Touch ID or their Mac password.
enum PasswordVault {
    // The test copy keeps its own, so trying things there never touches real passwords.
    private static let service = Atlast.isTestCopy ? "app.atlast.test.passwords" : "com.julienroy.shannon.passwords"
    static let cards = Atlast.isTestCopy ? "app.atlast.test.cards" : "com.julienroy.shannon.cards"
    /// Where Atlast kept them as an app of its own. Those items are Atlast's, so macOS asks before Shannon
    /// reads them: that happens once, then Shannon has a copy of its own. The originals are never changed.
    private static let atlastService = [service: "app.atlast.passwords", cards: "app.atlast.cards"]

    static func save(_ passwords: [SavedPassword], profile: String) throws {
        try store(passwords, service: service, profile: profile)
        SavedLogins.write(passwords.map(\.login), profile: profile)
    }

    /// Throws when there are passwords that can't be read; empty only when there are none.
    static func load(profile: String) throws -> [SavedPassword] { try read(service: service, profile: profile) ?? [] }

    /// Adds a browser's passwords to the ones saved. For the same site and username the one used last stays: a
    /// password you changed here isn't put back to the old one.
    @discardableResult
    static func add(_ new: [SavedPassword], profile: String) throws -> Int {
        let saved = try load(profile: profile), merged = merge(newer(new, than: saved), into: saved)
        try save(merged, profile: profile)
        return merged.count
    }

    /// Adds passwords from another browser or a file: ones already saved here stay. Returns how many were new.
    static func bring(_ new: [SavedPassword], profile: String) throws -> Int {
        let saved = try load(profile: profile), merged = merge(saved, into: new)
        if merged.count > saved.count { try save(merged, profile: profile) }
        return merged.count - saved.count
    }

    private struct Account: Hashable { let site, username: String }

    /// `new` without the ones saved here since.
    static func newer(_ new: [SavedPassword], than saved: [SavedPassword]) -> [SavedPassword] {
        let used = Dictionary(saved.map { (Account(site: $0.site, username: $0.username), $0.lastUsed ?? .distantPast) }, uniquingKeysWith: max)
        return new.filter { ($0.lastUsed ?? .distantPast) >= used[Account(site: $0.site, username: $0.username)] ?? .distantPast }
    }

    static func merge(_ new: [SavedPassword], into saved: [SavedPassword]) -> [SavedPassword] {
        var seen = Set<Account>()
        return (new + saved).filter { seen.insert(Account(site: $0.site, username: $0.username)).inserted }
    }

    /// Whether the profile has saved passwords, without reading them.
    static func exists(profile: String) -> Bool {
        has(service: service, profile: profile) || atlastService[service].map { has(service: $0, profile: profile) } == true
    }

    /// With the profile itself: Atlast's items go too.
    static func remove(profile: String) {
        for service in [service, cards] {
            delete(service: service, profile: profile)
            if !Atlast.isTestCopy, let old = atlastService[service] { delete(service: old, profile: profile) }
        }
    }

    // MARK: One keychain item per profile and kind

    private static func query(_ service: String, _ profile: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: profile]
    }

    /// Replaces the item in place, so what was saved is never gone if writing fails. An empty list is
    /// written as one: no item would bring Atlast's back.
    static func store<T: Encodable>(_ value: [T], service: String, profile: String) throws {
        let data = try JSONEncoder().encode(value)
        var status = SecItemUpdate(query(service, profile) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(service, profile)
            item[kSecAttrLabel as String] = "Shannon \(service == cards ? "cards" : "passwords") (\(profile))"
            item[kSecValueData as String] = data
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw VaultError.locked(status) }
    }

    /// Nil when nothing was ever saved; throws when something was and can't be read.
    static func read<T: Codable>(service: String, profile: String) throws -> [T]? {
        if let data = try data(service: service, profile: profile) { return try decode(data) }
        guard !Atlast.isTestCopy, let old = atlastService[service], let data = try data(service: old, profile: profile) else { return nil }
        let items: [T] = try decode(data)
        try? store(items, service: service, profile: profile)
        return items
    }

    private static func decode<T: Decodable>(_ data: Data) throws -> [T] {
        do { return try JSONDecoder().decode([T].self, from: data) } catch { throw VaultError.unreadable }
    }

    private static func data(service: String, profile: String) throws -> Data? {
        var query = query(service, profile)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw VaultError.locked(status) }
        return data
    }

    static func has(service: String, profile: String) -> Bool {
        var query = query(service, profile)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess
    }

    static func delete(service: String, profile: String) { SecItemDelete(query(service, profile) as CFDictionary) }

    /// Says why passwords couldn't be read or saved.
    @MainActor static func report(_ error: Error, _ what: String = "Passwords") {
        Task { await Dialogs.shared.tell("\(what) aren’t available", error.localizedDescription) }
    }

    /// Reads or changes the keychain away from the window. When it can't, says why: then nil.
    @discardableResult @MainActor static func away<T: Sendable>(_ work: @escaping @Sendable () throws -> T, _ what: String = "Passwords") async -> T? {
        do { return try await Task.detached(operation: work).value } catch { report(error, what); return nil }
    }

    /// Asks for Touch ID or the Mac password.
    static func verify(_ reason: String) async -> Bool {
        let context = LAContext()
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    /// "accounts.google.com" and "mail.google.com" both belong to "google.com".
    static func site(of host: String) -> String {
        let labels = host.lowercased().split(separator: ".").filter { $0 != "www" }
        guard labels.count > 2 else { return labels.joined(separator: ".") }
        // Keep three labels for country domains like example.co.uk.
        let keep = labels[labels.count - 2].count <= 3 && labels.last!.count == 2 ? 3 : 2
        return labels.suffix(keep).joined(separator: ".")
    }
}
