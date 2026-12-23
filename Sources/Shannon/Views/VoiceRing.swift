import AppKit
import AtlastKit
import SwiftUI

/// The O: three thin lines (orange, peach and rose) on one circle, each rising and dipping like a voice. It
/// stands for what a chat is doing:
/// - working: the lines keep changing shape and their waves run clockwise, never still;
/// - needs you: yellow, swelling slowly once every 3 s while a ring ripples out, then resting;
/// - done: blue, settled, still;
/// - background: green, a circle turning slowly: the chat is free, and agents, shells or a workflow it
///   started still run beside it;
/// - quiet: one grey circle;
/// - loading (the splash): three wavy lines draw themselves from the top and settle into one full circle. While
///   Shannon is still opening after that, the circle swells into the three lines and settles again.
///
/// Every frame is worked out ahead and played by Core Animation in the window server, as Pulse.swift's
/// animations are: the app isn't woken to draw. Frames are shared by every O of the same size and look.
/// They move with Reduce Motion on too, as the system's own spinners do: they stay in their place, and say
/// whether something is happening.
struct VoiceRing: NSViewRepresentable {
    enum Mode: Hashable { case working, needsYou, done, background, quiet, loading }

    let mode: Mode
    /// Something still runs beside the chat: the O turns slowly, in its own color (an answer you haven't seen
    /// stays blue).
    var turning = false

    func makeNSView(context: Context) -> VoiceRingView { VoiceRingView(mode: mode, turning: turning) }

    func updateNSView(_ view: VoiceRingView, context: Context) { view.show(mode, turning: turning) }
}

final class VoiceRingView: NSView {
    private var mode: VoiceRing.Mode
    private var turning: Bool
    private let lines = (0..<3).map { _ in CAShapeLayer() }
    private let ripple = CAShapeLayer()
    private var builtFor: (size: CGSize, mode: VoiceRing.Mode, turning: Bool, dark: Bool)?

    init(mode: VoiceRing.Mode, turning: Bool) {
        self.mode = mode
        self.turning = turning
        super.init(frame: .zero)
        wantsLayer = true
        for layer in lines + [ripple] {
            layer.fillColor = nil
            layer.lineCap = .round
            layer.lineJoin = .round
            self.layer?.addSublayer(layer)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ mode: VoiceRing.Mode, turning: Bool) {
        guard mode != self.mode || turning != self.turning else { return }
        self.mode = mode
        self.turning = turning
        rebuild(force: false)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebuild(force: true)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        rebuild(force: false)
    }

    override func layout() {
        super.layout()
        rebuild(force: false)
    }

    private func rebuild(force: Bool) {
        guard let window, bounds.width > 1, bounds.height > 1 else { return }
        let side = min(bounds.width, bounds.height)
        let size = CGSize(width: side, height: side)
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if !force, let b = builtFor, b.size == size, b.mode == mode, b.turning == turning, b.dark == dark { return }
        builtFor = (size, mode, turning, dark)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        let scale = window.backingScaleFactor
        for layer in lines + [ripple] {
            layer.removeAllAnimations()
            layer.frame = frame
            layer.contentsScale = scale
            layer.opacity = 1
            layer.transform = CATransform3DIdentity
        }
        let turns = turning || mode == .background
        let film = VoiceRingFilm.film(turns ? .background : mode, side: side)
        let colors = VoiceRingFilm.colors(mode, dark: dark)
        let width = VoiceRingFilm.lineWidth(mode, side: side)

        for (i, layer) in lines.enumerated() {
            guard i < film.lines.count else { layer.path = nil; continue }
            let frames = film.lines[i]
            layer.strokeColor = colors[i % colors.count].cgColor
            layer.lineWidth = width
            layer.strokeEnd = 1
            layer.path = film.then == nil ? frames.first : frames.last
            if let then = film.then {
                // The opening once, then the loop for as long as it's there. In one group, so both count from the
                // moment it's really on screen: opening a window keeps the app busy, and the start isn't missed.
                let open = Self.shape(frames, film.duration), loop = Self.shape(then[i], film.duration)
                open.fillMode = .both
                loop.beginTime = film.duration
                loop.repeatCount = .infinity
                let draw = CAKeyframeAnimation(keyPath: "strokeEnd")
                draw.values = film.growth?[i]
                draw.duration = film.duration
                draw.fillMode = .both
                let all = CAAnimationGroup()
                all.animations = [open, draw, loop]
                all.duration = 3600
                layer.add(all, forKey: "shape")
            } else if frames.count > 1 {
                let play = Self.shape(frames, film.duration)
                play.repeatCount = .infinity
                layer.add(play, forKey: "shape")
            }
            if let glow = film.opacity {
                let beat = CAKeyframeAnimation(keyPath: "opacity")
                beat.values = glow
                beat.duration = film.duration
                beat.repeatCount = .infinity
                layer.add(beat, forKey: "beat")
            } else if turns {
                layer.add(Self.turn, forKey: "turn")
            }
        }

        // Needs you: a ring leaves the O with each slow beat and fades.
        if mode == .needsYou {
            ripple.path = VoiceRingFilm.circle(radius: 38, side: side)
            ripple.strokeColor = colors[0].cgColor
            ripple.lineWidth = width * 0.7
            let grow = CAKeyframeAnimation(keyPath: "transform.scale")
            grow.values = [1, 52.0 / 38, 52.0 / 38]
            grow.keyTimes = [0, NSNumber(value: 2.2 / 3), 1]
            let fadeOut = CAKeyframeAnimation(keyPath: "opacity")
            fadeOut.values = (0...22).map { k in 0.8 * pow(1 - Double(k) / 22, 1.5) } + [0]
            fadeOut.keyTimes = (0...22).map { NSNumber(value: Double($0) / 22 * 2.2 / 3) } + [1]
            let group = CAAnimationGroup()
            group.animations = [grow, fadeOut]
            group.duration = 3
            group.repeatCount = .infinity
            ripple.opacity = 0
            ripple.add(group, forKey: "ripple")
        } else {
            ripple.path = nil
        }
    }

    /// Once round, clockwise, in 10 s: slow beside the working O, which never holds its shape. The shape itself
    /// is still, so there's one path to draw and only its angle changes, a few times a second.
    private static let turn: CABasicAnimation = {
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = -2 * Double.pi
        turn.duration = 10
        turn.repeatCount = .infinity
        turn.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 15)
        return turn
    }()

    private static func shape(_ frames: [CGPath], _ duration: CFTimeInterval) -> CAKeyframeAnimation {
        let play = CAKeyframeAnimation(keyPath: "path")
        play.values = frames
        play.duration = duration
        play.calculationMode = .linear
        return play
    }
}

/// The frames of each O, in the layer's own points, worked out once per mode and size.
@MainActor
enum VoiceRingFilm {
    struct Film {
        /// For each line, its shape frame after frame, evenly spaced over `duration`.
        var lines: [[CGPath]]
        var duration: CFTimeInterval
        /// What each line does after `lines` have played once, over and over, as long again each time (the
        /// splash). Without it, `lines` themselves loop, the last frame being the first.
        var then: [[CGPath]]?
        /// How much of each line is drawn, frame after frame (the splash).
        var growth: [[Double]]?
        /// How bright the lines are, frame after frame (needs you).
        var opacity: [Double]?
    }

    private static var films: [String: Film] = [:]

    static func film(_ mode: VoiceRing.Mode, side: CGFloat) -> Film {
        let key = "\(mode)-\(Int((side * 4).rounded()))"
        if let film = films[key] { return film }
        let film: Film = switch mode {
        case .working: working(side)
        case .needsYou: needsYou(side)
        case .done: Film(lines: (0..<3).map { [shape($0, radius: 36, amplitude: 0.8, loose: .pi, drift: settled, travel: Double($0) * 0.9, side: side)] }, duration: 1)
        case .background: Film(lines: (0..<3).map { [shape($0, radius: 34.5, amplitude: 9, loose: .pi, drift: round, travel: Double($0) * 0.9, least: 0.75, side: side)] }, duration: 1)
        case .quiet: Film(lines: [[circle(radius: 36, side: side)]], duration: 1)
        case .loading: loading(side)
        }
        films[key] = film
        return film
    }

    static func lineWidth(_ mode: VoiceRing.Mode, side: CGFloat) -> CGFloat {
        side < 40 ? max(1.1, side * 0.09) : max(1.2, side * 0.011)
    }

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
        case (.quiet, _): []
        }
        guard !hex.isEmpty else { return [Look.quiet] }
        return hex.map { NSColor(srgbRed: CGFloat($0 >> 16 & 0xFF) / 255, green: CGFloat($0 >> 8 & 0xFF) / 255, blue: CGFloat($0 & 0xFF) / 255, alpha: 1) }
    }

    // MARK: The shape

    /// The waves each line is made of: how many times it rises and dips round the circle, and how much.
    private static let waves: [(count: Double, size: Double)] = [(2, 1), (3, 0.75), (5, 0.45), (7, 0.25)]
    /// Each wave at two thirds of its size: the calm shape.
    private static let settled = waves.map { $0.size * 0.65 }
    /// Mostly the wave that goes five times round: it stays a circle, and its turning still shows.
    private static let round = [0.1, 0.35, 0.7, 0.15]

    /// One line, in a 100 × 100 box scaled to `side`: a circle of `radius` whose waves (each `drift` big) are
    /// moved `travel` radians clockwise, and are biggest at the angle `loose` (`least` of that, opposite).
    static func shape(_ line: Int, radius: Double, amplitude: Double, loose: Double, drift: [Double], travel: Double,
                      least: Double = 0.3, side: CGFloat, from: Double = 0, closed: Bool = true, points: Int = 96) -> CGPath {
        let path = CGMutablePath()
        let unit = Double(side) / 100
        let count = closed ? points : points + 1
        for j in 0..<count {
            let t = from + 2 * .pi * Double(j) / Double(points)
            let near = pow((1 + cos(t - loose)) / 2, 1.4)
            let envelope = least + (1 - least) * near
            var wave = 0.0
            for (q, w) in waves.enumerated() {
                wave += drift[q] * sin(w.count * t - w.count * travel + Double(line) * 2.09 + Double(q) * 0.9)
            }
            let r = radius + amplitude * envelope * wave / 1.5
            // Flipped for the layer's y-up: as on the web, the angle grows clockwise and −90° is the top.
            let p = CGPoint(x: (50 + r * cos(t)) * unit, y: (50 - r * sin(t)) * unit)
            if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        if closed { path.closeSubpath() }
        return path
    }

    static func circle(radius: Double, side: CGFloat) -> CGPath {
        let unit = side / 100
        return CGPath(ellipseIn: CGRect(x: (50 - radius) * unit, y: (50 - radius) * unit, width: 2 * radius * unit, height: 2 * radius * unit), transform: nil)
    }

    // MARK: Working

    /// Never still, and busy enough to see at 12 points: every wave's size drifts on its own and the waves run
    /// clockwise, each line at its own speed. Everything comes back to where it started after 6 s, so it loops
    /// without a seam: every speed is a whole number of turns in that time.
    private static func working(_ side: CGFloat) -> Film {
        let period = 6.0, fps = 15.0, turn = 2 * Double.pi / period
        let swells: [[Double]] = [[1, 2, 2, 3], [2, 3, 3, 4], [3, 3, 4, 4]]
        let speeds: [Double] = [1, 1, 2]
        let frames = Int(period * fps)
        let lines = (0..<3).map { i in
            (0...frames).map { f -> CGPath in
                let time = Double(f % frames) / fps
                let drift = waves.enumerated().map { q, w in
                    w.size * (0.3 + 0.7 * (0.5 + 0.5 * sin(turn * swells[i][q] * time + Double(i) * 2.1 + Double(q) * 1.3)))
                }
                return shape(i, radius: 33, amplitude: 15, loose: .pi + turn * time, drift: drift,
                             travel: turn * speeds[i] * time + Double(i) * 0.9, side: side)
            }
        }
        return Film(lines: lines, duration: period)
    }

    // MARK: Needs you

    /// One slow beat every 3 s: it swells for half a second, settles over about a second, then rests.
    static func beat(_ time: Double) -> Double {
        time < 0.5 ? sin(time / 0.5 * .pi / 2) : exp(-(time - 0.5) * 2.4)
    }

    private static func needsYou(_ side: CGFloat) -> Film {
        let period = 3.0, fps = 30.0
        let frames = Int(period * fps)
        let swell = (0...frames).map { beat(Double($0 % frames) / fps) }
        let lines = (0..<3).map { i in
            swell.map { p in
                shape(i, radius: 36 + 7 * p, amplitude: 10 * (0.1 + 0.6 * p), loose: .pi, drift: settled,
                      travel: Double(i) * 0.9, side: side)
            }
        }
        return Film(lines: lines, duration: period, opacity: swell.map { 0.6 + 0.4 * $0 })
    }

    // MARK: Loading

    /// How long the three lines take to settle into one circle.
    private static let settling = 3.6

    /// As on the brand's "Watch it move" board. Three wavy lines draw themselves from the top, each a moment after
    /// the one before, turning clockwise, and settle into one full circle. Then, for as long as Shannon is still
    /// opening, the circle swells into the three lines and settles again.
    private static func loading(_ side: CGFloat) -> Film {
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
        return Film(lines: lines, duration: settling, then: then, growth: growth)
    }
}

/// Words beside the O, in its colors: blue for done, yellow for needs you, red to orange while it works, green
/// for what runs beside it.
extension VoiceRing.Mode {
    /// One of the O's colors, following the appearance (light or dark) it's drawn in.
    func ink(_ index: Int = 0) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let colors = VoiceRingFilm.colors(self, dark: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
            return colors[min(index, colors.count - 1)]
        })
    }

    /// Working: from the O's rose to its orange, left to right.
    var inkGradient: LinearGradient {
        LinearGradient(colors: [ink(2), ink(1)], startPoint: .leading, endPoint: .trailing)
    }
}
