import AppKit
import AtlastKit
import SwiftUI

/// The O: three thin lines (orange, peach and rose) on one circle, each rising and dipping like a voice. It
/// stands for what a chat is doing:
/// - working: the lines keep changing shape and their waves run clockwise, never still;
/// - needs you: yellow, swelling slowly once every 3 s while a ring ripples out, then resting;
/// - done: blue, settled, still;
/// - quiet: one grey circle;
/// - loading (the splash): three wavy lines draw themselves from the top and settle into one full circle, once.
///
/// Every frame is worked out ahead and played by Core Animation in the window server, as Pulse.swift's
/// animations are: the app isn't woken to draw. Frames are shared by every O of the same size and look.
/// With Reduce Motion on, a big O (the splash) holds still and only fades in. The small ones beside a chat's
/// name keep moving: they say whether it's working, as the system's own spinners do with Reduce Motion on.
struct VoiceRing: NSViewRepresentable {
    enum Mode: Hashable { case working, needsYou, done, quiet, loading }

    let mode: Mode
    /// Something still runs in the background (a shell Claude started): the O fades in and out.
    var fading = false

    func makeNSView(context: Context) -> VoiceRingView { VoiceRingView(mode: mode, fading: fading) }

    func updateNSView(_ view: VoiceRingView, context: Context) { view.show(mode, fading: fading) }
}

final class VoiceRingView: NSView {
    private var mode: VoiceRing.Mode
    private var fading: Bool
    private let lines = (0..<3).map { _ in CAShapeLayer() }
    private let ripple = CAShapeLayer()
    private var builtFor: (size: CGSize, mode: VoiceRing.Mode, fading: Bool, still: Bool, dark: Bool)?
    nonisolated(unsafe) private var motionObserver: NSObjectProtocol?

    init(mode: VoiceRing.Mode, fading: Bool) {
        self.mode = mode
        self.fading = fading
        super.init(frame: .zero)
        wantsLayer = true
        for layer in lines + [ripple] {
            layer.fillColor = nil
            layer.lineCap = .round
            layer.lineJoin = .round
            self.layer?.addSublayer(layer)
        }
        motionObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.rebuild(force: true) } }
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { if let motionObserver { NSWorkspace.shared.notificationCenter.removeObserver(motionObserver) } }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ mode: VoiceRing.Mode, fading: Bool) {
        guard mode != self.mode || fading != self.fading else { return }
        self.mode = mode
        self.fading = fading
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
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && side >= 40
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if !force, let b = builtFor, b.size == size, b.mode == mode, b.fading == fading, b.still == still, b.dark == dark { return }
        builtFor = (size, mode, fading, still, dark)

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
        let film = VoiceRingFilm.film(mode, side: side)
        let colors = VoiceRingFilm.colors(mode, dark: dark)
        let width = VoiceRingFilm.lineWidth(mode, side: side)
        let now = layer?.convertTime(CACurrentMediaTime(), from: nil) ?? 0

        for (i, layer) in lines.enumerated() {
            guard i < film.lines.count else { layer.path = nil; continue }
            let frames = film.lines[i]
            layer.strokeColor = colors[i % colors.count].cgColor
            layer.lineWidth = width
            layer.strokeEnd = 1
            // Still (Reduce Motion): the last frame, the settled one when there's an ending.
            layer.path = still || film.once ? frames.last : frames.first
            if !still, frames.count > 1 {
                let play = CAKeyframeAnimation(keyPath: "path")
                play.values = frames
                play.duration = film.duration
                play.calculationMode = .linear
                if film.once {
                    play.fillMode = .both
                    play.isRemovedOnCompletion = false
                    play.beginTime = now
                } else {
                    play.repeatCount = .infinity
                }
                layer.add(play, forKey: "shape")
            }
            if let grow = film.growth?[i], !still {
                let draw = CAKeyframeAnimation(keyPath: "strokeEnd")
                draw.values = grow
                draw.duration = film.duration
                draw.fillMode = .both
                draw.isRemovedOnCompletion = false
                draw.beginTime = now
                layer.add(draw, forKey: "draw")
            }
            if let glow = film.opacity {
                let beat = CAKeyframeAnimation(keyPath: "opacity")
                beat.values = still ? [1, 0.55, 1] : glow
                beat.duration = film.duration
                beat.repeatCount = .infinity
                layer.add(beat, forKey: "beat")
            } else if fading || (still && mode == .working) {
                layer.add(Self.fade(low: fading ? 0.35 : 0.5), forKey: "fade")
            } else if still && film.once {
                let show = CABasicAnimation(keyPath: "opacity")
                show.fromValue = 0
                show.toValue = 1
                show.duration = 0.6
                layer.add(show, forKey: "show")
            }
        }

        // Needs you: a ring leaves the O with each slow beat and fades.
        if mode == .needsYou && !still {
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

    private static func fade(low: Float) -> CABasicAnimation {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = low
        fade.duration = 0.8
        fade.autoreverses = true
        fade.repeatCount = .infinity
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return fade
    }
}

/// The frames of each O, in the layer's own points, worked out once per mode and size.
@MainActor
enum VoiceRingFilm {
    struct Film {
        /// For each line, its shape frame after frame, evenly spaced over `duration`.
        var lines: [[CGPath]]
        var duration: CFTimeInterval
        /// Plays once and holds its last frame (the splash); otherwise it loops, the last frame being the first.
        var once = false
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
        case .quiet: Film(lines: [[circle(radius: 36, side: side)]], duration: 1)
        case .loading: loading(side)
        }
        films[key] = film
        return film
    }

    static func lineWidth(_ mode: VoiceRing.Mode, side: CGFloat) -> CGFloat {
        side < 40 ? max(1.1, side * 0.09) : max(1.2, side * 0.015)
    }

    /// Orange, peach and rose when working; yellows when it needs you; blues when it's done.
    static func colors(_ mode: VoiceRing.Mode, dark: Bool) -> [NSColor] {
        let hex: [UInt32] = switch (mode, dark) {
        case (.working, true), (.loading, true): [0xD1684E, 0xF08A5D, 0xE0475B]
        case (.working, false), (.loading, false): [0xB5502E, 0xC9683A, 0xB2384A]
        case (.needsYou, true): [0xF2C14E, 0xF7D98A, 0xE8A33D]
        case (.needsYou, false): [0x9A6400, 0xB07A10, 0x875300]
        case (.done, true): [0x5B9FE6, 0x8EC0F5, 0x3F7BD9]
        case (.done, false): [0x0A6AD6, 0x3D86E0, 0x0A55B0]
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

    /// One line, in a 100 × 100 box scaled to `side`: a circle of `radius` whose waves (each `drift` big) are
    /// moved `travel` radians clockwise, and are biggest at the angle `loose`.
    static func shape(_ line: Int, radius: Double, amplitude: Double, loose: Double, drift: [Double], travel: Double,
                      side: CGFloat, from: Double = 0, closed: Bool = true, points: Int = 96) -> CGPath {
        let path = CGMutablePath()
        let unit = Double(side) / 100
        let count = closed ? points : points + 1
        for j in 0..<count {
            let t = from + 2 * .pi * Double(j) / Double(points)
            let near = pow((1 + cos(t - loose)) / 2, 1.4)
            let envelope = 0.3 + 0.7 * near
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

    /// Plays once, as long as the wordmark takes to be written under it: three wavy lines draw themselves from
    /// the top, turning clockwise, and settle into one full circle.
    private static func loading(_ side: CGFloat) -> Film {
        let length = LaunchSplash.writing, fps = 30.0, pace = length / 3.6
        let frames = Int(length * fps)
        func settle(_ time: Double) -> Double { let e = min(1, time / length); return e * e * (3 - 2 * e) }
        // How far the waves have travelled by then: they slow down as the circle settles.
        var travel = [0.0], loose = [Double.pi]
        for f in 1...frames {
            let calm = 1 - settle(Double(f) / fps)
            travel.append(travel[f - 1] + 1.9 / pace * calm / fps)
            loose.append(loose[f - 1] + 0.7 / pace * calm / fps)
        }
        let unit = Double(side) / 100
        let lines = (0..<3).map { i in
            (0...frames).map { f -> CGPath in
                let s = settle(Double(f) / fps), amplitude = 6 * pow(1 - s, 1.3)
                // From the top, drifting clockwise; one open line, so it can be drawn bit by bit.
                let from = -Double.pi / 2 + 0.9 * s, phase = travel[f] * (1 + Double(i) * 0.12)
                let path = CGMutablePath()
                for j in 0...180 {
                    let t = from + 2 * .pi * Double(j) / 180
                    let envelope = 0.25 + 0.75 * (1 + cos(t - loose[f])) / 2
                    let r = 36 + amplitude * envelope * sin(3 * t + 2 * .pi * Double(i) / 3 - phase)
                    let p = CGPoint(x: (50 + r * cos(t)) * unit, y: (50 - r * sin(t)) * unit)
                    if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                return path
            }
        }
        // Each line draws itself a moment after the one before.
        let growth = (0..<3).map { i in
            (0...frames).map { f -> Double in
                let g = min(1, max(0, (Double(f) / fps - Double(i) * 0.15 * pace) / (2.2 * pace)))
                return 1 - pow(1 - g, 3)
            }
        }
        return Film(lines: lines, duration: length, once: true, growth: growth)
    }
}
