import Foundation

/// When the app in front needs the Mac more than the AIs do: a game, or another one that draws without a pause. Told by
/// how much of the graphics chip it uses, since few games say that they are one.
public struct RoomForGames: Equatable, Sendable {
    /// From this much of the graphics chip on, it's a heavy app. Scrolling a page or a film stays well under it.
    public static let heavy = 0.15
    /// Under this much, the game is over or waits.
    public static let light = 0.05

    /// The app room is made for.
    public private(set) var app: Int32?
    private var looks = 0

    public init() {}

    /// `front`: the app in front, nil when that's Shannon. `uses`: how much of the graphics chip an app used since the last look.
    public mutating func look(front: Int32?, uses: (Int32) -> Double) {
        // You're back with your AIs.
        guard let front else { self = RoomForGames(); return }
        if let app {
            // A look at a message beside the game doesn't end it. A loading screen doesn't either, for a few looks.
            looks = uses(app) < Self.light ? looks + 1 : 0
            if looks >= 4 { self = RoomForGames() }
        } else {
            // Twice in a row: opening a window is heavy too, for a moment.
            looks = uses(front) >= Self.heavy ? looks + 1 : 0
            if looks >= 2 { (app, looks) = (front, 0) }
        }
    }
}
