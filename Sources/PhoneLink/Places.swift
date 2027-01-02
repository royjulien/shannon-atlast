import Foundation

/// What the places beside the chats show: the Library, Videos, Scheduled, and your account. One page, written over.
/// Pictures and videos come apart, only when they're asked for (`Here`).
public struct Places: Codable, Equatable, Sendable {
    /// A page, design or doc a chat made. It's on claude.ai.
    public struct Thing: Codable, Equatable, Sendable, Identifiable {
        public enum Kind: String, Codable, Sendable { case design, page, doc }
        public var id: String, kind: Kind, title: String, url: URL
        /// The chat that made it, by name, and where it is if it's still open.
        public var chat: String?, open: UUID?
        /// "Shop, today".
        public var from: String
        /// What to ask its picture by; nil without one.
        public var picture: String?
        public init(id: String, kind: Kind, title: String, url: URL, chat: String? = nil, open: UUID? = nil, from: String, picture: String? = nil) {
            self.id = id; self.kind = kind; self.title = title; self.url = url; self.chat = chat; self.open = open; self.from = from; self.picture = picture
        }
    }

    public struct Video: Codable, Equatable, Sendable, Identifiable {
        /// Says nothing of where the file is. A video that changed is another one.
        public var id: String, name: String
        public var chat: String?, open: UUID?, from: String
        public var seconds: Double?
        /// What to ask its picture by.
        public var picture: String { "video-" + id }
        public init(id: String, name: String, chat: String? = nil, open: UUID? = nil, from: String, seconds: Double? = nil) {
            self.id = id; self.name = name; self.chat = chat; self.open = open; self.from = from; self.seconds = seconds
        }
    }

    public struct Schedule: Codable, Equatable, Sendable, Identifiable {
        public struct Run: Codable, Equatable, Sendable, Identifiable {
            public var id: String, at: Date?
            /// Its chat, while it's still open.
            public var open: UUID?
            public var state: ChatState
            public init(id: String, at: Date?, open: UUID?, state: ChatState) { self.id = id; self.at = at; self.open = open; self.state = state }
        }
        public var id: UUID, name: String, prompt: String
        /// "Weekdays at 8:00 AM".
        public var words: String
        public var when: When
        public var project: UUID?, ai: String
        public var next: Date?, lastRun: Date?
        public var isPaused: Bool
        /// Its runs aren't among the chats, unless one needs you.
        public var isHidden: Bool
        /// Why the last one couldn't start.
        public var problem: String?
        /// How the last one is doing.
        public var state: ChatState
        /// The latest first.
        public var runs: [Run]
        public init(id: UUID, name: String, prompt: String, words: String, when: When, project: UUID?, ai: String, next: Date?, lastRun: Date?,
                    isPaused: Bool, isHidden: Bool, problem: String? = nil, state: ChatState = .quiet, runs: [Run] = []) {
            self.id = id; self.name = name; self.prompt = prompt; self.words = words; self.when = when; self.project = project; self.ai = ai
            self.next = next; self.lastRun = lastRun; self.isPaused = isPaused; self.isHidden = isHidden; self.problem = problem; self.state = state; self.runs = runs
        }
    }

    /// A schedule's time, on the Mac's clock.
    public struct When: Codable, Hashable, Sendable {
        public enum Every: String, Codable, CaseIterable, Sendable { case hourly, daily, weekdays, weekly }
        public var every: Every, hour: Int, minute: Int
        /// 1 is Sunday.
        public var weekday: Int
        public init(_ every: Every, hour: Int, minute: Int, weekday: Int) { self.every = every; self.hour = hour; self.minute = minute; self.weekday = weekday }
        /// From the phone it could be anything.
        public var isSane: Bool { (0...23).contains(hour) && (0...59).contains(minute) && (1...7).contains(weekday) }
    }

    public struct Plugin: Codable, Equatable, Sendable, Identifiable {
        public var id: String, name: String, what: String?, isOn: Bool
        public init(id: String, name: String, what: String?, isOn: Bool) { self.id = id; self.name = name; self.what = what; self.isOn = isOn }
    }

    /// How much of a plan is used.
    public struct Limit: Codable, Equatable, Sendable, Identifiable {
        public var id: String { ai + title }
        public var ai: String, title: String, percent: Double, resetsAt: Date?
        public init(ai: String, title: String, percent: Double, resetsAt: Date?) { self.ai = ai; self.title = title; self.percent = percent; self.resetsAt = resetsAt }
    }

    /// Whose Mac it is, and the Claude account on it.
    public var person = "", account: String?, plan: String?
    public var limits: [Limit] = []
    public var things: [Thing] = [], videos: [Video] = [], schedules: [Schedule] = []
    /// Nil until they've been read.
    public var plugins: [Plugin]?
    /// Still being read for the first time.
    public var isReadingThings = false, isReadingVideos = false

    public static let mostThings = 300, mostVideos = 200, mostRuns = 20

    public init() {}
}

/// The pictures asked for, a handful at a time.
public struct Pictures: Codable, Equatable, Sendable {
    /// JPEG, by what they were asked by. Empty when there's none after all.
    public var all: [String: Data]
    public init(_ all: [String: Data]) { self.all = all }
    /// Asked for at once.
    public static let most = 16
}

/// A video, made small enough to travel, in pieces, so the chats don't wait for it.
public struct Film: Codable, Equatable, Sendable {
    public var video: String
    /// This piece of so many. None yet: the Mac is still making it.
    public var piece: Int, pieces: Int, data: Data
    /// Why it can't come.
    public var problem: String?
    public init(video: String, piece: Int = 0, pieces: Int = 0, data: Data = Data(), problem: String? = nil) {
        self.video = video; self.piece = piece; self.pieces = pieces; self.data = data; self.problem = problem
    }
    /// How big one is on the Wi-Fi. Through iCloud it goes whole.
    public static let size = 1_000_000

    public static func pieces(of data: Data, id: String, size: Int = size) -> [Film] {
        let count = max(1, (data.count + size - 1) / size)
        return (0..<count).map { i in
            let from = data.startIndex + i * size
            return Film(video: id, piece: i, pieces: count, data: data[from..<min(data.endIndex, from + size)])
        }
    }
}

/// The phone's side of a video on its way: the pieces so far, from either road.
public struct Reel: Sendable {
    public let video: String
    private var data = Data()
    /// How many it has, from the first on.
    public private(set) var has = 0
    public private(set) var pieces = 0

    public init(_ video: String) { self.video = video }

    /// The video, once it's whole. Pieces come in order; one twice, or one from the other road's cut, is left.
    public mutating func take(_ film: Film) -> Data? {
        guard film.video == video, film.pieces > 0 else { return nil }
        if film.pieces == 1 { return film.data }
        guard film.piece == has, pieces == 0 || pieces == film.pieces else { return nil }
        pieces = film.pieces
        data += film.data
        has += 1
        return has == pieces ? data : nil
    }

    public var share: Double { pieces == 0 ? 0 : Double(has) / Double(pieces) }
}
