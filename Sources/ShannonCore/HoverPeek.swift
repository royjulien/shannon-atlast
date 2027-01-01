import Foundation

/// What opens when the pointer rests on a picture, and goes when it leaves: when to open it, when to go to another
/// picture's, and when to close it. Whoever uses it says where the pointer is, a few dozen times a second.
public struct HoverPeek<Spot: Hashable & Sendable>: Equatable, Sendable {
    public enum Place: Equatable, Sendable { case spot(Spot), panel, away }

    /// How long the pointer rests before it opens; before another one takes its place; and how long it's gone before
    /// it closes, so it can cross the gap.
    public static var opens: TimeInterval { 0.2 }
    public static var switches: TimeInterval { 0.1 }
    public static var closes: TimeInterval { 0.3 }
    /// After an answer, long enough to read that it went.
    public static var said: TimeInterval { 1.6 }

    public private(set) var open: Spot?
    /// You clicked or write in it: it stays wherever the pointer goes.
    public private(set) var held = false
    /// A click on a picture went there: nothing opens from it until the pointer has left.
    public private(set) var spent: Spot?
    private var place = Place.away
    private var since: TimeInterval = 0

    public init() {}

    /// Nothing is open nor about to be: no need to look until the pointer comes back.
    public var isIdle: Bool { open == nil && place == .away }

    /// `nearer`: the pointer goes towards what's open, so a picture it crosses on its way isn't one you point at.
    /// `may`: whether something can open now (a button is down, or you're in another app: no).
    public mutating func look(at now: Place, nearer: Bool = false, may: Bool = true, time: TimeInterval) {
        if let spot = spent, now != .spot(spot) { spent = nil }
        if now != place { place = now; since = time }
        guard !held else { since = time; return }
        switch now {
        case .panel: break
        case .away: if open != nil, time - since >= Self.closes - 0.001 { open = nil }
        case .spot(let spot):
            if spot == open { break }
            if !may || spot == spent || (open != nil && nearer) { since = time }
            if time - since >= (open == nil ? Self.opens : Self.switches) - 0.001 { open = spot }
        }
    }

    /// From the keyboard: at once, and it stays.
    public mutating func show(_ spot: Spot) { open = spot; held = true; spent = nil }

    public mutating func hold() { if open != nil { held = true } }

    /// You've answered: it goes a moment later, unless the pointer is on it.
    public mutating func letGo(after wait: TimeInterval = Self.said, time: TimeInterval) {
        guard held else { return }
        held = false
        since = time + wait - Self.closes
    }

    /// Something else closed it: a click elsewhere, Esc, going to the chat.
    public mutating func close() {
        open = nil
        held = false
        if case .spot(let spot) = place { spent = spot }
    }
}
