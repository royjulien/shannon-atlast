import AppKit
import SwiftUI

// Which profile Claude browses as. Shannon binds each project to one; a Claude in that project opens its
// tabs there, whatever profile you happen to be looking at. Anything else takes your click.

/// The Claude behind a connection, as far as the connection tells: its process and its folder.
public struct ClaudeCaller: Hashable, Sendable {
    public let pid: Int32
    public let folder: String?
    public init(pid: Int32, folder: String?) { self.pid = pid; self.folder = folder }
}

/// What a Claude may browse as.
public struct ProfileRules: Equatable, Sendable {
    /// What the rules belong to (the project's name), for the questions to you.
    public var name: String
    /// The profile its tabs open in; nil: not chosen yet.
    public var profile: String?
    /// Others you let it use.
    public var also: [String]
    public init(name: String, profile: String? = nil, also: [String] = []) {
        self.name = name; self.profile = profile; self.also = also
    }

    func allows(_ id: String, approved: Set<String> = []) -> Bool {
        id == profile || also.contains(id) || approved.contains(id)
    }

    /// The profile for a new tab: the one Claude switched to while that's still allowed, else the bound
    /// one. Nil: you have to choose. Profiles deleted since don't count.
    func profileForNewTab(switched: String?, approved: Set<String>, known: [String]) -> String? {
        if let switched, known.contains(switched), allows(switched, approved: approved) { return switched }
        if let profile, known.contains(profile) { return profile }
        // Only one to choose from. Not when the one you chose was deleted: the one left may be another you.
        return profile == nil && known.count == 1 ? known[0] : nil
    }
}

/// Keeps the rules: Shannon, on its projects.
@MainActor
public protocol ProfileKeeper: AnyObject {
    /// Nil for a Claude it doesn't know (one running in another app).
    func profileRules(for caller: ClaudeCaller) -> ProfileRules?
    func bind(profile: String, for caller: ClaudeCaller)
    func alsoAllow(profile: String, for caller: ClaudeCaller)
    /// Its project's folder and its chat's; nil for one it doesn't know.
    func folders(of caller: ClaudeCaller) -> [String]?
    /// Whether it's in the middle of a turn; nil for one it doesn't know.
    func isWorking(_ caller: ClaudeCaller) -> Bool?
    /// The chat it runs in; nil outside Shannon.
    func chat(of caller: ClaudeCaller) -> ClaudeChat?
    /// A chat's title now; nil once it's closed.
    func title(of chat: ClaudeChat) -> String?
    /// Goes to a chat, in its window.
    func show(_ chat: ClaudeChat)
    /// Shannon's routines (routine_create): something Claude does on a schedule, on this Mac, in the
    /// project of the chat that asked. Returns what to tell Claude.
    /// The user approves each one first: it will run Claude again and again, signed in as them.
    func scheduleRoutine(name: String, prompt: String, every: String, time: String?, weekday: String?, for caller: ClaudeCaller) async -> String
    func listRoutines() -> String
    /// One paused, picked up again, deleted or rewritten (routine_change). The user approves each one too.
    func changeRoutine(_ change: RoutineChange, for caller: ClaudeCaller) async -> String
    /// Linked chats: who there is to ask, a question to one, and its answer when that took longer than a call may.
    /// `approve` asks the user, with a click on one of the choices.
    func listChats(for caller: ClaudeCaller) -> ChatReply
    func askChat(_ request: ChatRequest, for caller: ClaudeCaller, approve: @MainActor (_ question: String, _ detail: String, _ choices: [String]) async -> String) async -> ChatReply
    func waitForChat(_ name: String?, for caller: ClaudeCaller) async -> ChatReply
}

/// A question from one chat to another (chat_ask): `to` is an AI's name or a chat's.
public struct ChatRequest: Sendable {
    public let to: String, message: String
    /// What to call the new chat; and whether it's to be a new one though one of that AI is linked.
    public let name: String?, isNew: Bool
}

public struct ChatReply: Sendable {
    public let text: String, isError: Bool
    public init(text: String, isError: Bool = false) { self.text = text; self.isError = isError }
}

/// What Claude wants done to a routine: `action` is pause, resume, delete or edit; the rest is what edit changes.
public struct RoutineChange: Sendable {
    public let name: String, action: String
    public let newName: String?, prompt: String?, every: String?, time: String?, weekday: String?
}

/// One of Shannon's chats, for what the browser says about it.
public struct ClaudeChat: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let project: String?
    /// The AI in it.
    public let ai: WebAI?
    public init(id: UUID, title: String, project: String?, ai: WebAI? = nil) { self.id = id; self.title = title; self.project = project; self.ai = ai }
}

/// The chat that opened a page for you (a sign-in, a link it ran `open` on), and the way back to what
/// you were doing when it did.
@MainActor
public struct PageOpener {
    public let chat: ClaudeChat
    public let goBack: (() -> Void)?
    /// When the chat opened it.
    let at: Date
    public init(chat: ClaudeChat, goBack: (() -> Void)?) { self.init(chat: chat, goBack: goBack, at: .now) }
    init(chat: ClaudeChat, goBack: (() -> Void)?, at: Date) { self.chat = chat; self.goBack = goBack; self.at = at }
    var project: String? { chat.project }
    /// Read each time: a chat gets its title after a while.
    var title: String { AppState.shared.profileKeeper?.title(of: chat) ?? chat.title }
    func showChat() { AppState.shared.profileKeeper?.show(chat) }
}

/// A profile, for Shannon's menus.
public struct BrowserProfile: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
}

/// The rules for a Claude outside Shannon (Claude desktop, another terminal): by folder.
@MainActor
enum FolderProfiles {
    private static let key = "claude.profileByFolder"
    private static func place(_ caller: ClaudeCaller?) -> String { caller?.folder ?? "/" }

    static func rules(for caller: ClaudeCaller?) -> ProfileRules {
        let folder = place(caller)
        let saved = Atlast.defaults.dictionary(forKey: key)?[folder] as? String
        return ProfileRules(name: folder == "/" ? "Claude" : URL(fileURLWithPath: folder).lastPathComponent, profile: saved)
    }

    static func bind(_ profile: String, for caller: ClaudeCaller?) {
        var all = Atlast.defaults.dictionary(forKey: key) ?? [:]
        all[place(caller)] = profile
        Atlast.defaults.set(all, forKey: key)
    }
}

struct ProfileRefusal: Error { let message: String }

extension Session {
    private static weak var keeper: (any ProfileKeeper)? { AppState.shared.profileKeeper }

    /// Read each time: you may change a project's profile while its Claude runs.
    var rules: ProfileRules {
        caller.flatMap { Self.keeper?.profileRules(for: $0) } ?? FolderProfiles.rules(for: caller)
    }

    /// Whether Shannon keeps the rules (a project can remember more than one profile).
    private var kept: Bool { caller.flatMap { Self.keeper?.profileRules(for: $0) } != nil }

    /// Claude has finished with its tabs: its turn is over. Between two steps of a turn it isn't, though
    /// nothing runs here at that moment. Outside Shannon only the steps are known.
    var isDone: Bool {
        if state == .ended { return true }
        if question != nil || state == .working { return false }
        return !(caller.flatMap { Self.keeper?.isWorking($0) } ?? false)
    }

    /// The profile new tabs open in, if that's settled.
    var profile: Profile? {
        let profiles = AppState.shared.profiles
        let id = rules.profileForNewTab(switched: switchedProfile, approved: approvedProfiles, known: profiles.map(\.id))
        return profiles.first { $0.id == id }
    }

    /// The profile for a new tab; asks you the first time.
    func settleProfile() async throws -> Profile {
        if let profile { return profile }
        return try await choose(suggested: nil)
    }

    /// Claude asks for a profile by name. The bound one and those you allowed are fine; any other is up to you.
    func switchTo(_ wanted: Profile) async throws -> Profile {
        let rules = rules
        let bound = rules.profile.flatMap { id in AppState.shared.profiles.first { $0.id == id } }
        if rules.allows(wanted.id, approved: approvedProfiles) {
            switchedProfile = wanted.id
            return wanted
        }
        guard let bound else { return try await choose(suggested: wanted) }
        let once = "Allow for this session", always = "Always allow for “\(rules.name)”", no = "Don’t allow"
        let answer = await ask("Let \(who) use “\(wanted.name)” too?",
                               detail: "“\(rules.name)” uses “\(bound.name)”. \(who) could act as “\(wanted.name)” wherever it’s signed in.",
                               choices: kept ? [once, always, no] : [once, no], permission: true)
        switch answer {
        case once: approvedProfiles.insert(wanted.id)
        case always: if let caller { Self.keeper?.alsoAllow(profile: wanted.id, for: caller) }
        default: throw ProfileRefusal(message: "The user didn't allow the “\(wanted.name)” profile. Keep using “\(bound.name)”, and don't ask again unless they bring it up.")
        }
        switchedProfile = wanted.id
        return wanted
    }

    /// Two tabs opened at once ask once.
    private func choose(suggested: Profile?) async throws -> Profile {
        if let choosing { return try await choosing.value }
        let task = Task { @MainActor in
            var profiles = AppState.shared.profiles
            if let suggested, let i = profiles.firstIndex(where: { $0.id == suggested.id }) {
                profiles.insert(profiles.remove(at: i), at: 0)
            }
            let rules = self.rules
            let answer = await self.ask("Which browser profile should “\(rules.name)” use?",
                                        detail: (suggested.map { "\(self.who) suggests “\($0.name)”. " } ?? "")
                                            + "\(self.who)’s tabs open signed in as this profile from now on.",
                                        choices: profiles.map(\.name), profiles: profiles, permission: true)
            guard let picked = profiles.first(where: { $0.id == answer }) else {
                throw ProfileRefusal(message: "The user didn't choose a browser profile for “\(rules.name)”, so no tab was opened. Ask them which one to use.")
            }
            if let caller = self.caller, self.kept { Self.keeper?.bind(profile: picked.id, for: caller) }
            else { FolderProfiles.bind(picked.id, for: self.caller) }
            self.switchedProfile = nil
            // Another chat of the same project asking the same thing has its answer too.
            for other in AppState.shared.sessions where other !== self && other.choosing != nil {
                if let settled = other.profile, other.question?.profiles.isEmpty == false { other.answer(settled.id) }
            }
            return picked
        }
        choosing = task
        defer { choosing = nil }
        return try await task.value
    }
}

extension BrowserTab {
    /// The profile it opened in, which it keeps.
    var profile: Profile? { delegate?.profile?.home }
}

extension Browser {
    /// The profile of the page shown: Claude's, while you watch one of its tabs, else yours.
    var shownProfile: Profile { focusedClaudeTab?.profile ?? currentProfile.home }

    /// A Claude tab in a window of its own, on its profile; this window goes back to your tab.
    func openInNewWindow(claudeTab tab: BrowserTab) {
        guard let profile = tab.profile else { return }
        let target = window(showing: profile) ?? app.openProfileWindow?(profile.id)
        guard let target else { NSSound.beep(); return }
        if focusedClaudeTabID == tab.id { focusedClaudeTabID = nil }
        target.window?.makeKeyAndOrderFront(nil)
        target.focusClaudeTab(tab)
    }
}

extension AtlastHost {
    /// Who keeps each project's profile.
    public static func setProfileKeeper(_ keeper: any ProfileKeeper) { AppState.shared.profileKeeper = keeper }

    /// How a profile gets a window of its own: Shannon makes one and returns its Atlast.
    public static func onOpenProfileWindow(_ open: @escaping () -> AtlastWindow?) {
        AppState.shared.openProfileWindow = { id in
            guard let profile = AppState.shared.profiles.first(where: { $0.id == id }), let made = open() else { return nil }
            made.browser.switchProfile(profile, remember: false)
            return made.browser
        }
    }

    /// How web tabs get a window of their own, there on the screen (`fill` puts them in before it shows).
    public static func onOpenPageWindow(_ open: @escaping (_ frame: CGRect, _ fill: (AtlastWindow) -> Void) -> Void) {
        AppState.shared.openPageWindow = { frame, fill in open(frame) { fill($0.browser) } }
    }

    public static var profiles: [BrowserProfile] { AppState.shared.profiles.map { BrowserProfile(id: $0.id, name: $0.name) } }

    public static func profileName(_ id: String?) -> String? { AppState.shared.profiles.first { $0.id == id }?.name }

    public static func profileColor(_ id: String) -> UInt32? { AppState.shared.profiles.first { $0.id == id }.map { $0.color & 0xFFFFFF } }
    /// Those that have one.
    public static var profilePictures: [(id: String, picture: NSImage)] { AppState.shared.profiles.compactMap { one in one.picture.map { (one.id, $0) } } }

    /// A profile's picture, or its letter on its color; nothing if it's gone.
    @ViewBuilder public static func profileBadge(_ id: String?, size: CGFloat) -> some View {
        if let profile = AppState.shared.profiles.first(where: { $0.id == id }) { profile.badge(size) }
    }
}

extension Profile {
    func badge(_ size: CGFloat) -> ProfileAvatar { ProfileAvatar(name: name, tint: tint, picture: picture, size: size) }
}
