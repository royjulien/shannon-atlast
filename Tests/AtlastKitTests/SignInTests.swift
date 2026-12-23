import Foundation
import Testing
@testable import AtlastKit

@Suite struct SignInTests {
    private func cookie(_ extra: [HTTPCookiePropertyKey: Any] = [:]) -> HTTPCookie {
        HTTPCookie(properties: [.domain: ".example.com", .path: "/", .name: "session", .value: "abc"].merging(extra) { $1 })!
    }

    @Test func sessionCookieGetsAnEndDate() throws {
        let until = Date(timeIntervalSinceNow: 86_400)
        let session = cookie([.secure: "TRUE", HTTPCookiePropertyKey("HttpOnly"): "TRUE", .sameSitePolicy: HTTPCookieStringPolicy.sameSiteLax.rawValue])
        #expect(session.expiresDate == nil)
        let lasting = try #require(session.lasting(until: until))
        #expect(abs(try #require(lasting.expiresDate).timeIntervalSince(until)) < 2)
        #expect(lasting.place == session.place && lasting.value == "abc")
        #expect(lasting.isSecure && lasting.isHTTPOnly && !lasting.isSessionOnly)
        #expect(lasting.sameSitePolicy == .sameSiteLax)
    }

    @Test func cookieWithAnEndDateIsLeftAlone() {
        #expect(cookie([.expires: Date(timeIntervalSinceNow: 60)]).lasting(until: .distantFuture) == nil)
    }

    /// One page with one cookie, laid out as WebKit writes it.
    @Test func readsACookieFile() throws {
        func little(_ n: Int) -> [UInt8] { (0 ..< 4).map { UInt8(n >> ($0 * 8) & 0xFF) } }
        func big(_ n: Int) -> [UInt8] { little(n).reversed() }
        func double(_ d: Double) -> [UInt8] { (0 ..< 8).map { UInt8(d.bitPattern >> ($0 * 8) & 0xFF) } }
        // Within the 400 days macOS lets a cookie last.
        let expires = (Date.now.timeIntervalSinceReferenceDate + 100 * 86_400).rounded()
        var strings: [UInt8] = [], offsets: [Int] = []
        for text in [".example.com", "sid", "/app", "v=1"] { offsets.append(56 + strings.count); strings += Array(text.utf8) + [0] }
        let record = little(56 + strings.count) + little(0) + little(5) + little(0) + offsets.flatMap(little)
            + little(0) + little(0) + double(expires) + double(800_000_000) + strings
        let page = big(0x100) + little(1) + little(16) + little(0) + record
        let data = Data(Array("cook".utf8) + big(1) + big(page.count) + page)
        let cookie = try #require(CookieFile.parse(data).first)
        #expect(cookie.domain == ".example.com" && cookie.name == "sid" && cookie.path == "/app" && cookie.value == "v=1")
        #expect(cookie.isSecure && cookie.isHTTPOnly)
        #expect(cookie.expiresDate == Date(timeIntervalSinceReferenceDate: expires))
        // Damaged files give what they can, and never crash.
        #expect(CookieFile.parse(data.prefix(40)).isEmpty)
        #expect(CookieFile.parse(Data("cook".utf8)).isEmpty)
        #expect(CookieFile.parse(Data()).isEmpty)
    }
}

@Suite struct PasswordTests {
    private func saved(_ site: String, _ user: String, _ password: String) -> SavedPassword {
        SavedPassword(site: site, username: user, password: password, lastUsed: nil)
    }

    @Test func mergeReplacesTheSameAccountOnly() {
        let old = [saved("https://a.com/", "me", "1"), saved("https://a.com/", "you", "2"), saved("https://b.com/", "me", "3")]
        let merged = PasswordVault.merge([saved("https://a.com/", "me", "new")], into: old)
        #expect(merged.count == 3)
        #expect(merged.first { $0.site == "https://a.com/" && $0.username == "me" }?.password == "new")
        #expect(merged.contains(old[1]) && merged.contains(old[2]))
    }

    @Test func aPasswordChangedHereIsNotPutBack() {
        func at(_ day: Double, _ user: String, _ password: String) -> SavedPassword {
            SavedPassword(site: "https://a.com/", username: user, password: password, lastUsed: Date(timeIntervalSince1970: day * 86_400))
        }
        let here = [at(20, "changed here", "new"), at(5, "changed in Chrome", "old"), at(5, "same", "1")]
        let chrome = [at(10, "changed here", "old"), at(10, "changed in Chrome", "new"), at(5, "same", "1"), at(1, "only in Chrome", "x")]
        let merged = PasswordVault.merge(PasswordVault.newer(chrome, than: here), into: here)
        #expect(Dictionary(uniqueKeysWithValues: merged.map { ($0.username, $0.password) })
            == ["changed here": "new", "changed in Chrome": "new", "same": "1", "only in Chrome": "x"])
    }

    @Test func readsAPasswordsExport() {
        let text = "Title,URL,Username,Password,Notes,OTPAuth\r\n"
            + "Example,https://login.example.com/in?x=1,me@example.com,\"a,\"\"b\",\"two\nlines\",\r\n"
            + "Bare,example.org,you,pw,,\r\n"
            + "No password,https://c.com/,you,,,\r\n"
        #expect(PasswordFile.parse(text) == [
            saved("https://login.example.com/", "me@example.com", "a,\"b"), saved("https://example.org/", "you", "pw"),
        ])
        #expect(PasswordFile.parse("some,other\nfile,here").isEmpty)
    }

    @Test func readsOtherAppsExports() {
        let bitwarden = "folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n"
            + ",,login,Shop,,,0,https://shop.example.com/admin,ana,s3cret,\n"
        #expect(PasswordFile.parse(bitwarden) == [saved("https://shop.example.com/", "ana", "s3cret")])
        let firefox = "\"url\",\"username\",\"password\",\"httpRealm\"\n\"https://a.com\",\"me\",\"pw\",\"\"\n"
        #expect(PasswordFile.parse(firefox) == [saved("https://a.com/", "me", "pw")])
    }
}
