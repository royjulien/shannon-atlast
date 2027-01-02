import AppKit
import SwiftUI

/// The circle: Shannon's mark, and what a chat is doing, by its shape as much as by its color.
/// - working: lines turning and swaying, never still. Two of them where it's small, three from 22 points;
/// - needs you: yellow, with a dot in it, and a ring rippling out every 3 s;
/// - done: blue, thick and still: there's an answer you haven't read;
/// - background: green and thin, with a bead going round: the chat is free, and agents, shells or a workflow it
///   started still run beside it;
/// - quiet: one thin gray circle;
/// - secret: dashed: a private window, which forgets;
/// - loading (the opening screen): three wavy lines draw themselves from the top and settle into one full circle.
///   While Shannon is still opening after that, the circle swells into the three lines and settles again.
///
/// Core Animation turns it in the window server: the app isn't woken to draw. It moves with Reduce Motion on too,
/// as the system's own spinners do: it stays in its place, and says whether something is happening.
public struct VoiceRing: NSViewRepresentable {
    public enum Mode: Hashable, Sendable { case working, needsYou, done, background, quiet, secret, loading }

    let mode: Mode
    /// Something still runs beside the chat: a bead goes round, in the circle's own color (an answer you haven't
    /// seen stays blue).
    let turning: Bool
    /// Something sits inside it, such as an AI's logo: the lines sway less, and never come near it.
    let hollow: Bool

    public init(mode: Mode, turning: Bool = false, hollow: Bool = false) { self.mode = mode; self.turning = turning; self.hollow = hollow }

    public func makeNSView(context: Context) -> VoiceRingView { VoiceRingView(mode: mode, turning: turning, hollow: hollow) }

    public func updateNSView(_ view: VoiceRingView, context: Context) { view.show(mode, turning: turning) }
}

public final class VoiceRingView: NSView {
    private var mode: VoiceRing.Mode
    private var turning: Bool
    private let hollow: Bool
    private var builtFor: (size: CGSize, mode: VoiceRing.Mode, turning: Bool, dark: Bool)?

    init(mode: VoiceRing.Mode, turning: Bool, hollow: Bool) {
        self.mode = mode
        self.turning = turning
        self.hollow = hollow
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ mode: VoiceRing.Mode, turning: Bool) {
        guard mode != self.mode || turning != self.turning else { return }
        self.mode = mode
        self.turning = turning
        rebuild(force: false)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebuild(force: true)
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        rebuild(force: false)
    }

    public override func layout() {
        super.layout()
        rebuild(force: false)
    }

    private func rebuild(force: Bool) {
        guard let window, let root = layer, bounds.width > 1, bounds.height > 1 else { return }
        let side = min(bounds.width, bounds.height)
        let size = CGSize(width: side, height: side)
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if !force, let b = builtFor, b.size == size, b.mode == mode, b.turning == turning, b.dark == dark { return }
        builtFor = (size, mode, turning, dark)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        VoiceRingDrawing(mode: mode, turning: turning, hollow: hollow, dark: dark).draw(on: root, in: bounds, scale: window.backingScaleFactor)
    }
}

/// Words beside the circle, in its colors: blue for done, yellow for needs you, red to orange while it works, green
/// for what runs beside it.
extension VoiceRing.Mode {
    /// The circle's first color, following the appearance (light or dark) it's drawn in.
    public func ink() -> Color { Color(nsColor: inkColor) }

    public var inkColor: NSColor {
        NSColor(name: nil) { VoiceRingFilm.colors(self, dark: $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)[0] }
    }
}
