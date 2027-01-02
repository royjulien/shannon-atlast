import CryptoKit
import Foundation

/// A site's sign-ins, from the browser profile on your Mac to the page you open on the phone, so it's signed in there
/// too. Only for the site you go to, when you go to it, and sealed like everything else.
public struct SignedIn: Codable, Equatable, Sendable {
    /// What the phone asks for, said again with each word of its own (`Here`) until it comes.
    public struct Wanted: Codable, Equatable, Sendable {
        public var id: UUID, address: String
        /// The chat the page was opened from: its browser profile.
        public var chat: UUID?
        /// The profile the page has already: a sign-in leads from one site to another.
        public var profile: String?
        public init(id: UUID = UUID(), address: String, chat: UUID?, profile: String? = nil) {
            self.id = id; self.address = address; self.chat = chat; self.profile = profile
        }
    }

    public struct Cookie: Codable, Equatable, Sendable {
        public var name: String, value: String, domain: String, path: String
        /// Nil: until the browser closes.
        public var expires: Date?
        public var isSecure: Bool, isHTTPOnly: Bool, sameSite: String?

        public init(name: String, value: String, domain: String, path: String = "/", expires: Date? = nil, isSecure: Bool = true, isHTTPOnly: Bool = true, sameSite: String? = nil) {
            self.name = name; self.value = value; self.domain = domain; self.path = path
            self.expires = expires; self.isSecure = isSecure; self.isHTTPOnly = isHTTPOnly; self.sameSite = sameSite
        }

        public init(_ cookie: HTTPCookie) {
            self.init(name: cookie.name, value: cookie.value, domain: cookie.domain, path: cookie.path, expires: cookie.expiresDate,
                      isSecure: cookie.isSecure, isHTTPOnly: cookie.isHTTPOnly, sameSite: cookie.sameSitePolicy?.rawValue)
        }

        public var cookie: HTTPCookie? {
            var all: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .domain: domain, .path: path]
            if let expires { all[.expires] = expires }
            if isSecure { all[.secure] = "TRUE" }
            if isHTTPOnly { all[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let sameSite { all[.sameSitePolicy] = sameSite }
            return HTTPCookie(properties: all)
        }

        /// What makes two of them the same one.
        public var place: String { "\(domain.lowercased())\n\(path)\n\(name)" }
        fileprivate var print: String { SHA256.hash(data: Data(value.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() }
    }

    /// The one asked for.
    public var id: UUID
    /// The profile they're from; nil when the Mac gives none.
    public var profile: String?
    public var site: String
    public var cookies: [Cookie]

    public init(id: UUID, profile: String?, site: String, cookies: [Cookie]) { self.id = id; self.profile = profile; self.site = site; self.cookies = cookies }
    /// Written over what came: it needn't stay in your iCloud.
    public static var none: SignedIn { SignedIn(id: UUID(), profile: nil, site: "", cookies: []) }

    // MARK: Which go

    /// The site a page belongs to: "mail.shop.co.uk" is shop.co.uk's. Where people have sites under one name
    /// (github.io), each is its own.
    public static func site(of host: String) -> String {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let parts = host.split(separator: ".").map(String.init)
        guard parts.count > 2, !host.contains(":"), !parts.allSatisfy({ Int($0) != nil }) else { return host }
        if let shared = shared.first(where: { host.hasSuffix("." + $0) }) {
            return parts.suffix(shared.split(separator: ".").count + 1).joined(separator: ".")
        }
        let isDouble = parts[parts.count - 1].count == 2 && ["co", "com", "org", "net", "gov", "gouv", "gob", "edu", "ac", "or", "ne", "go", "gv", "nom", "ltd", "plc", "me", "asso"].contains(parts[parts.count - 2])
        return parts.suffix(isDouble ? 3 : 2).joined(separator: ".")
    }
    private static let shared = ["github.io", "gitlab.io", "vercel.app", "netlify.app", "pages.dev", "workers.dev", "web.app", "firebaseapp.com", "herokuapp.com", "onrender.com", "fly.dev", "myshopify.com",
                                 "blogspot.com", "cloudfront.net", "ngrok.io", "ngrok.app", "ngrok-free.app", "azurewebsites.net", "trycloudflare.com", "replit.app", "surge.sh"]

    /// Whether a cookie is the site's. Those that only say "this browser passed the check" are the Mac's own: on another
    /// one they make a site ask again.
    public static func goes(_ name: String, _ domain: String, to site: String) -> Bool {
        let domain = domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return !site.isEmpty && (domain == site || domain.hasSuffix("." + site)) && !["cf_clearance", "__cf_bm", "_cfuvid"].contains(name)
    }

    // MARK: What the phone does with them

    /// What the phone was given for one profile, by a print of each value: what a site changed on the phone since stays,
    /// unless it changed on the Mac too.
    public struct Given: Codable, Equatable, Sendable {
        private var prints: [String: String] = [:]
        public init() {}

        /// `anew`: the page asked to sign in all the same, so all of it is put back as the Mac has it.
        public mutating func take(_ new: SignedIn, over phones: [Cookie], anew: Bool = false) -> (set: [Cookie], remove: [Cookie]) {
            let its = new.cookies.filter { SignedIn.goes($0.name, $0.domain, to: new.site) }
            let here = Dictionary(phones.map { ($0.place, $0) }) { a, _ in a }, now = Set(its.map(\.place))
            let set = its.filter { cookie in anew || here[cookie.place] == nil || prints[cookie.place] != cookie.print }
            // You signed out on the Mac.
            let gone = prints.keys.filter { place in !now.contains(place) && SignedIn.goes("", String(place.prefix { $0 != "\n" }), to: new.site) }
            for place in gone { prints[place] = nil }
            for cookie in its { prints[cookie.place] = cookie.print }
            return (set, gone.compactMap { here[$0] })
        }
    }
}
