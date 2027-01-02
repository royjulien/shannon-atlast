import Foundation

/// What a window shows: the chat, a web page, or both (side by side, or stacked as two cards), and where its
/// commands go. Kept apart
/// from the views so its rules can be checked: every command shows its effect, and a window too narrow for
/// two never tries to show two. (specs/Window.tla says the same, checked over every order of events.)
/// A place from the sidebar (Library, Videos, Design, Scheduled, Plugins) can cover all of it; the chat and the
/// page stay as they were underneath, and anything that shows one of them leaves the place.
public struct WindowStage: Equatable, Sendable, Codable {
    /// `stack`: both as two cards, the one you're using on top at nearly the window's width, the other peeking
    /// out at its edge; the pointer resting on that edge brings it up.
    public enum View: String, CaseIterable, Sendable, Codable {
        case chat, both, stack, web
        /// Shows the chat and the page.
        public var isPair: Bool { self == .both || self == .stack }
    }
    /// The sidebar's own pages.
    public enum Place: String, CaseIterable, Sendable, Codable { case library, videos, design, scheduled, plugins }
    /// The half you used last: where ⌘W, ⌘1…9 and zoom go while both show.
    public enum Side: String, Sendable, Codable { case chat, page }

    /// Side by side needs this much window.
    public static let roomForTwo: Double = 1000

    /// What you picked. A window that got too narrow keeps it, for when there's room again.
    public private(set) var wanted: View
    public private(set) var side: Side
    public private(set) var narrow: Bool
    /// The sidebar page covering the window, if one is.
    public private(set) var place: Place?
    /// The view shown before the one now, for ⌘\ to go back to, as ⌘Tab goes back to the app before.
    public private(set) var previous: View?
    /// The way to show both you picked last; a page opened from the chat comes up that way.
    private var pairPicked: View?
    public var pair: View { pairPicked ?? .both }

    public init(_ view: View = .chat, narrow: Bool = false) {
        wanted = view
        side = view == .web ? .page : .chat
        self.narrow = narrow
    }

    /// What shows.
    public var view: View { wanted == .both && narrow ? (side == .page ? .web : .chat) : wanted }
    public var showsPage: Bool { view != .chat }
    public var showsChat: Bool { view != .web }
    /// Commands that exist for both, like ⌘W, go to the page.
    public var onPage: Bool { view == .web || (view.isPair && side == .page) }
    /// The chat can be seen: not behind the page, nor under a place.
    public var chatOnScreen: Bool { showsChat && place == nil }
    /// The chat is the half you're using, and it's on screen: it may take the keyboard.
    public var chatInUse: Bool { place == nil && !onPage }
    /// The views there's room for.
    /// Stacked fits any window: each card takes nearly all of it.
    public var offered: [View] { narrow ? [.chat, .stack, .web] : [.chat, .both, .stack, .web] }

    // MARK: What you do

    public mutating func resize(width: Double) { narrow = width < Self.roomForTwo }

    /// A place in the sidebar.
    public mutating func go(to place: Place) { self.place = place }
    /// Back to the chat or the page that was under it.
    public mutating func leavePlace() { place = nil }

    /// The switch in the toolbar, and ⌃⌘1, ⌃⌘2, ⌃⌘3.
    public mutating func pick(_ view: View) {
        guard offered.contains(view) else { return }
        noting {
            $0.place = nil
            $0.wanted = view
            if view.isPair { $0.pairPicked = view }
            if view == .chat { $0.side = .chat }
            if view == .web { $0.side = .page }
        }
    }

    /// ⌘\: back to the view you were in before, as ⌘Tab goes back to the app before: chat and web, back and
    /// forth. Before there's one, the chat goes to the page and anything else to the chat. In a place, back
    /// to the view under it.
    public mutating func flip() {
        guard place == nil else { place = nil; return }
        if let before = previous, before != view, offered.contains(before) { return pick(before) }
        pick(view == .chat ? .web : .chat)
    }

    /// Remembers the view shown before a change that shows another.
    private mutating func noting(_ change: (inout WindowStage) -> Void) {
        let was = view
        change(&self)
        if view != was { previous = was }
    }

    /// You clicked or typed in one half.
    public mutating func use(_ side: Side) {
        guard view.isPair, place == nil else { return }
        self.side = side
    }

    /// A page to show: beside the chat if you were in it, as it is if a page already shows.
    public mutating func openPage() {
        noting {
            $0.place = nil
            $0.side = .page
            if $0.wanted == .chat { $0.wanted = $0.pair }
        }
    }

    /// A chat to show, picked in the sidebar: stays beside the page, or takes the page's place.
    public mutating func openChat() {
        noting {
            $0.place = nil
            $0.side = .chat
            if $0.wanted == .web { $0.wanted = .chat }
        }
    }

    /// A new chat: beside the page you're on.
    public mutating func newChat() {
        noting {
            $0.place = nil
            $0.side = .chat
            if $0.wanted == .web { $0.wanted = $0.pair }
        }
    }

    /// ⌘J: the chat away from beside the page, and back there. In the chat alone, where the command is off, nothing.
    public mutating func toggleChat() {
        guard place == nil, showsPage else { return }
        noting {
            // Too narrow for two halves, the chat comes up as a card over the page.
            ($0.wanted, $0.side) = $0.showsChat ? (.web, .page) : ($0.narrow ? .stack : $0.pair, .chat)
        }
    }

    // MARK: Which commands there are

    /// Reload, find, back, devices, the star: only with a page to see them on.
    public var allowsPageCommands: Bool { showsPage && place == nil }
    public var allowsToggleChat: Bool { showsPage && place == nil }
}

/// The one line above the message field: what Claude needs, the most urgent first.
public enum AttentionKind: Int, Comparable, Sendable {
    case nothing, done, stuck, working, waiting, question
    public static func < (a: AttentionKind, b: AttentionKind) -> Bool { a.rawValue < b.rawValue }

    public static func pick(question: Bool, waiting: Bool, working: Bool, stuck: Bool = false, done: Bool) -> AttentionKind {
        question ? .question : waiting ? .waiting : working ? .working : stuck ? .stuck : done ? .done : .nothing
    }
}

/// ⌘`: the windows one after the other, always in the same order, so pressing it again goes on and comes
/// round. (macOS's own skips windows on other spaces, and a page with the keyboard swallows it.)
public enum WindowCycle {
    public static func next<ID: Hashable>(after current: ID?, in order: [ID], backward: Bool = false) -> ID? {
        guard order.count > 1 || (order.count == 1 && order[0] != current) else { return nil }
        guard let current, let i = order.firstIndex(of: current) else { return backward ? order.last : order.first }
        return order[(i + (backward ? -1 : 1) + order.count) % order.count]
    }
}
