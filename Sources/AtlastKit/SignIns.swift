import Foundation
import WebKit

/// Keeps you signed in to sites.
@MainActor
enum SignIns {
    /// Before quitting. WebKit forgets cookies without an end date when the app closes, and many sites'
    /// sign-ins are made of them. Chrome keeps them when it reopens your tabs, as Atlast does: they're given
    /// 30 days, like the ones imported from Chrome. Only done at the end, when no page is changing them.
    static func keep() async {
        for profile in AppState.shared.profiles {
            let store = profile.dataStore.httpCookieStore
            for cookie in await store.allCookies() {
                if let lasting = cookie.lasting(until: .now.addingTimeInterval(30 * 86_400)) { await store.setCookie(lasting) }
            }
        }
    }

    /// Once per profile: cookies Atlast had as an app of its own that never made it here (see Moving: a
    /// profile that already had a folder in Shannon was skipped, sign-ins and all). Only missing ones are
    /// added, so signing in since is left alone.
    static func recover(_ profiles: [Profile]) async {
        guard !Atlast.isTestCopy, Bundle.main.bundleIdentifier != Moving.atlastID else { return }
        let stores = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/WebKit/\(Moving.atlastID)/WebsiteDataStore")
        for profile in profiles {
            let done = "movedIntoShannon.cookies.\(profile.id)"
            guard !Atlast.defaults.bool(forKey: done) else { continue }
            let file = stores.appending(path: "\(profile.storeID.uuidString.lowercased())/Cookies/Cookies.binarycookies")
            let old = await Task.detached { (try? Data(contentsOf: file)).map(CookieFile.parse) ?? [] }.value
            let store = profile.dataStore.httpCookieStore
            var known = Set(await profile.dataStore.cookies().map(\.place))
            var added = 0
            for cookie in old where (cookie.expiresDate ?? .distantPast) > .now && known.insert(cookie.place).inserted {
                await store.setCookie(cookie)
                added += 1
            }
            Atlast.defaults.set(true, forKey: done)
            NSLog("Atlast: brought over %d cookies for %@", added, profile.id)
            // Pages opened meanwhile loaded signed out.
            if added > 0 { for tab in profile.tabs where tab.url != nil { tab.webView.reload() } }
        }
    }
}

extension HTTPCookie {
    struct Place: Hashable { let domain, path, name: String }
    /// What makes two cookies the same one.
    var place: Place { Place(domain: domain.lowercased(), path: path, name: name) }

    /// The same cookie with an end date; nil if it has one.
    func lasting(until date: Date) -> HTTPCookie? {
        guard expiresDate == nil, var properties else { return nil }
        properties[.discard] = nil
        properties[.maximumAge] = nil
        properties[.expires] = date
        if isHTTPOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        return HTTPCookie(properties: properties)
    }
}

/// Reads the file WebKit keeps a store's cookies in (Cookies.binarycookies): pages of records, each with
/// its flags, dates, and where its strings start.
enum CookieFile {
    static func parse(_ data: Data) -> [HTTPCookie] {
        let bytes = [UInt8](data)
        func big(_ at: Int) -> Int? {
            at >= 0 && at + 4 <= bytes.count ? bytes[at ..< at + 4].reduce(0) { $0 << 8 | Int($1) } : nil
        }
        func little(_ at: Int) -> Int? {
            at >= 0 && at + 4 <= bytes.count ? bytes[at ..< at + 4].reversed().reduce(0) { $0 << 8 | Int($1) } : nil
        }
        func date(_ at: Int) -> Date? {
            guard at >= 0, at + 8 <= bytes.count else { return nil }
            let bits = bytes[at ..< at + 8].reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            let seconds = Double(bitPattern: bits)
            return seconds > 0 ? Date(timeIntervalSinceReferenceDate: seconds) : nil
        }
        guard bytes.starts(with: Array("cook".utf8)), let pages = big(4), pages <= bytes.count / 4 else { return [] }
        var cookies: [HTTPCookie] = []
        var page = 8 + 4 * pages
        for index in 0 ..< pages {
            guard let size = big(8 + 4 * index), let count = little(page + 4), count <= size / 4 else { break }
            for entry in 0 ..< count {
                guard let offset = little(page + 8 + 4 * entry) else { break }
                let record = page + offset
                guard let length = little(record), let flags = little(record + 8) else { break }
                let end = min(record + length, bytes.count)
                func string(_ field: Int) -> String? {
                    guard let offset = little(record + field), offset > 0, record + offset < end,
                          let stop = bytes[(record + offset) ..< end].firstIndex(of: 0) else { return nil }
                    return String(decoding: bytes[(record + offset) ..< stop], as: UTF8.self)
                }
                guard let domain = string(16), let name = string(20), let path = string(24), let value = string(28) else { continue }
                var properties: [HTTPCookiePropertyKey: Any] = [.domain: domain, .name: name, .path: path, .value: value]
                properties[.expires] = date(record + 40)
                if flags & 1 != 0 { properties[.secure] = "TRUE" }
                if flags & 4 != 0 { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
                if let cookie = HTTPCookie(properties: properties) { cookies.append(cookie) }
            }
            page += size
        }
        return cookies
    }
}

extension WKWebsiteDataStore {
    /// All of them. One no page has used since the app opened says it has none, until its records are read.
    func cookies() async -> [HTTPCookie] {
        _ = await dataRecords(ofTypes: [WKWebsiteDataTypeCookies])
        return await httpCookieStore.allCookies()
    }
}
