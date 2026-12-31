import Foundation

/// Whether to go back to the app you were in, after a page a chat opened brought Shannon to the front.
///
/// A program in a chat that opens a page by itself (a sign-in) does it through macOS, which brings your default
/// browser forward: Shannon. The page can wait there; what you're doing somewhere else can't. The link and the change
/// of app come in either order. Your own click on Shannon in between is a wish to be there.
public struct StaysBehind: Sendable {
    /// How far apart the two can be and still belong together.
    static let together: TimeInterval = 1.5

    private var cameForward: Date?
    private var pageCame: Date?

    public init() {}

    /// Shannon came to the front. True: go back.
    public mutating func cameForward(byHand: Bool, now: Date) -> Bool {
        cameForward = byHand ? nil : now
        if byHand { pageCame = nil }
        return goesBack(now)
    }

    /// Another app did.
    public mutating func wentBehind() { cameForward = nil }

    /// A program in a chat opened a page. True: go back.
    public mutating func pageFromChat(now: Date) -> Bool {
        pageCame = now
        return goesBack(now)
    }

    /// You clicked in Shannon, or its Dock icon: you're here now.
    public mutating func used() { (cameForward, pageCame) = (nil, nil) }

    private mutating func goesBack(_ now: Date) -> Bool {
        guard let forward = cameForward, let page = pageCame, abs(forward.timeIntervalSince(page)) <= Self.together else { return false }
        (cameForward, pageCame) = (nil, nil)
        return true
    }
}
