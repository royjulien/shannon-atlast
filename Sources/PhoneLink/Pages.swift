import Foundation

// What the Mac shows the phone. Each is a page, written over by the next one: the phone never needs the ones it missed.

/// How a chat is doing, as its circle says it.
public enum ChatState: String, Codable, Sendable { case quiet, background, working, done, needsYou }

/// Every chat, by profile and project, and what the Mac did with what the phone asked.
public struct ChatList: Codable, Equatable, Sendable {
    public struct Profile: Codable, Equatable, Sendable, Identifiable {
        public var id: String, name: String
        /// Its color, 0xRRGGBB, and what to ask its picture by, when it has one.
        public var color: UInt32?, picture: String?
        public init(id: String, name: String, color: UInt32? = nil, picture: String? = nil) { self.id = id; self.name = name; self.color = color; self.picture = picture }
    }

    public struct Project: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID, name: String
        /// 0xRRGGBB, on a dark page and on a light one.
        public var dark: UInt32, light: UInt32
        /// The profiles that list it.
        public var profiles: [String]
        /// Folded in the Mac's sidebar, and its schedules' runs.
        public var isFolded: Bool?, isScheduledFolded: Bool?
        public init(id: UUID, name: String, dark: UInt32, light: UInt32, profiles: [String]) {
            self.id = id; self.name = name; self.dark = dark; self.light = light; self.profiles = profiles
        }
    }

    public struct Chat: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID, title: String, ai: String
        public var profile: String, project: UUID?
        public var state: ChatState
        /// What it waits for you to answer.
        public var asks: String?
        /// Started by a schedule.
        public var scheduled: Bool
        /// The question itself, when it's short enough to answer from the list.
        public var question: Talk.Question?
        /// An earlier run of a schedule, or one of a schedule you hid: there to open, but not listed.
        public var isUnlisted: Bool?
        public var group: UUID?, isPinned: Bool?
        /// Its answer is there, and what it started still runs.
        public var runsOn: Bool?
        /// The chat it helps (linked chats): it's listed under that one, which can have those folded.
        public var helps: UUID?, foldsHelpers: Bool?
        /// What it last said, without the marks it's written with, and what it does now. Not of every chat: the ones you'd look at.
        public var said: String?, doing: String?
        /// Since when it's as it is.
        public var at: Date?
        /// What to ask the picture of what it made by.
        public var picture: String?
        public init(id: UUID, title: String, ai: String, profile: String, project: UUID?, state: ChatState, asks: String? = nil, scheduled: Bool = false) {
            self.id = id; self.title = title; self.ai = ai; self.profile = profile; self.project = project
            self.state = state; self.asks = asks; self.scheduled = scheduled
        }
    }

    public struct AI: Codable, Equatable, Sendable, Identifiable {
        public var id: String, name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    /// The Mac's own name ("Julien's MacBook Pro").
    public var mac = ""
    public var profiles: [Profile] = []
    public var projects: [Project] = []
    public var chats: [Chat] = []
    /// The AIs a chat can start with, the usual one first.
    public var ais: [AI] = []
    /// The last page of the phone's the Mac has read: it's awake.
    public var read: Int64 = 0
    /// What came of the phone's latest orders.
    public var outcomes: [Outcome] = []
    /// What this Shannon can do (`phoneLinkVersion`). The two ends are updated apart: whatever is added to a page
    /// after the first one out is optional, and a new order asks for its version.
    public var version: Int? = phoneLinkVersion
    public var look: Look?
    /// The AI new chats start with.
    public var usual: String?
    public var groups: [Group]?
    /// The runs of schedules in no project.
    public var isScheduledFolded: Bool?
    /// The Mac gives a page you open its sign-ins (`SignedIn`).
    public var givesSignIns: Bool?

    public init() {}
}

/// What the Mac did with an order.
public struct Outcome: Codable, Equatable, Sendable, Identifiable {
    /// The order's.
    public var id: UUID
    /// The chat it started, or was for.
    public var chat: UUID?
    /// Why it couldn't be done, in words to show.
    public var problem: String?
    public init(id: UUID, chat: UUID? = nil, problem: String? = nil) { self.id = id; self.chat = chat; self.problem = problem }
}

/// The chat the phone is on, its end first of all.
public struct Talk: Codable, Equatable, Sendable {
    public var chat: UUID
    public var parts: [Part] = []
    /// There's more before these.
    public var hasEarlier = false
    public var state: ChatState = .quiet
    /// "Running the tests", while it works, and since when.
    public var doing: String?
    public var since: Date?
    public var question: Question?
    /// Your messages the AI didn't take.
    public var unsent: [String] = []
    /// Your messages waiting for it to be ready.
    public var waiting: [String] = []
    /// The commands in it that were run, by their words.
    public var runs: [String: Run] = [:]
    /// Its conversation is still being read.
    public var isLoading = false
    /// The pages and videos it made, the latest first.
    public var things: [Places.Thing]?, videos: [Places.Video]?

    public init(chat: UUID) { self.chat = chat }

    public enum Run: String, Codable, Sendable { case running, worked, failed }

    /// Something in the conversation, in the order it's read.
    public struct Part: Codable, Equatable, Sendable, Identifiable {
        /// Stays the same while the chat goes on.
        public var id: String
        public var kind: Kind
        public init(id: String, _ kind: Kind) { self.id = id; self.kind = kind }
    }

    public enum Kind: Codable, Equatable, Sendable {
        /// What you wrote.
        case you(String, pictures: Int, at: Date?)
        /// The AI's words, in Markdown, with the commands in it that can run.
        case said(String, commands: [Command])
        /// What it did on the way, in one line, and each step.
        case work(String, steps: [Step])
        /// What it asked and you answered.
        case asked([Answered])
        /// The files it changed.
        case files([Changed])
        /// What its app said beside the answer.
        case note(String, isError: Bool)
        /// Something that ended in the background.
        case news(String, isTrouble: Bool)
        /// "Took 2 min", "You stopped it here."
        case end(String)
        /// What came before was summed up.
        case summedUp
    }

    public struct Command: Codable, Equatable, Sendable {
        /// The code block as it's written, and what runs.
        public var code: String, command: String
        /// It may ask for something in the terminal.
        public var asks: Bool
        public init(code: String, command: String, asks: Bool) { self.code = code; self.command = command; self.asks = asks }
    }

    public struct Step: Codable, Equatable, Sendable {
        public var words: String, failed: Bool
        public init(_ words: String, failed: Bool = false) { self.words = words; self.failed = failed }
    }

    public struct Answered: Codable, Equatable, Sendable {
        public var question: String, answer: String
        public init(question: String, answer: String) { self.question = question; self.answer = answer }
    }

    public struct Changed: Codable, Equatable, Sendable {
        public var name: String, added: Int, removed: Int
        public init(name: String, added: Int, removed: Int) { self.name = name; self.added = added; self.removed = removed }
    }

    public struct Question: Codable, Equatable, Sendable, Identifiable {
        /// This time it's asked: the same words asked again are another question.
        public var id: UUID
        public var title: String
        /// More of what it says, in words.
        public var more: String?
        /// The command, or what its box shows, as code.
        public var code: String?
        public var options: [Option]
        /// It takes your own words too.
        public var takesWords: Bool
        /// Only the Mac can answer it.
        public var onMac: Bool
        public init(id: UUID, title: String, more: String? = nil, code: String? = nil, options: [Option] = [], takesWords: Bool = false, onMac: Bool = false) {
            self.id = id; self.title = title; self.more = more; self.code = code; self.options = options
            self.takesWords = takesWords; self.onMac = onMac
        }
    }

    public struct Option: Codable, Equatable, Sendable, Identifiable {
        public var id: Int, label: String, detail: String?
        /// The yes: it's the button that matters.
        public var isMain: Bool
        public init(id: Int, label: String, detail: String? = nil, isMain: Bool = false) { self.id = id; self.label = label; self.detail = detail; self.isMain = isMain }
    }
}

/// What the phone says of itself: that you're looking, and at which chat. Written over, too.
public struct Here: Codable, Equatable, Sendable {
    /// The app is on the phone's screen.
    public var isOpen: Bool
    public var chat: UUID?
    /// How many times more of the conversation was asked for.
    public var earlier: Int
    public var phone: String
    public var at: Date
    /// The place you're in (`Place`), as text: the Mac may not know a newer one.
    public var place: String?
    /// The pictures it would like, and the video, of which it has so many pieces.
    public var pictures: [String]?, film: String?, filmHas: Int?
    /// The page it would like to see as the Mac sees it.
    public var sight: Sight.Wanted?
    /// The site it would like to be signed in to.
    public var signIns: SignedIn.Wanted?
    public var version: Int? = phoneLinkVersion
    public init(isOpen: Bool, chat: UUID? = nil, earlier: Int = 0, phone: String, at: Date = Date()) {
        self.isOpen = isOpen; self.chat = chat; self.earlier = earlier; self.phone = phone; self.at = at
    }
}

/// Where you are on the phone, beside the chats.
public enum Place: String, CaseIterable, Sendable { case chats, library, videos, design, scheduled, account, plugins }

/// Goes up when an end learns something the other should know about. 2: the Mac shows pages (`Sight`).
/// 3: it gives them its sign-ins (`SignedIn`), and says how its sidebar looks. 4: it says what each chat last said, and
/// what it tells you while you're away has the question in it (`News`).
public let phoneLinkVersion = 4
