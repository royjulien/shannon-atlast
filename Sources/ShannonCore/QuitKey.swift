import Foundation

/// ⌘Q as in Chrome: held for a moment, or pressed twice, it quits. Pressed once, by mistake for ⌘W or ⌘A
/// beside it, it only says so. Whoever uses it tells it of each press, and looks at the key often until it's idle.
public struct QuitKey: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        case held(since: TimeInterval)
        /// Let go too soon: what it takes stays in sight, and a second press quits.
        case letGo(at: TimeInterval)
        /// It's settled; the key may still be down.
        case settled
    }

    public enum Step: Equatable, Sendable {
        case nothing
        /// Say what it takes to quit.
        case explain
        /// Time's up: stop saying it.
        case forget
        case quit
        /// The key came up after `quit`. Gone any earlier, the app that comes to the front would get the rest
        /// of the held ⌘Q, and quit too.
        case released
    }

    /// How long to hold it, as in Chrome.
    public static let hold: TimeInterval = 1.5
    /// How long the second press is waited for.
    public static let again: TimeInterval = 1.5

    public private(set) var phase = Phase.idle
    public init() {}

    public mutating func pressed(at now: TimeInterval, repeating: Bool) -> Step {
        // The key still held from before. In idle it was pressed in another app, which quit and left it to this one.
        if repeating { return .nothing }
        switch phase {
        case .settled: return .nothing
        // Down again though it was never seen up: two quick presses.
        case .held: phase = .settled; return .quit
        case .letGo(let then) where now - then <= Self.again: phase = .settled; return .quit
        case .idle, .letGo: phase = .held(since: now); return .explain
        }
    }

    public mutating func looked(at now: TimeInterval, isDown: Bool) -> Step {
        switch phase {
        case .idle: return .nothing
        case .held(let since):
            if !isDown { phase = .letGo(at: now) } else if now - since >= Self.hold { phase = .settled; return .quit }
            return .nothing
        case .letGo(let then):
            guard now - then > Self.again else { return .nothing }
            phase = .idle
            return .forget
        case .settled:
            guard !isDown else { return .nothing }
            phase = .idle
            return .released
        }
    }

    /// You went to another app, or somewhere the question no longer fits. What's settled stays settled.
    public mutating func forget() -> Step {
        guard phase != .idle, phase != .settled else { return .nothing }
        phase = .idle
        return .forget
    }

    /// How much of the hold is done, 0 to 1.
    public func progress(at now: TimeInterval) -> Double {
        switch phase {
        case .idle, .letGo: 0
        case .held(let since): min(1, max(0, (now - since) / Self.hold))
        case .settled: 1
        }
    }
}
