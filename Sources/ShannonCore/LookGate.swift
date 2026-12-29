import Foundation

/// Looks taken in the background, one at a time: asking again while one is out isn't lost, and doesn't pile up.
/// What it guarantees is in specs/Looks.tla: once things settle, the last look taken began after the last change.
public struct LookGate: Equatable, Sendable {
    private var out = false
    private var askedSince = false

    public init() {}

    /// Something may have changed. True when a look starts now; else one is out, and another follows it.
    public mutating func ask() -> Bool {
        if out { askedSince = true; return false }
        out = true
        return true
    }

    /// The look is back. True when it was asked for again meanwhile: another starts now.
    public mutating func back() -> Bool {
        out = askedSince
        askedSince = false
        return out
    }
}
