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

    public init(mode: Mode, turning: Bool = false) { self.mode = mode; self.turning = turning }

    public func makeNSView(context: Context) -> VoiceRingView { VoiceRingView(mode: mode, turning: turning) }

    public func updateNSView(_ view: VoiceRingView, context: Context) { view.show(mode, turning: turning) }
}

public final class VoiceRingView: NSView {
    private var mode: VoiceRing.Mode
    private var turning: Bool
    private var builtFor: (size: CGSize, mode: VoiceRing.Mode, turning: Bool, dark: Bool)?

    init(mode: VoiceRing.Mode, turning: Bool) {
        self.mode = mode
        self.turning = turning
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
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        let frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        let pen = Pen(side: side, frame: frame, scale: window.backingScaleFactor)
        let colors = VoiceRingFilm.colors(mode, dark: dark)
        switch mode {
        case .loading: load(pen, colors, on: root)
        case .working:
            if side < 22 { two(pen, colors, on: root) } else { three(pen, colors, turn: [3.4, 5.2, 7.4], on: root) }
        case .needsYou:
            if side < 22 {
                root.addSublayer(pen.ring(radius: 35, width: 10, colors[0]))
                root.addSublayer(pen.dot(radius: 13, colors[0]))
                root.addSublayer(pen.ripple(radius: 35, width: 7, colors[0]))
            } else {
                three(pen, colors, turn: [14, 14, 14], on: root)
                root.addSublayer(pen.ripple(radius: 38, width: pen.line, colors[0]))
            }
        case .done where turning, .background:
            if side < 22 {
                let ring = pen.ring(radius: 35, width: 7, colors[0])
                ring.opacity = 0.5
                root.addSublayer(ring)
                let bead = pen.dot(radius: 14, colors[0], at: CGPoint(x: 50, y: 85))
                bead.add(Pen.turn(6), forKey: "turn")
                root.addSublayer(bead)
            } else {
                three(pen, colors, turn: [12, 12, 12], on: root)
            }
        case .done:
            if side < 22 {
                root.addSublayer(pen.ring(radius: 33, width: 17, colors[0]))
            } else {
                for i in 0..<3 {
                    root.addSublayer(pen.stroke(VoiceRingFilm.loop(i, radius: 36, amplitude: 0.8, phase: Double(i), side: side), width: pen.line, colors[i]))
                }
            }
        case .quiet:
            root.addSublayer(pen.ring(radius: 35, width: side < 22 ? 8 : side < 60 ? 3.4 : 1.4, colors[0]))
        case .secret:
            let ring = pen.ring(radius: 36, width: side < 22 ? 9 : side < 100 ? 3.6 : 1.6, colors[0])
            // Whole dashes: they meet where the circle closes.
            let round = 2 * Double.pi * 36, count = side < 22 ? 8.0 : 12.0
            ring.lineDashPattern = [NSNumber(value: round / count * 0.53 * pen.unit), NSNumber(value: round / count * 0.47 * pen.unit)]
            root.addSublayer(ring)
        }
    }

    /// Small and working: one line turning, and another swaying across it.
    private func two(_ pen: Pen, _ colors: [NSColor], on root: CALayer) {
        let shape = VoiceRingFilm.loop(0, radius: 37, amplitude: 5.5, waves: 2, phase: 0.3, least: 1, side: pen.side)
        let turning = pen.layer()
        turning.addSublayer(pen.stroke(shape, width: 8, colors[1]))
        let second = pen.stroke(shape, width: 6.5, colors[0])
        second.add(Pen.sway("transform.rotation.z", from: -58 * .pi / 180, to: -122 * .pi / 180, 2.3), forKey: "sway")
        turning.addSublayer(second)
        turning.add(Pen.turn(5), forKey: "turn")
        root.addSublayer(turning)
    }

    /// From 22 points: three lines, each turning at its own speed and rising and dipping as it goes.
    private func three(_ pen: Pen, _ colors: [NSColor], turn: [Double], on root: CALayer) {
        for i in 0..<3 {
            let shape = VoiceRingFilm.loop(i, radius: 36, amplitude: 7.5, phase: Double(i) * 0.5, loose: .pi + Double(i) * 0.6, least: 0.3, side: pen.side)
            // The rose line shows from 40 points; smaller, it read as red, as a warning does.
            let line = pen.stroke(shape, width: pen.line, mode == .working && pen.side < 40 ? colors[min(i, 1)] : colors[i])
            let beat = [1.05, 1.4, 1.75][i], late = [0, 0.5, 0.9][i]
            line.add(Pen.sway("transform.scale.x", from: 1.07, to: 0.93, beat, late: late), forKey: "wide")
            line.add(Pen.sway("transform.scale.y", from: 0.93, to: 1.07, beat, late: late), forKey: "tall")
            let turning = pen.layer()
            turning.addSublayer(line)
            turning.add(Pen.turn(turn[i]), forKey: "turn")
            root.addSublayer(turning)
        }
    }

    private func load(_ pen: Pen, _ colors: [NSColor], on root: CALayer) {
        let film = VoiceRingFilm.loading(pen.side)
        for i in 0..<3 {
            let layer = pen.stroke(film.lines[i].last!, width: pen.line, colors[i])
            // The opening once, then the loop for as long as it's there. In one group, so both count from the
            // moment it's really on screen: opening a window keeps the app busy, and the start isn't missed.
            let open = Self.shape(film.lines[i], film.duration), loop = Self.shape(film.then[i], film.duration)
            open.fillMode = .both
            loop.beginTime = film.duration
            loop.repeatCount = .infinity
            let draw = CAKeyframeAnimation(keyPath: "strokeEnd")
            draw.values = film.growth[i]
            draw.duration = film.duration
            draw.fillMode = .both
            let all = CAAnimationGroup()
            all.animations = [open, draw, loop]
            all.duration = 3600
            layer.add(all, forKey: "shape")
            root.addSublayer(layer)
        }
    }

    private static func shape(_ frames: [CGPath], _ duration: CFTimeInterval) -> CAKeyframeAnimation {
        let play = CAKeyframeAnimation(keyPath: "path")
        play.values = frames
        play.duration = duration
        play.calculationMode = .linear
        return play
    }
}

/// Draws in a 100 × 100 box scaled to the circle's size.
@MainActor private struct Pen {
    let side: CGFloat
    let frame: CGRect
    let scale: CGFloat
    var unit: Double { side / 100 }
    /// How thick the three lines are: never under a point's worth of ink, and thin on a big one.
    var line: Double { side >= 100 ? 1.2 : side >= 40 ? 3.4 : 5 }

    func layer() -> CALayer {
        let layer = CALayer()
        layer.frame = CGRect(origin: .zero, size: frame.size)
        layer.position = CGPoint(x: frame.midX, y: frame.midY)
        return layer
    }

    func stroke(_ path: CGPath, width: Double, _ color: NSColor) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.frame = CGRect(origin: .zero, size: frame.size)
        layer.contentsScale = scale
        layer.fillColor = nil
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.path = path
        layer.strokeColor = color.cgColor
        layer.lineWidth = width * unit
        return layer
    }

    func ring(radius: Double, width: Double, _ color: NSColor) -> CAShapeLayer {
        let layer = stroke(VoiceRingFilm.circle(radius: radius, side: side), width: width, color)
        layer.position = CGPoint(x: frame.midX, y: frame.midY)
        return layer
    }

    func dot(radius: Double, _ color: NSColor, at centre: CGPoint = CGPoint(x: 50, y: 50)) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.frame = CGRect(origin: .zero, size: frame.size)
        layer.position = CGPoint(x: frame.midX, y: frame.midY)
        layer.contentsScale = scale
        layer.fillColor = color.cgColor
        layer.path = CGPath(ellipseIn: CGRect(x: (centre.x - radius) * unit, y: (centre.y - radius) * unit, width: 2 * radius * unit, height: 2 * radius * unit), transform: nil)
        return layer
    }

    /// A ring that leaves the circle every 3 s and fades.
    func ripple(radius: Double, width: Double, _ color: NSColor) -> CAShapeLayer {
        let layer = ring(radius: radius, width: width, color)
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [1, 1.5, 1.5]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.8, 0, 0]
        for part in [grow, fade] {
            part.keyTimes = [0, 0.7, 1]
            part.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .linear)]
        }
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = 3
        group.repeatCount = .infinity
        group.preferredFrameRateRange = Pen.rate
        layer.opacity = 0
        layer.add(group, forKey: "ripple")
        return layer
    }

    /// Enough to look smooth, and half of what the screen could do.
    static let rate = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)

    /// Once round, clockwise.
    static func turn(_ seconds: Double) -> CABasicAnimation {
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = -2 * Double.pi
        turn.duration = seconds
        turn.repeatCount = .infinity
        turn.preferredFrameRateRange = rate
        return turn
    }

    /// There and back, for ever.
    static func sway(_ key: String, from: Double, to: Double, _ seconds: Double, late: Double = 0) -> CABasicAnimation {
        let sway = CABasicAnimation(keyPath: key)
        sway.fromValue = from
        sway.toValue = to
        sway.duration = seconds
        sway.autoreverses = true
        sway.repeatCount = .infinity
        sway.timeOffset = late
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sway.preferredFrameRateRange = rate
        return sway
    }
}

/// The circle's lines, in the layer's own points.
@MainActor
enum VoiceRingFilm {
    /// Orange, peach and rose when working; yellows when it needs you; blues when it's done; greens when
    /// something runs beside it. The last is drawn on top: the splash ends as one orange circle.
    static func colors(_ mode: VoiceRing.Mode, dark: Bool) -> [NSColor] {
        let hex: [UInt32] = switch (mode, dark) {
        case (.working, true): [0xD1684E, 0xF08A5D, 0xE0475B]
        case (.working, false): [0xB5502E, 0xC9683A, 0xB2384A]
        case (.loading, true): [0xE0475B, 0xF08A5D, 0xD1684E]
        case (.loading, false): [0xB2384A, 0xC9683A, 0xB5502E]
        case (.needsYou, true): [0xF2C14E, 0xF7D98A, 0xE8A33D]
        case (.needsYou, false): [0x9A6400, 0xB07A10, 0x875300]
        case (.done, true): [0x5B9FE6, 0x8EC0F5, 0x3F7BD9]
        case (.done, false): [0x0A6AD6, 0x3D86E0, 0x0A55B0]
        case (.background, true): [0x4FD1A5, 0x8FE8CB, 0x2FB08A]
        case (.background, false): [0x0F7D62, 0x2E9A7C, 0x0B6650]
        case (.secret, true): [0xF3F1EF]
        case (.secret, false): [0x1A1715]
        case (.quiet, true): [0x6E675F]
        case (.quiet, false): [0x8C857E]
        }
        return hex.map { NSColor(srgbRed: CGFloat($0 >> 16 & 0xFF) / 255, green: CGFloat($0 >> 8 & 0xFF) / 255, blue: CGFloat($0 & 0xFF) / 255, alpha: 1) }
    }

    /// One line: a circle of `radius` that rises and dips `waves` times by `amplitude`, most at the angle `loose`
    /// (`least` of that, opposite).
    static func loop(_ line: Int, radius: Double, amplitude: Double, waves: Double = 3, phase: Double = 0, loose: Double = .pi,
                     least: Double = 0.25, side: CGFloat, points: Int = 120) -> CGPath {
        let path = CGMutablePath(), unit = Double(side) / 100
        for j in 0..<points {
            let t = 2 * .pi * Double(j) / Double(points)
            let envelope = least + (1 - least) * (1 + cos(t - loose)) / 2
            let r = radius + amplitude * envelope * sin(waves * t + 2 * .pi * Double(line) / 3 - phase)
            let p = CGPoint(x: (50 + r * cos(t)) * unit, y: (50 - r * sin(t)) * unit)
            if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }

    static func circle(radius: Double, side: CGFloat) -> CGPath {
        let unit = side / 100
        return CGPath(ellipseIn: CGRect(x: (50 - radius) * unit, y: (50 - radius) * unit, width: 2 * radius * unit, height: 2 * radius * unit), transform: nil)
    }

    /// The opening: for each line, its shape frame after frame, evenly spaced over `duration`; how much of it is
    /// drawn; and what it does after, over and over, as long again each time.
    struct Opening {
        var lines: [[CGPath]]
        var duration: CFTimeInterval
        var then: [[CGPath]]
        var growth: [[Double]]
    }

    /// How long the three lines take to settle into one circle.
    private static let settling = 3.6

    /// Three wavy lines draw themselves from the top, each a moment after
    /// the one before, turning clockwise, and settle into one full circle. Then, for as long as Shannon is still
    /// opening, the circle swells into the three lines and settles again.
    static func loading(_ side: CGFloat) -> Opening {
        let fps = 20.0, frames = Int(settling * fps), points = 120
        /// One line from the top round to the top again, open so it can be drawn bit by bit.
        func line(_ i: Int, amplitude: Double, from: Double, loose: Double, travel: Double) -> CGPath {
            let unit = Double(side) / 100
            let path = CGMutablePath()
            for j in 0...points {
                let t = from + 2 * .pi * Double(j) / Double(points)
                let envelope = 0.25 + 0.75 * (1 + cos(t - loose)) / 2
                let r = 36 + amplitude * envelope * sin(3 * t + 2 * .pi * Double(i) / 3 - travel)
                let p = CGPoint(x: (50 + r * cos(t)) * unit, y: (50 - r * sin(t)) * unit)
                if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            return path
        }
        func settle(_ time: Double) -> Double { let e = min(1, time / settling); return e * e * (3 - 2 * e) }
        // How far the waves have travelled by then: they slow down as the circle settles.
        var travel = [0.0], loose = [Double.pi]
        for f in 1...frames {
            let calm = 1 - settle(Double(f) / fps)
            travel.append(travel[f - 1] + 1.9 * calm / fps)
            loose.append(loose[f - 1] + 0.7 * calm / fps)
        }
        let top = -Double.pi / 2, end = top + 0.9
        let lines = (0..<3).map { i in
            (0...frames).map { f -> CGPath in
                let s = settle(Double(f) / fps)
                return line(i, amplitude: 6 * pow(1 - s, 1.3), from: top + 0.9 * s, loose: loose[f],
                            travel: travel[f] * (1 + Double(i) * 0.12))
            }
        }
        let growth = (0..<3).map { i in
            (0...frames).map { f -> Double in
                let g = min(1, max(0, (Double(f) / fps - Double(i) * 0.15) / 2.2))
                return 1 - pow(1 - g, 3)
            }
        }
        // It starts and ends as the plain circle, so it follows the settling, and itself, without a seam.
        let then = (0..<3).map { i in
            (0...frames).map { f -> CGPath in
                let time = Double(f) / fps
                let swell = min(1, max(0, (time - Double(i) * 0.15) / (settling - 0.3)))
                return line(i, amplitude: 6 * pow(sin(.pi * swell), 1.5), from: end, loose: .pi + 0.7 * time,
                            travel: 1.9 * time * (1 + Double(i) * 0.12))
            }
        }
        return Opening(lines: lines, duration: settling, then: then, growth: growth)
    }
}

/// Words beside the circle, in its colors: blue for done, yellow for needs you, red to orange while it works, green
/// for what runs beside it.
extension VoiceRing.Mode {
    /// One of the circle's colors, following the appearance (light or dark) it's drawn in.
    public func ink(_ index: Int = 0) -> Color { Color(nsColor: ink(index)) }

    public var inkColor: NSColor { ink(0) }

    private func ink(_ index: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let colors = VoiceRingFilm.colors(self, dark: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
            return colors[min(index, colors.count - 1)]
        }
    }

    /// Working: from the circle's rose to its orange, left to right.
    public var inkGradient: LinearGradient {
        LinearGradient(colors: [ink(2), ink(1)], startPoint: .leading, endPoint: .trailing)
    }
}
