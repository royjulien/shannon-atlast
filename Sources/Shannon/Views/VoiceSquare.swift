import AppKit
import AtlastKit
import SwiftUI

/// The stop button's square, drawn as the O is (VoiceRing): three thin lines in the working colors, each a
/// rounded square whose edges rise and dip a little and run clockwise, never still while Claude works. It
/// says "working" and "stop" at once, where a turning ring used to circle a filled square.
///
/// Its frames are worked out once per size and played by Core Animation in the window server.
struct VoiceSquare: NSViewRepresentable {
    func makeNSView(context: Context) -> VoiceSquareView { VoiceSquareView() }
    func updateNSView(_ view: VoiceSquareView, context: Context) {}
}

final class VoiceSquareView: NSView {
    private let lines = (0..<3).map { _ in CAShapeLayer() }
    private var builtFor: (side: CGFloat, dark: Bool)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for layer in lines {
            layer.fillColor = nil
            layer.lineCap = .round
            layer.lineJoin = .round
            self.layer?.addSublayer(layer)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); rebuild(force: true) }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); rebuild(force: false) }
    override func layout() { super.layout(); rebuild(force: false) }

    private func rebuild(force: Bool) {
        guard let window, bounds.width > 1, bounds.height > 1 else { return }
        let side = min(bounds.width, bounds.height)
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if !force, let b = builtFor, b.side == side, b.dark == dark { return }
        builtFor = (side, dark)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        let film = VoiceSquareFilm.film(side: side)
        let colors = VoiceRingFilm.colors(.working, dark: dark)
        for (i, layer) in lines.enumerated() {
            layer.removeAllAnimations()
            layer.frame = frame
            layer.contentsScale = window.backingScaleFactor
            layer.strokeColor = colors[i % colors.count].cgColor
            layer.lineWidth = max(1.1, side * 0.085)
            layer.path = film[i].first
            let play = CAKeyframeAnimation(keyPath: "path")
            play.values = film[i]
            play.duration = VoiceSquareFilm.period
            play.calculationMode = .linear
            play.repeatCount = .infinity
            layer.add(play, forKey: "shape")
        }
    }
}

enum VoiceSquareFilm {
    /// Everything comes back where it started after this long, so the loop has no seam.
    static let period = 3.6
    private static let fps = 15.0
    nonisolated(unsafe) private static var made: [CGFloat: [[CGPath]]] = [:]

    /// Three lines, each a list of frames.
    @MainActor static func film(side: CGFloat) -> [[CGPath]] {
        if let film = made[side] { return film }
        let frames = Int(period * fps), turn = 2 * Double.pi / period
        let film = (0..<3).map { i in
            (0...frames).map { f -> CGPath in
                let time = Double(f % frames) / fps
                // Each line swells and settles a little after the one before, and its waves run clockwise.
                let swell = 0.25 + 0.75 * (1 - cos(turn * time - Double(i) * 0.9)) / 2
                return square(i, size: 30, amplitude: 3.2 * swell, travel: turn * Double(i + 1) * time + Double(i) * 2.1, side: side)
            }
        }
        made[side] = film
        return film
    }

    /// A rounded square (a superellipse) `size` from its middle to an edge, in a 100 × 100 box scaled to `side`,
    /// its edges rising and dipping by `amplitude`.
    static func square(_ line: Int, size: Double, amplitude: Double, travel: Double, side: CGFloat, points: Int = 120) -> CGPath {
        let path = CGMutablePath()
        let unit = Double(side) / 100, n = 9.0
        for j in 0..<points {
            let t = 2 * .pi * Double(j) / Double(points)
            let c = cos(t), s = sin(t)
            let edge = pow(pow(abs(c), n) + pow(abs(s), n), -1 / n)
            let wave = sin(4 * t - travel + Double(line) * 2.09) + 0.5 * sin(7 * t - 1.6 * travel + Double(line))
            let r = size * edge + amplitude * wave / 1.5
            let p = CGPoint(x: (50 + r * c) * unit, y: (50 - r * s) * unit)
            if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}
