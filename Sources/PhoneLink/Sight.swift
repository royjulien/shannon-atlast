import Foundation

/// A page your Mac opens for the phone and shows it as a picture, whole: one on claude.ai you're signed in to there, one
/// that runs on the Mac, a file a chat made. The sign-ins stay on the Mac, and what you touch goes back to it.
public enum Sight {
    /// What the phone has open, said again with each word of its own (`Here`).
    public struct Wanted: Codable, Equatable, Sendable {
        /// This time you opened it.
        public var id: UUID
        /// An address; for a file on the Mac, its path as the chat wrote it.
        public var address: String
        /// The chat it was opened from: its browser profile and its folder.
        public var chat: UUID?
        /// The room there is on the phone, in points.
        public var width: Int, height: Int
        /// As on a computer.
        public var isWide: Bool
        /// Those the Mac hasn't said it's done with.
        public var touches: [Touch]
        public init(id: UUID, address: String, chat: UUID?, width: Int, height: Int, isWide: Bool = false, touches: [Touch] = []) {
            self.id = id; self.address = address; self.chat = chat; self.width = width; self.height = height; self.isWide = isWide; self.touches = touches
        }
        /// The phone's own word for it, within what a page can be.
        public var size: (width: Double, height: Double) { (isWide ? 1180 : Double(min(max(width, 280), 1100)), Double(min(max(height, 300), 1400))) }
    }

    public struct Touch: Codable, Equatable, Sendable {
        public enum What: Codable, Equatable, Sendable { case tap(x: Double, y: Double), back, forward, reload }
        /// They count up from 1.
        public var number: Int
        /// The page it was aimed at (`State.load`): on the one after it, it would press something else.
        public var load: Int64
        public var what: What
        public init(number: Int, load: Int64, what: What) { self.number = number; self.load = load; self.what = what }
    }

    /// How the page is doing.
    public struct State: Codable, Equatable, Sendable {
        public var id: UUID
        /// Another one with every page that comes in its place, also after Shannon was opened again.
        public var load: Int64
        /// The last touch it's done with.
        public var done = 0
        public var title = "", address = ""
        public var isLoading = true, canGoBack = false, canGoForward = false
        /// Why there's nothing to see, in words.
        public var problem: String?
        /// You touched a field: only the Mac's keyboard could write in it.
        public var isInField = false
        /// Where the last touch led on the page: to a part of it, or to something that came up.
        public var place: Spot?
        /// It's a video: the phone asks for it (`Here.film`) and plays it, in place of a picture of it.
        public var film: Places.Video?
        public init(id: UUID, load: Int64) { self.id = id; self.load = load }
    }

    public struct Spot: Codable, Equatable, Sendable {
        public var touch: Int, y: Double
        public init(touch: Int, y: Double) { self.touch = touch; self.y = y }
    }

    /// The whole page, in pieces from top to bottom.
    public struct View: Codable, Equatable, Sendable {
        public struct Piece: Codable, Equatable, Sendable {
            public var height: Double, data: Data
            public init(height: Double, data: Data) { self.height = height; self.data = data }
        }
        public var id: UUID, load: Int64
        public var width: Double, pieces: [Piece]
        public init(id: UUID, load: Int64, width: Double, pieces: [Piece]) { self.id = id; self.load = load; self.width = width; self.pieces = pieces }
        /// Written over a page you closed: it takes room in your iCloud.
        public static var none: View { View(id: UUID(), load: 0, width: 0, pieces: []) }
    }

    /// The phone's end: said again until the Mac is done with them.
    public struct Touches: Equatable, Sendable {
        public private(set) var all: [Touch] = []
        private var last = 0
        /// More than this waiting means nobody is answering.
        public static let most = 12
        public init() {}

        /// False when too many wait already.
        public mutating func add(_ what: Touch.What, on load: Int64) -> Bool {
            guard all.count < Self.most else { return false }
            last += 1
            all.append(Touch(number: last, load: load, what: what))
            return true
        }
        public mutating func heard(_ done: Int) { all.removeAll { $0.number <= done } }
    }

    /// The Mac's end: each once, in order, however often it's said and by whichever road.
    public struct Hand: Equatable, Sendable {
        public private(set) var done = 0
        public init() {}

        /// The next one to do. One aimed at a page that's gone is passed over.
        public mutating func next(of touches: [Touch], on load: Int64) -> Touch? {
            for touch in touches.sorted(by: { $0.number < $1.number }) where touch.number > done {
                done = touch.number
                if touch.load == load { return touch }
            }
            return nil
        }
    }

    /// Whether only the Mac can show it: a file of its own, or what runs on it or in its network.
    public static func isOnMac(_ address: String) -> Bool {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return true }
        let host = (url.host() ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]."))
        if !host.contains("."), !host.contains(":") { return true } // "localhost", a computer's name
        if ["local", "localhost", "internal", "test", "lan"].contains(host.split(separator: ".").last.map(String.init) ?? "") || host == "::1" || host == "0.0.0.0" { return true }
        let numbers = host.split(separator: ".").compactMap { Int($0) }
        guard numbers.count == 4, host.split(separator: ".").count == 4 else { return false }
        return numbers[0] == 127 || numbers[0] == 10 || (numbers[0] == 192 && numbers[1] == 168) || (numbers[0] == 172 && (16...31).contains(numbers[1]))
    }

    /// Whether it's better seen as the Mac sees it: yours on claude.ai, where the phone may be signed in as someone
    /// else or as no one.
    public static func isBetterOnMac(_ address: String) -> Bool {
        if isOnMac(address) { return true }
        guard let host = URL(string: address)?.host()?.lowercased() else { return false }
        return host == "claude.ai" || host.hasSuffix(".claude.ai")
    }

    /// Whether you were sent to a sign-in instead of the page you opened.
    public static func isSignIn(_ url: URL, title: String = "", from first: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        func says(_ url: URL) -> Bool {
            url.path().lowercased().split(separator: "/").contains { ["login", "signin", "sign-in", "sign_in", "log-in", "sso", "authorize", "servicelogin", "oauth"].contains($0) }
        }
        let isDoor = ["accounts.", "login.", "auth.", "signin.", "sso."].contains { host.hasPrefix($0) }
        let firstHost = first.host()?.lowercased() ?? ""
        if says(first) { return false }
        // Claude's site asks at the very address you opened, and says so in the title only.
        let named = title.lowercased(), asks = ["sign in", "log in", "login", "connexion", "se connecter", "anmelden", "iniciar sesión", "accedi", "entrar"].contains { named.hasPrefix($0) }
        return (isDoor && host != firstHost) || says(url) || (asks && host == firstHost)
    }
}
