import AppKit
import SwiftUI

/// The edge between two parts of the window: a blue line while the pointer is on it, which you drag to
/// give one side more room. Pushed far enough it folds that side away, pulled back it opens it again;
/// a double-click does either.
struct EdgeResizer: View {
    /// A line between left and right, or between above and below.
    var axis: Axis = .horizontal
    /// How far the pointer has moved since the drag began, in points to the right (or down).
    let drag: (CGFloat) -> Void
    var ended: () -> Void = {}
    let toggle: () -> Void
    var help = "Drag to resize, double-click to fold or open"
    @State private var lit = false

    static let grab: CGFloat = 10
    static let line: CGFloat = 2.5

    private var side: Bool { axis == .horizontal }

    var body: some View {
        Capsule()
            .fill(Color(Theme.blue))
            .frame(width: side ? Self.line : nil, height: side ? nil : Self.line)
            .opacity(lit || isShownForDebug ? 1 : 0)
            .animation(.easeOut(duration: 0.12), value: lit)
            .frame(width: side ? Self.grab : nil, height: side ? nil : Self.grab)
            .frame(maxWidth: side ? nil : .infinity, maxHeight: side ? .infinity : nil)
            .overlay { EdgeGrip(side: side, lit: $lit, drag: drag, ended: ended, toggle: toggle) }
            .help(help)
            .accessibilityHidden(true)
    }

    private var isShownForDebug: Bool {
        #if DEBUG
        DebugUI.shared.edges
        #else
        false
        #endif
    }
}

/// The mouse part, in AppKit: it keeps the drag while the edge moves under the pointer, and the resize
/// cursor comes and goes with it.
private struct EdgeGrip: NSViewRepresentable {
    let side: Bool
    @Binding var lit: Bool
    let drag: (CGFloat) -> Void
    let ended: () -> Void
    let toggle: () -> Void

    func makeNSView(context: Context) -> Grip { Grip() }

    func updateNSView(_ view: Grip, context: Context) {
        if view.side != side { view.side = side; view.window?.invalidateCursorRects(for: view) }
        view.light = { on in if lit != on { lit = on } }
        view.drag = drag
        view.ended = ended
        view.toggle = toggle
    }

    final class Grip: NSView {
        var side = true
        var light: (Bool) -> Void = { _ in }
        var drag: (CGFloat) -> Void = { _ in }
        var ended: () -> Void = {}
        var toggle: () -> Void = {}
        private var from: NSPoint?
        private var moved = false

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        }

        override func resetCursorRects() { addCursorRect(bounds, cursor: side ? .resizeLeftRight : .resizeUpDown) }

        override func mouseEntered(with event: NSEvent) { light(true) }
        override func mouseExited(with event: NSEvent) { if from == nil { light(false) } }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { from = nil; toggle(); return }
            from = event.locationInWindow
            moved = false
            light(true)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let from else { return }
            let distance = side ? event.locationInWindow.x - from.x : from.y - event.locationInWindow.y
            guard moved || abs(distance) > 2 else { return }
            moved = true
            drag(distance)
        }

        override func mouseUp(with event: NSEvent) {
            guard from != nil else { return }
            from = nil
            if moved { ended() }
            light(bounds.contains(convert(event.locationInWindow, from: nil)))
        }
    }
}
