import AppKit
import SwiftUI
import ShannonCore

/// Resting on another profile's picture, in the sidebar or the top row, opens what the circle at the top of the Mac has
/// about it, beside the picture: what its chats ask, answered from where you are (`HoverPeek` has the rules,
/// `MenuBarCircle` the panel).
@MainActor
final class ProfilePeek {
    static let shared = ProfilePeek()

    /// A picture.
    struct Spot: Hashable, Sendable {
        let profile: String, window: UUID
        /// In the top row: it opens under it. In the sidebar: beside, past this much of it.
        var under = false
        var margin: CGFloat = 0
    }

    private var peek = HoverPeek<Spot>()
    /// The last picture the pointer came on, and where it is on the screen.
    private var spot: Spot?, frame: () -> NSRect? = { nil }
    private weak var model: AppModel?
    private var watching: Task<Void, Never>?
    private var last = NSPoint.zero, moves = false
    /// Its own closing isn't news to it.
    private var changing = false

    /// The pointer came on a picture, or moved there. Where it goes from there is read off the screen: a window you don't type in
    /// isn't told everything.
    func entered(_ spot: Spot, _ model: AppModel, frame: @escaping () -> NSRect?) {
        self.model = model
        self.frame = frame
        guard self.spot != spot || watching == nil else { return }
        self.spot = spot
        // A picture that came under a pointer at rest isn't one you went to.
        moves = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved) < 0.25
        last = pointer
        watch()
    }

    /// From the keyboard, or VoiceOver.
    func open(_ spot: Spot, _ model: AppModel, frame: @escaping () -> NSRect?) {
        self.model = model
        self.spot = spot
        self.frame = frame
        peek.show(spot)
        put(keyboard: true)
        watch()
    }

    /// You clicked in it.
    func hold() { peek.hold() }
    /// You answered in it.
    func answered() { peek.letGo(time: now) }
    /// A button in it showed something else.
    func moved() { peek.letGo(after: HoverPeek<Spot>.closes, time: now) }
    /// Something else closed it, or a click on the picture goes there.
    func closed() { if !changing { peek.close() } }
    func pressed() {
        if MenuBarCircle.shared.profile != nil { MenuBarCircle.shared.close() }
        peek.close()
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func watch() {
        guard watching == nil else { return }
        watching = Task { [weak self] in
            while !Task.isCancelled, let self {
                look()
                if peek.isIdle { break }
                try? await Task.sleep(for: .milliseconds(30))
            }
            self?.watching = nil
        }
    }

    private func look() {
        let pointer = pointer, panel = MenuBarCircle.shared.profile == nil ? nil : MenuBarCircle.shared.frame
        var place = HoverPeek<Spot>.Place.away
        if let panel, panel.contains(pointer) { place = .panel }
        else if let spot, let frame = frame(), frame.contains(pointer), isOnTop(spot.window, at: pointer) { place = .spot(spot) }
        if pointer != last { moves = true }
        let nearer = panel.map { Self.distance($0, pointer) < Self.distance($0, last) - 0.5 } == true
        last = pointer
        let was = peek.open
        peek.look(at: place, nearer: nearer, may: mayOpen, time: now)
        if !isInShannon, peek.open != nil { peek.close() }
        guard peek.open != was else { return }
        if peek.open == nil { changing = true; MenuBarCircle.shared.close(); changing = false } else { put(keyboard: false) }
    }

    private func put(keyboard: Bool) {
        changing = true
        defer { changing = false }
        // It can have nothing to say by now.
        guard let spot = peek.open, let frame = frame(), MenuBarCircle.shared.peek(spot, at: frame, keyboard: keyboard) else { return peek.close() }
    }

    private var mayOpen: Bool {
        guard isInShannon, model?.dragging.thing == nil, model?.projectDrag == nil else { return false }
        #if DEBUG
        if DebugUI.shared.pointer != nil { return true }
        #endif
        return moves && NSEvent.pressedMouseButtons == 0
    }

    private var isInShannon: Bool {
        #if DEBUG
        if BackgroundCopy.on { return true }
        #endif
        return NSApp.isActive
    }

    /// No other window is over it there.
    private func isOnTop(_ window: UUID, at point: NSPoint) -> Bool {
        #if DEBUG
        if BackgroundCopy.on { return true }
        #endif
        return NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == model?.nsWindow(window)?.windowNumber
    }

    private var pointer: NSPoint {
        #if DEBUG
        // A test's: yours is none of its business.
        if BackgroundCopy.on { return DebugUI.shared.pointer ?? NSPoint(x: -9999, y: -9999) }
        #endif
        return NSEvent.mouseLocation
    }

    #if DEBUG
    /// A test's pointer, which SwiftUI isn't always told of in a window behind all the others.
    private var pictures: [Spot: (AppModel, () -> NSRect?)] = [:]
    func debugKnows(_ spot: Spot, _ model: AppModel, frame: @escaping () -> NSRect?) { pictures[spot] = (model, frame) }
    func debugMoved() {
        for (spot, known) in pictures where known.1()?.contains(pointer) == true && known.0.news.neighbors.contains(where: { $0.id == spot.profile && $0.state != nil }) {
            entered(spot, known.0, frame: known.1)
        }
    }
    #endif

    private static func distance(_ rect: NSRect, _ point: NSPoint) -> CGFloat {
        hypot(max(rect.minX - point.x, 0, point.x - rect.maxX), max(rect.minY - point.y, 0, point.y - rect.maxY))
    }
}

/// On a profile's picture: resting there opens what its chats say; → does too, and takes the keyboard there.
struct PeeksAtProfile: ViewModifier {
    let neighbor: NewsWatch.Neighbor
    let name: String
    let windowID: UUID
    let model: AppModel
    var under = false
    var margin: CGFloat = 0
    @State private var place = CGRect.zero

    private var spot: ProfilePeek.Spot { .init(profile: neighbor.id, window: windowID, under: under, margin: margin) }

    func body(content: Content) -> some View {
        let has = neighbor.state != nil
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                place = $0
                #if DEBUG
                ProfilePeek.shared.debugKnows(spot, model, frame: onScreen)
                #endif
            }
            .onContinuousHover { if case .active = $0, has { ProfilePeek.shared.entered(spot, model, frame: onScreen) } }
            .onKeyPress(keys: [.rightArrow, .downArrow]) { _ in
                guard has else { return .ignored }
                open()
                return .handled
            }
            .help(has ? "" : "Go to \(name)")
            .accessibilityLabel(words)
            .accessibilityActions { if has { Button(neighbor.state == .asking ? "Answer here" : "See its chats") { open() } } }
    }

    private func open() { ProfilePeek.shared.open(spot, model, frame: onScreen) }

    private func onScreen() -> NSRect? {
        guard let window = model.nsWindow(windowID), window.isVisible else { return nil }
        return window.convertToScreen(NSRect(x: place.minX, y: window.frame.height - place.maxY, width: place.width, height: place.height))
    }

    private var words: String {
        guard let state = neighbor.state else { return name }
        let asked = state == .asking ? neighbor.chat.flatMap { chat in model.window(neighbor.window)?.tab(chat) }.flatMap { model.question(in: $0) } : nil
        return "\(name), \(OtherProfiles.words(state))" + (asked.map { ": \($0)" } ?? "")
    }
}
