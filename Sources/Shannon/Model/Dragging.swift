import AppKit
import Observation
import ShannonCore

/// A chat or a group being dragged, and where it would land.
@MainActor @Observable
final class Dragging {
    private(set) var thing: Movable?
    private var landing: (window: UUID, spot: DropSpot)?
    @ObservationIgnored private var watch: Timer?

    /// `letGo` when the button goes up and nothing took it.
    func start(_ thing: Movable, letGo: @escaping @MainActor (Movable) -> Void) {
        self.thing = thing
        landing = nil
        watch?.invalidate()
        watch = Self.whenButtonIsUp { [weak self] in if let left = self?.take() { letGo(left) } }
    }

    /// Over a place that can have it; `spot` is nil where it can't go. False once it's no longer being dragged: word of
    /// it can still come after another window took it.
    @discardableResult
    func hover(at spot: DropSpot?, in window: UUID) -> Bool {
        let new = thing == nil ? nil : spot.map { (window: window, spot: $0) }
        // Said many times a second: only a change draws anything again.
        if landing?.window != new?.window || landing?.spot != new?.spot { landing = new }
        return thing != nil
    }

    func leave(_ window: UUID) { if landing?.window == window { landing = nil } }

    /// Where in a window it would land.
    func spot(in window: UUID) -> DropSpot? { landing.flatMap { thing != nil && $0.window == window ? $0.spot : nil } }

    /// It's no longer in the air: put somewhere by whoever asks.
    func take() -> Movable? {
        defer { (thing, landing) = (nil, nil) }
        return thing
    }

    /// SwiftUI doesn't say when a drag is over, but the mouse does. A little later, for whatever is under it to take it
    /// first.
    static func whenButtonIsUp(_ then: @escaping @MainActor () -> Void) -> Timer {
        .scheduledTimer(withTimeInterval: 0.05, repeats: true) { timer in
            if NSEvent.pressedMouseButtons & 1 == 1 { return }
            timer.invalidate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { then() }
        }
    }
}
