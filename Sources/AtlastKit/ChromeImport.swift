import SwiftUI
import SQLite3
import CommonCrypto
import Security

/// A Chrome profile found on this Mac.
struct ChromeProfile: Identifiable, Hashable, Sendable {
    /// Chrome's folder name, e.g. "Default" or "Profile 4".
    let id: String
    let name: String
    let email: String
    /// Chrome's highlight colour (ARGB).
    let color: UInt32
    let directory: URL

    var picture: URL? {
        let file = directory.appending(path: "Google Profile Picture.png")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Google/Chrome")

    /// Whether Chrome is on this Mac: asked while drawing, so its profiles aren't read for it.
    static var isHere: Bool {
        #if DEBUG
        if ChromeStandIn.on { return true }
        #endif
        return FileManager.default.fileExists(atPath: root.appending(path: "Local State").path)
    }

    /// Every profile listed in Chrome's Local State, sorted by name.
    static func all() -> [ChromeProfile] {
        #if DEBUG
        if ChromeStandIn.on { return ChromeStandIn.profiles }
        #endif
        guard let data = try? Data(contentsOf: root.appending(path: "Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cache = (json["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]] else { return [] }
        return cache.compactMap { folder, info in
            let directory = root.appending(path: folder)
            guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
            func argb(_ key: String) -> UInt32? { (info[key] as? NSNumber).map { UInt32(bitPattern: $0.int32Value) } }
            // Chrome's default highlight is a neutral grey; its colour seed is more telling then.
            var color = argb("profile_highlight_color") ?? 0xFF8E8E93
            if color.isGrey, let seed = argb("profile_color_seed") { color = seed.darkened }
            // Unnamed Chrome profiles are "Person 1", "Person 2"…; the Google account's name says more.
            var name = info["name"] as? String ?? folder
            if (info["is_using_default_name"] as? Bool) == true {
                if let gaia = info["gaia_name"] as? String, !gaia.isEmpty { name = gaia }
                else if let email = info["user_name"] as? String, !email.isEmpty { name = email }
            }
            return ChromeProfile(id: folder, name: name,
                                 email: info["user_name"] as? String ?? "", color: color, directory: directory)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

private extension UInt32 {
    /// Chrome's colour seeds are pale; darken them so white text reads on them.
    var darkened: UInt32 {
        let channel = { (shift: UInt32) in UInt32(Double((self >> shift) & 0xFF) * 0.62) << shift }
        return 0xFF00_0000 | channel(16) | channel(8) | channel(0)
    }

    var isGrey: Bool {
        let r = Int((self >> 16) & 0xFF), g = Int((self >> 8) & 0xFF), b = Int(self & 0xFF)
        return Swift.max(r, g, b) - Swift.min(r, g, b) < 12
    }
}

struct CookieRecord: Sendable {
    let domain, name, value, path: String
    let expires: Date?
    let secure, httpOnly: Bool
    /// Chrome's samesite column: -1 unspecified, 0 none, 1 lax, 2 strict.
    let sameSite: Int

    var cookie: HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .domain: domain, .name: name, .value: value, .path: path.isEmpty ? "/" : path,
        ]
        if let expires { properties[.expires] = expires }
        if secure { properties[.secure] = "TRUE" }
        if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        switch sameSite {
        case 1: properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteLax.rawValue
        case 2: properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteStrict.rawValue
        default: break
        }
        return HTTPCookie(properties: properties)
    }
}

struct ImportedTab: Sendable {
    let url: URL
    let title: String
}

/// Everything read from one Chrome profile.
struct ChromeData: Sendable {
    var cookies: [CookieRecord] = []
    var passwords: [SavedPassword] = []
    /// Cards saved on this Mac. Cards kept in the Google account only have their last four digits here,
    /// so they can't be filled and aren't brought over.
    var cards: [SavedCard] = []
    /// What you typed in forms (Chrome's autocomplete entries).
    var entries: [FormEntry] = []
    var history: [Visit] = []
    var bookmarks: [Bookmark] = []
    var tabs: [ImportedTab] = []
    /// localStorage by origin: where many sites keep their sign-in.
    var storage: [String: [String: String]] = [:]
    /// The icon of each site, by host, as PNG.
    var favicons: [String: Data] = [:]
}

enum ChromeImportError: LocalizedError {
    case keychain(OSStatus)
    case wrongKey

    var errorDescription: String? {
        switch self {
        case .keychain(errSecUserCanceled), .keychain(errSecAuthFailed):
            "Shannon needs your permission to read Chrome’s key. Try again and choose Allow."
        case .keychain(errSecItemNotFound):
            "Chrome's key isn't in your keychain. Open Chrome once, then try again."
        case .wrongKey:
            "Chrome's key didn't unlock this profile's sign-ins and passwords, so nothing was brought over."
        case .keychain(let status):
            "Couldn't read Chrome's key from the keychain (\(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"))."
        }
    }
}

/// Reads a Chrome profile's logins, passwords, history, bookmarks and open tabs.
/// Chrome can stay open: its databases are copied before they're read.
enum ChromeImporter {
    /// The AES key Chrome encrypts cookies and passwords with. Reading it makes macOS ask the user.
    /// Brave, Edge, Arc and the other Chrome-based browsers keep theirs under their own name.
    static func safeStorageKey(service: String = "Chrome Safe Storage") throws -> Data {
        #if DEBUG
        if ChromeStandIn.on { return Data(count: kCCKeySizeAES128) }
        #endif
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let password = item as? Data else { throw ChromeImportError.keychain(status) }
        var key = Data(count: kCCKeySizeAES128)
        let salt = Array("saltysalt".utf8)
        let result = key.withUnsafeMutableBytes { keyBytes in
            password.withUnsafeBytes { passwordBytes in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                     passwordBytes.baseAddress?.assumingMemoryBound(to: CChar.self), password.count,
                                     salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1003,
                                     keyBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), kCCKeySizeAES128)
            }
        }
        guard result == kCCSuccess else { throw ChromeImportError.keychain(errSecDecode) }
        return key
    }

    static func read(_ profile: ChromeProfile, key: Data) throws -> ChromeData {
        #if DEBUG
        if ChromeStandIn.on { return ChromeStandIn.data(profile) }
        #endif
        var data = ChromeData()
        var tally = Tally()
        data.cookies = cookies(in: profile.directory, key: key, tally: &tally)
        data.passwords = passwords(in: profile.directory, key: key, tally: &tally)
        data.cards = cards(in: profile.directory, key: key, tally: &tally)
        data.entries = FormEntries.fromChrome(profile.directory)
        // A wrong key still "decrypts" a few values by chance; most fail, though.
        if tally.tried > 0 && tally.failed * 2 > tally.tried { throw ChromeImportError.wrongKey }
        data.history = history(in: profile.directory)
        data.bookmarks = bookmarks(in: profile.directory)
        data.tabs = SessionFile.openTabs(in: profile.directory)
        data.storage = ChromeLocalStorage.read(profile: profile.directory)
        data.favicons = favicons(in: profile.directory)
        return data
    }

    /// Counts encrypted values, to notice a wrong key.
    struct Tally {
        var tried = 0
        var failed = 0

        mutating func count<T>(_ value: T?) -> T? {
            tried += 1
            if value == nil { failed += 1 }
            return value
        }
    }

    // MARK: Data

    private static func cookies(in directory: URL, key: Data, tally: inout Tally) -> [CookieRecord] {
        let file = [directory.appending(path: "Network/Cookies"), directory.appending(path: "Cookies")]
            .first { FileManager.default.fileExists(atPath: $0.path) }
        guard let file, let db = SQLiteCopy(file) else { return [] }
        // Since database version 24 each decrypted value starts with a SHA-256 of its domain.
        let hashed = (db.rows("SELECT value FROM meta WHERE key = 'version'") { Int($0.text(0)) }.first ?? 0) >= 24
        let now = Date.now
        return db.rows("""
            SELECT host_key, name, value, encrypted_value, path, expires_utc, is_secure, is_httponly,
                   is_persistent, samesite, top_frame_site_key FROM cookies
            """) { row in
            // Partitioned (CHIPS) cookies can't be set in WebKit without their partition.
            guard row.text(10).isEmpty else { return nil }
            let persistent = row.int(8) != 0
            // Cookies that only last the session are kept by Chrome across restarts when it reopens your
            // tabs, and some sign-ins are made of them; here they last 30 days so a restart doesn't sign you out.
            let expires = persistent ? chromeDate(row.int(5)) : now.addingTimeInterval(30 * 86_400)
            if let expires, expires < now { return nil }
            var value = row.text(2)
            if value.isEmpty {
                guard let decrypted = tally.count(decrypt(row.blob(3), key: key, domain: hashed ? row.text(0) : nil))
                else { return nil }
                value = decrypted
            }
            return CookieRecord(domain: row.text(0), name: row.text(1), value: value, path: row.text(4),
                                expires: expires, secure: row.int(6) != 0, httpOnly: row.int(7) != 0,
                                sameSite: Int(row.int(9)))
        }
    }

    /// The best icon Chrome has for each site: the smallest bitmap at least 32 pixels wide, else the largest.
    private static func favicons(in directory: URL) -> [String: Data] {
        guard let db = SQLiteCopy(directory.appending(path: "Favicons")) else { return [:] }
        let rows = db.rows("""
            SELECT m.page_url, b.image_data, b.width FROM icon_mapping m
            JOIN favicon_bitmaps b ON b.icon_id = m.icon_id WHERE length(b.image_data) > 0
            """) { row -> (host: String, png: Data, width: Int)? in
            guard let host = URL(string: row.text(0))?.host() else { return nil }
            return (host, row.blob(1), Int(row.int(2)))
        }
        var best: [String: (png: Data, width: Int)] = [:]
        for row in rows {
            let score = { (width: Int) in width >= 32 ? 1000 - width : width }
            if let current = best[row.host], score(current.width) >= score(row.width) { continue }
            best[row.host] = (row.png, row.width)
        }
        return best.mapValues(\.png)
    }

    private static func passwords(in directory: URL, key: Data, tally: inout Tally) -> [SavedPassword] {
        var seen = Set<String>()
        var result: [SavedPassword] = []
        // "Login Data For Account" holds the passwords saved to the Google account.
        for name in ["Login Data", "Login Data For Account"] {
            guard let db = SQLiteCopy(directory.appending(path: name)) else { continue }
            let rows = db.rows("""
                SELECT origin_url, signon_realm, username_value, password_value, date_last_used
                FROM logins WHERE blacklisted_by_user = 0
                """) { row in
                (site: row.text(1).isEmpty ? row.text(0) : row.text(1), username: row.text(2),
                 encrypted: row.blob(3), lastUsed: row.int(4))
            }
            for row in rows {
                guard row.encrypted.count > 3, let password = tally.count(decrypt(row.encrypted, key: key, domain: nil)),
                      !password.isEmpty,
                      seen.insert("\(row.site)\u{0}\(row.username)").inserted else { continue }
                result.append(SavedPassword(site: row.site, username: row.username, password: password,
                                            lastUsed: chromeDate(row.lastUsed)))
            }
        }
        return result
    }

    private static let passwordFiles = ["Login Data", "Login Data For Account"]

    /// Every password in a profile folder of Chrome or a browser built like it, and how many wouldn't unlock.
    static func allPasswords(in directory: URL, key: Data) -> (passwords: [SavedPassword], locked: Int) {
        var tally = Tally()
        let found = passwords(in: directory, key: key, tally: &tally)
        return (found, tally.failed)
    }

    /// When Chrome last wrote its passwords.
    static func passwordsChanged(in directory: URL) -> Date {
        passwordFiles.compactMap {
            (try? FileManager.default.attributesOfItem(atPath: directory.appending(path: $0).path))?[.modificationDate] as? Date
        }.max() ?? .distantPast
    }

    /// The accounts Chrome has passwords for, which needs no key.
    static func logins(in directory: URL) -> [SavedLogin] {
        passwordFiles.flatMap { name in
            SQLiteCopy(directory.appending(path: name))?.rows("""
                SELECT origin_url, signon_realm, username_value, date_last_used FROM logins
                WHERE blacklisted_by_user = 0 AND length(password_value) > 3
                """) { row in
                SavedLogin(site: row.text(1).isEmpty ? row.text(0) : row.text(1), username: row.text(2), lastUsed: chromeDate(row.int(3)))
            } ?? []
        }
    }

    /// One account's password.
    static func password(for login: SavedLogin, in directory: URL, key: Data) throws -> String? {
        for name in passwordFiles {
            guard let db = SQLiteCopy(directory.appending(path: name)) else { continue }
            let found = db.rows("""
                SELECT origin_url, signon_realm, username_value, password_value, date_last_used FROM logins
                WHERE blacklisted_by_user = 0 AND length(password_value) > 3
                """) { row in
                let site = row.text(1).isEmpty ? row.text(0) : row.text(1)
                return site == login.site && row.text(2) == login.username ? (row.blob(3), row.int(4)) : nil
            }.max { $0.1 < $1.1 }
            guard let found else { continue }
            guard let password = decrypt(found.0, key: key, domain: nil) else { throw ChromeImportError.wrongKey }
            return password
        }
        return nil
    }

    private static func cards(in directory: URL, key: Data, tally: inout Tally) -> [SavedCard] {
        guard let db = SQLiteCopy(directory.appending(path: "Web Data")) else { return [] }
        let rows = db.rows("""
            SELECT name_on_card, expiration_month, expiration_year, card_number_encrypted, nickname, use_date
            FROM credit_cards
            """) { row in
            (name: row.text(0), month: Int(row.int(1)), year: Int(row.int(2)), encrypted: row.blob(3),
             nickname: row.text(4), used: row.int(5))
        }
        return rows.compactMap { row in
            guard row.encrypted.count > 3,
                  let number = tally.count(decrypt(row.encrypted, key: key, domain: nil))?.filter(\.isNumber),
                  number.count >= 12 else { return nil }
            return SavedCard(name: row.name, number: number, month: row.month, year: row.year,
                             nickname: row.nickname, lastUsed: chromeDate(row.used))
        }
    }

    private static func history(in directory: URL) -> [Visit] {
        guard let db = SQLiteCopy(directory.appending(path: "History")) else { return [] }
        return db.rows("""
            SELECT url, title, last_visit_time FROM urls WHERE hidden = 0
            ORDER BY last_visit_time DESC LIMIT \(HistoryStore.limit)
            """) { row in
            let url = row.text(0)
            guard url.hasPrefix("http"), let date = chromeDate(row.int(2)) else { return nil }
            return Visit(url: url, title: row.text(1), date: date)
        }
    }

    private static func bookmarks(in directory: URL) -> [Bookmark] {
        guard let data = try? Data(contentsOf: directory.appending(path: "Bookmarks")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = json["roots"] as? [String: Any] else { return [] }
        func node(_ dict: [String: Any]) -> Bookmark? {
            let title = dict["name"] as? String ?? ""
            if dict["type"] as? String == "url" {
                guard let url = dict["url"] as? String, url.hasPrefix("http") || url.hasPrefix("file") else { return nil }
                return Bookmark(title: title, url: url)
            }
            let children = (dict["children"] as? [[String: Any]] ?? []).compactMap(node)
            return children.isEmpty ? nil : Bookmark(title: title, children: children)
        }
        return [("bookmark_bar", "Bookmarks Bar"), ("other", "Other Bookmarks"), ("synced", "Mobile Bookmarks")]
            .compactMap { key, title in
                guard let root = roots[key] as? [String: Any], var folder = node(root) else { return nil }
                folder.title = title
                return folder
            }
    }

    // MARK: Helpers

    /// Chrome stores times as microseconds since 1601.
    private static func chromeDate(_ value: Int64) -> Date? {
        value > 0 ? Date(timeIntervalSince1970: Double(value) / 1_000_000 - 11_644_473_600) : nil
    }

    /// Decrypts a "v10" value: AES-128-CBC with an IV of 16 spaces. Newer cookies start with the
    /// SHA-256 of their domain, which proves the key was right.
    private static func decrypt(_ blob: Data, key: Data, domain: String?) -> String? {
        guard blob.count > 3, blob.prefix(3).elementsEqual("v10".utf8) else { return nil }
        let cipher = Data(blob.dropFirst(3))
        let iv = [UInt8](repeating: 0x20, count: kCCBlockSizeAES128)
        var plain = Data(count: cipher.count + kCCBlockSizeAES128)
        var length = 0
        let capacity = plain.count
        let status = plain.withUnsafeMutableBytes { out in
            cipher.withUnsafeBytes { input in
                key.withUnsafeBytes { keyBytes in
                    CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, key.count, iv, input.baseAddress, cipher.count,
                            out.baseAddress, capacity, &length)
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        var bytes = Data(plain.prefix(length))
        if let domain {
            var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
            let host = Array(domain.utf8)
            CC_SHA256(host, CC_LONG(host.count), &hash)
            guard bytes.count >= hash.count, bytes.prefix(hash.count).elementsEqual(hash) else { return nil }
            bytes = Data(bytes.dropFirst(hash.count))
        }
        return String(data: bytes, encoding: .utf8)
    }
}

/// A private copy of one of Chrome's SQLite databases (Chrome keeps the originals locked while it runs).
final class SQLiteCopy {
    struct Row {
        let statement: OpaquePointer
        func text(_ column: Int32) -> String {
            sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
        }
        func int(_ column: Int32) -> Int64 { sqlite3_column_int64(statement, column) }
        func blob(_ column: Int32) -> Data {
            guard let bytes = sqlite3_column_blob(statement, column) else { return Data() }
            return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
        }
    }

    private var db: OpaquePointer?
    private let folder: URL

    init?(_ file: URL) {
        let manager = FileManager.default
        guard manager.fileExists(atPath: file.path) else { return nil }
        folder = manager.temporaryDirectory.appending(path: "atlast-import-\(UUID().uuidString)")
        let copy = folder.appending(path: file.lastPathComponent)
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try manager.copyItem(at: file, to: copy)
            // Bring along an unfinished journal so SQLite can roll it back.
            for suffix in ["-journal", "-wal"] {
                let side = file.deletingLastPathComponent().appending(path: file.lastPathComponent + suffix)
                if manager.fileExists(atPath: side.path) {
                    try? manager.copyItem(at: side, to: folder.appending(path: copy.lastPathComponent + suffix))
                }
            }
        } catch {
            try? manager.removeItem(at: folder)
            return nil
        }
        guard sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close(db)
            try? manager.removeItem(at: folder)
            return nil
        }
    }

    deinit {
        sqlite3_close(db)
        try? FileManager.default.removeItem(at: folder)
    }

    func rows<T>(_ sql: String, _ transform: (Row) -> T?) -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [T] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let value = transform(Row(statement: statement)) { result.append(value) }
        }
        return result
    }
}

/// Reads the tabs that are open in Chrome from its newest session file (the "SNSS" format).
private enum SessionFile {
    // Command ids from Chrome's session_service_commands.cc.
    private static let setTabWindow: UInt8 = 0, setTabIndex: UInt8 = 2, updateNavigation: UInt8 = 6
    private static let setSelectedNavigation: UInt8 = 7, tabClosed: UInt8 = 16, windowClosed: UInt8 = 17

    static func openTabs(in directory: URL) -> [ImportedTab] {
        let folder = directory.appending(path: "Sessions")
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
              let newest = names.filter({ $0.hasPrefix("Session_") }).max(),
              let data = try? Data(contentsOf: folder.appending(path: newest)),
              data.count > 8, data.prefix(4).elementsEqual("SNSS".utf8) else { return [] }
        let bytes = [UInt8](data)

        var navigations: [Int32: [Int32: ImportedTab]] = [:]
        var window: [Int32: Int32] = [:], index: [Int32: Int32] = [:], selected: [Int32: Int32] = [:]
        var closedTabs = Set<Int32>(), closedWindows = Set<Int32>()
        var windowOrder: [Int32] = []

        var offset = 8
        while offset + 2 <= bytes.count {
            let size = Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
            offset += 2
            guard size > 0, offset + size <= bytes.count else { break }
            let id = bytes[offset]
            let payload = Reader(bytes: bytes, offset: offset + 1, end: offset + size)
            offset += size
            switch id {
            case setTabWindow:
                if let windowID = payload.int32(at: 0), let tab = payload.int32(at: 4) {
                    window[tab] = windowID
                    if !windowOrder.contains(windowID) { windowOrder.append(windowID) }
                }
            case setTabIndex:
                if let tab = payload.int32(at: 0), let value = payload.int32(at: 4) { index[tab] = value }
            case setSelectedNavigation:
                if let tab = payload.int32(at: 0), let value = payload.int32(at: 4) { selected[tab] = value }
            case tabClosed:
                if let tab = payload.int32(at: 0) { closedTabs.insert(tab) }
            case windowClosed:
                if let windowID = payload.int32(at: 0) { closedWindows.insert(windowID) }
            case updateNavigation:
                // A pickle: payload size, tab id, navigation index, URL string, UTF-16 title…
                guard let tab = payload.int32(at: 4), let position = payload.int32(at: 8),
                      let (url, next) = payload.string(at: 12), let link = URL(string: url),
                      ["http", "https", "file"].contains(link.scheme ?? "") else { continue }
                let title = payload.string16(at: next) ?? ""
                navigations[tab, default: [:]][position] = ImportedTab(url: link, title: title)
            default:
                continue
            }
        }

        let open = navigations.keys.filter { tab in
            !closedTabs.contains(tab) && !(window[tab].map(closedWindows.contains) ?? false)
        }
        return open.sorted { a, b in
            let wa = windowOrder.firstIndex(of: window[a] ?? 0) ?? 0, wb = windowOrder.firstIndex(of: window[b] ?? 0) ?? 0
            return wa != wb ? wa < wb : (index[a] ?? 0) < (index[b] ?? 0)
        }
        .compactMap { tab in
            guard let entries = navigations[tab] else { return nil }
            return selected[tab].flatMap { entries[$0] } ?? entries.max { $0.key < $1.key }?.value
        }
    }

    private struct Reader {
        let bytes: [UInt8]
        let offset: Int
        let end: Int

        func int32(at position: Int) -> Int32? {
            let start = offset + position
            guard position >= 0, start + 4 <= end else { return nil }
            return Int32(bitPattern: UInt32(bytes[start]) | UInt32(bytes[start + 1]) << 8
                         | UInt32(bytes[start + 2]) << 16 | UInt32(bytes[start + 3]) << 24)
        }

        /// A length-prefixed UTF-8 string, padded to 4 bytes; returns it and the position after it.
        func string(at position: Int) -> (String, Int)? {
            guard let length = int32(at: position), length >= 0 else { return nil }
            let start = offset + position + 4, count = Int(length)
            guard start + count <= end else { return nil }
            let text = String(decoding: bytes[start ..< start + count], as: UTF8.self)
            return (text, position + 4 + (count + 3) & ~3)
        }

        /// A length-prefixed UTF-16 string (length in code units).
        func string16(at position: Int) -> String? {
            guard let length = int32(at: position), length >= 0 else { return nil }
            let start = offset + position + 4, count = Int(length) * 2
            guard start + count <= end else { return nil }
            let units = stride(from: start, to: start + count, by: 2).map { UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8 }
            return String(decoding: units, as: UTF16.self)
        }
    }
}

/// Chrome's profiles as you know them there, for the first steps: read once, not each time the window redraws.
public struct ChromeFaces: View {
    private let profiles: [ChromeProfile]
    private let pictures: [String: NSImage]
    let size: CGFloat

    @MainActor public init(size: CGFloat = 22) {
        self.size = size
        (profiles, pictures) = Self.read
    }

    @MainActor private static let read: ([ChromeProfile], [String: NSImage]) = {
        let all = ChromeProfile.all()
        return (all, Dictionary(uniqueKeysWithValues: all.compactMap { p in p.picture.flatMap(NSImage.init(contentsOf:)).map { (p.id, $0) } }))
    }()

    /// "Work, Home and Shop", or how many when that's long.
    @MainActor public static var names: String {
        let names = read.0.map(\.name)
        return names.count == 1 ? "1 profile" : names.count <= 3 ? names.formatted(.list(type: .and)) : "\(names.count) profiles"
    }

    public var body: some View {
        HStack(spacing: -size * 0.28) {
            ForEach(profiles.prefix(4)) { p in
                ProfileAvatar(name: p.name, tint: Color(argb: p.color), picture: pictures[p.id], size: size)
                    .overlay(Circle().strokeBorder(.look(Look.raised), lineWidth: 1.5).padding(-1.5))
            }
        }
        .accessibilityHidden(true)
    }
}
