import CommonCrypto
import Foundation
import SQLite3
import Testing
@testable import AtlastKit

/// A Chrome profile folder, read into what comes over.
@Suite struct ChromeProfileTests {
    private let key = Data((0..<16).map { UInt8($0) })
    /// Microseconds since 1601, as Chrome counts.
    private func stamp(_ seconds: Int) -> Int { (seconds + 11_644_473_600) * 1_000_000 }

    /// As Chrome encrypts: "v10", then AES in blocks of 16 from sixteen spaces. As SQL writes bytes.
    private func locked(_ text: String, with other: Data? = nil) -> String {
        let plain = Data(text.utf8), key = other ?? key
        var out = [UInt8](repeating: 0, count: plain.count + 16), length = 0
        _ = key.withUnsafeBytes { k in
            plain.withUnsafeBytes { p in
                CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding), k.baseAddress, 16,
                        [UInt8](repeating: 0x20, count: 16), p.baseAddress, plain.count, &out, out.count, &length)
            }
        }
        return "x'" + (Data("v10".utf8) + out.prefix(length)).map { String(format: "%02x", $0) }.joined() + "'"
    }

    private func write(_ name: String, in folder: URL, _ sql: String) {
        var db: OpaquePointer?
        #expect(sqlite3_open(folder.appending(path: name).path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "\(String(cString: sqlite3_errmsg(db)))")
        sqlite3_close(db)
    }

    private func profile(_ body: (ChromeProfile) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "chrome-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let logins = "CREATE TABLE logins(origin_url, signon_realm, username_value, password_value BLOB, date_last_used, blacklisted_by_user);"
        write("Login Data", in: folder, logins + """
            INSERT INTO logins VALUES('https://a.com/login', 'https://a.com/', 'me', \(locked("one")), \(stamp(1000)), 0);
            INSERT INTO logins VALUES('https://a.com/again', 'https://a.com/', 'me', \(locked("older")), \(stamp(900)), 0);
            INSERT INTO logins VALUES('https://b.com/', '', 'you', \(locked("two")), 0, 0);
            INSERT INTO logins VALUES('https://never.com/', 'https://never.com/', '', '', 0, 1);
            INSERT INTO logins VALUES('https://none.com/', 'https://none.com/', 'x', '', 0, 0);
            INSERT INTO logins VALUES('https://empty.com/', 'https://empty.com/', 'x', \(locked("")), 0, 0);
            INSERT INTO logins VALUES('https://odd.com/', 'https://odd.com/', 'x', \(locked("odd", with: Data(count: 16))), 0, 0);
            """)
        write("Login Data For Account", in: folder, logins + """
            INSERT INTO logins VALUES('https://a.com/', 'https://a.com/', 'me', \(locked("account's")), \(stamp(2000)), 0);
            INSERT INTO logins VALUES('https://c.com/', 'https://c.com/', '', \(locked("three")), \(stamp(3000)), 0);
            """)
        write("Web Data", in: folder, """
            CREATE TABLE credit_cards(name_on_card, expiration_month, expiration_year, card_number_encrypted BLOB, nickname, use_date);
            INSERT INTO credit_cards VALUES('A B', 8, 2030, \(locked("4242 4242 4242 4242")), 'blue', \(stamp(500)));
            INSERT INTO credit_cards VALUES('Short', 8, 2030, \(locked("4242")), '', 0);
            INSERT INTO credit_cards VALUES('None', 8, 2030, '', '', 0);
            CREATE TABLE autofill(name, value, count, date_last_used, date_created);
            INSERT INTO autofill VALUES('city', ' Montréal ', 3, 100, 50);
            INSERT INTO autofill VALUES('card', '4242424242424242', 1, 100, 50);
            """)
        write("Favicons", in: folder, """
            CREATE TABLE icon_mapping(page_url, icon_id);
            CREATE TABLE favicon_bitmaps(icon_id, image_data BLOB, width);
            INSERT INTO icon_mapping VALUES('https://a.com/x', 1);
            INSERT INTO favicon_bitmaps VALUES(1, x'10', 16);
            INSERT INTO favicon_bitmaps VALUES(1, x'20', 32);
            INSERT INTO favicon_bitmaps VALUES(1, x'40', 64);
            """)
        write("History", in: folder, """
            CREATE TABLE urls(url, title, last_visit_time, hidden);
            INSERT INTO urls VALUES('https://a.com/', 'A', \(stamp(10)), 0);
            INSERT INTO urls VALUES('https://b.com/', 'B', \(stamp(20)), 0);
            INSERT INTO urls VALUES('chrome://x', 'X', \(stamp(30)), 0);
            INSERT INTO urls VALUES('https://h.com/', 'H', \(stamp(40)), 1);
            """)
        write("Cookies", in: folder, """
            CREATE TABLE meta(key, value);
            INSERT INTO meta VALUES('version', '20');
            CREATE TABLE cookies(host_key, name, value, encrypted_value BLOB, path, expires_utc, is_secure, is_httponly, is_persistent, samesite, top_frame_site_key);
            INSERT INTO cookies VALUES('.a.com', 'open', 'plain', '', '/', \(stamp(9_000_000_000)), 1, 0, 1, 1, '');
            INSERT INTO cookies VALUES('.a.com', 'shut', '', \(locked("secret")), '/', \(stamp(9_000_000_000)), 0, 1, 1, 2, '');
            INSERT INTO cookies VALUES('.a.com', 'old', 'x', '', '/', \(stamp(1000)), 1, 0, 1, 1, '');
            INSERT INTO cookies VALUES('.a.com', 'apart', 'x', '', '/', 0, 1, 0, 0, 1, 'https://b.com');
            """)
        try body(ChromeProfile(id: "x", name: "x", email: "", color: 0, directory: folder))
    }

    @Test func everythingComesOver() throws {
        try profile { (profile: ChromeProfile) throws in
            let data = try ChromeImporter.read(profile, key: key)
            #expect(data.passwords == [
                SavedPassword(site: "https://a.com/", username: "me", password: "one", lastUsed: Date(timeIntervalSince1970: 1000)),
                SavedPassword(site: "https://b.com/", username: "you", password: "two", lastUsed: nil),
                SavedPassword(site: "https://c.com/", username: "", password: "three", lastUsed: Date(timeIntervalSince1970: 3000)),
            ])
            #expect(data.cards.map { [$0.name, $0.number, "\($0.month)", "\($0.year)", $0.nickname] } == [["A B", "4242424242424242", "8", "2030", "blue"]])
            #expect(data.cards.first?.lastUsed == Date(timeIntervalSince1970: 500))
            #expect(data.entries.map(\.value) == ["Montréal"])
            #expect(data.history.map(\.title) == ["B", "A"])
            #expect(data.favicons == ["a.com": Data([0x20])])
            #expect(data.cookies.map { [$0.name, $0.value] } == [["open", "plain"], ["shut", "secret"]])
        }
    }

    @Test func oneAccountAtATime() throws {
        try profile { (profile: ChromeProfile) throws in
            let read = ChromeImporter.allPasswords(in: profile.directory, key: key)
            #expect(read.passwords.count == 3)
            #expect(read.locked == 1)
            let logins = ChromeImporter.logins(in: profile.directory)
            #expect(logins.map(\.site) == ["https://a.com/", "https://a.com/", "https://b.com/", "https://empty.com/", "https://odd.com/", "https://a.com/", "https://c.com/"])
            #expect(try ChromeImporter.password(for: logins[0], in: profile.directory, key: key) == "one")
            #expect(try ChromeImporter.password(for: logins[2], in: profile.directory, key: key) == "two")
            #expect(throws: ChromeImportError.self) { try ChromeImporter.password(for: logins[4], in: profile.directory, key: key) }
            #expect(try ChromeImporter.password(for: SavedLogin(site: "https://z.com/", username: "", lastUsed: nil), in: profile.directory, key: key) == nil)
            #expect(throws: ChromeImportError.self) { try ChromeImporter.read(profile, key: Data(count: 16)) }
        }
    }
}
