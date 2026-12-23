import AppKit
import SwiftUI
import AtlastKit

/// What shows while Shannon opens again: the window at once, empty, the O drawing itself and settling into a
/// circle (VoiceRing), and under it the wordmark written in, letter after letter left to right, the orange
/// hairlines drawn through them; under that, what's still coming back.
/// It fades when every chat has started and every page on screen has loaded (AppModel.launching), or after a
/// few seconds whatever happens.
///
/// The writing is Core Animation's, played by the window server: opening a window's chats and pages keeps
/// the app busy for a moment, and a drawing the app redraws itself would stop there.
struct LaunchSplash: View {
    let windowID: UUID
    let model: AppModel
    @Environment(\.colorScheme) private var scheme

    /// How slowly the letters are written: 1 is the quickest that still reads as writing.
    static let pace = 1.5
    /// How long the writing takes; the window may open no earlier.
    static let writing: TimeInterval = 1.9 * pace

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            (dark ? Color(nsColor: NSColor(hex: 0x0B0A09)) : Color(nsColor: Look.chrome))
            GeometryReader { geo in
                // The O, and well under it the name, wider than it; all of it smaller in a small window.
                let scale = min(1, min(geo.size.width, geo.size.height) / 600), width = 288 * scale
                VStack(spacing: 0) {
                    VoiceRing(mode: .loading).frame(width: 168 * scale, height: 168 * scale)
                    WordmarkWriting(letters: dark ? NSColor(hex: 0xF3F1EF) : NSColor(hex: 0x1A1715), hairlines: NSColor(hex: 0xD97757))
                        .frame(width: width, height: width * Wordmark.viewBox.height / Wordmark.viewBox.width)
                        .padding(.top, 48 * scale)
                    LaunchProgress(progress: model.launchProgress(of: windowID), dark: dark)
                        .padding(.top, 40 * scale)
                }
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shannon Atlast is opening")
    }
}

/// What's still opening, in words, over a hairline that fills as it comes back. Nothing when nothing's waited for.
private struct LaunchProgress: View {
    let progress: AppModel.LaunchProgress
    let dark: Bool

    var body: some View {
        let ink = dark ? Color(nsColor: NSColor(hex: 0xF3F1EF)) : Color(nsColor: NSColor(hex: 0x1A1715))
        VStack(spacing: 16) {
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.12))
                Capsule().fill(Color(nsColor: NSColor(hex: 0xD97757)))
                    .frame(width: 144 * progress.fraction)
                    .animation(.easeOut(duration: 0.3), value: progress.fraction)
            }
            .frame(width: 144, height: 2)
            Text(progress.words).font(.system(size: 16)).foregroundStyle(ink.opacity(0.55)).monospacedDigit()
                .contentTransition(.numericText())
        }
        .opacity(progress.total == 0 ? 0 : 1)
    }
}

/// The wordmark being written, in layers the window server animates.
private struct WordmarkWriting: NSViewRepresentable {
    let letters: NSColor
    let hairlines: NSColor

    func makeNSView(context: Context) -> WritingView { WritingView(letters: letters, hairlines: hairlines) }
    func updateNSView(_ view: WritingView, context: Context) {}
}

private final class WritingView: NSView {
    private let letters: NSColor
    private let hairlines: NSColor
    private var builtFor: CGSize = .zero

    init(letters: NSColor, hairlines: NSColor) {
        self.letters = letters
        self.hairlines = hairlines
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        // Once, at the size it opens at: a window being resized as it opens doesn't start it again.
        guard builtFor == .zero, bounds.width > 1, let root = layer else { return }
        builtFor = bounds.size
        build(in: root, size: bounds.size)
    }

    private func build(in root: CALayer, size: CGSize) {
        let shapes = WordmarkShapes.shared
        let scale = size.width / Wordmark.viewBox.width
        // The wordmark's own units (y down) to the layer's (y up).
        var place = CGAffineTransform(translationX: 0, y: size.height).scaledBy(x: scale, y: -scale)
            .translatedBy(x: -Wordmark.viewBox.x, y: -Wordmark.viewBox.y)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        func animate(_ layer: CALayer, _ key: String, from: Any, to: Any, at begin: Double, for duration: Double,
                     timing: CAMediaTimingFunctionName = .easeInEaseOut) {
            let a = CABasicAnimation(keyPath: key)
            a.fromValue = from
            a.toValue = to
            a.beginTime = begin * LaunchSplash.pace
            a.duration = duration * LaunchSplash.pace
            a.fillMode = .backwards
            a.timingFunction = CAMediaTimingFunction(name: timing)
            layer.setValue(to, forKeyPath: key)
            // In a group, so its wait counts from the moment it's really on screen, as the O's does.
            let whole = CAAnimationGroup()
            whole.animations = [a]
            whole.duration = LaunchSplash.writing
            layer.add(whole, forKey: key)
        }

        // Each letter: its outline drawn as a pen would, then it fills in. They start left to right.
        for glyph in shapes.glyphs {
            guard let path = glyph.path.cgPath.copy(using: &place) else { continue }
            let begin = 0.05 + glyph.position * 0.95
            let fill = CAShapeLayer()
            fill.path = path
            fill.fillColor = letters.cgColor
            fill.strokeColor = nil
            root.addSublayer(fill)
            animate(fill, "opacity", from: 0, to: 1, at: begin + 0.35, for: 0.4)

            let pen = CAShapeLayer()
            pen.path = path
            pen.fillColor = nil
            pen.strokeColor = letters.cgColor
            pen.lineWidth = 0.8
            pen.lineCap = .round
            pen.lineJoin = .round
            root.addSublayer(pen)
            animate(pen, "strokeEnd", from: 0, to: 1, at: begin, for: 0.55, timing: .easeOut)
            animate(pen, "opacity", from: 1, to: 0, at: begin + 0.35, for: 0.4)
        }

        // The hairlines follow behind the letters, left to right, with a soft leading edge.
        guard let swashPath = shapes.swash.cgPath.copy(using: &place) else { return }
        let swash = CAShapeLayer()
        swash.path = swashPath
        swash.fillColor = hairlines.cgColor
        swash.frame = CGRect(origin: .zero, size: size)
        let edge = size.width * 0.08
        let mask = CAGradientLayer()
        mask.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        mask.locations = [0, NSNumber(value: Double(size.width / (size.width + edge))), 1]
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.anchorPoint = CGPoint(x: 0, y: 0.5)
        mask.bounds = CGRect(x: 0, y: 0, width: size.width + edge, height: size.height)
        mask.position = CGPoint(x: 0, y: size.height / 2)
        swash.mask = mask
        root.addSublayer(swash)
        animate(mask, "position.x", from: -(size.width + edge), to: 0, at: 0.45, for: 1.35, timing: .linear)
    }
}

/// The wordmark's shapes, read once: each letter on its own, in the order they're written.
@MainActor
final class WordmarkShapes {
    static let shared = WordmarkShapes()

    struct Glyph { let path: Path; let position: Double }
    let glyphs: [Glyph]
    let swash: Path

    private init() {
        swash = SVGPath.parse(Wordmark.swash)
        // The letters' outlines, inner shapes (the hole of an O or an A) kept with the letter around them.
        let parts = SVGPath.subpaths(Wordmark.letters)
        var letters: [(box: CGRect, path: Path)] = []
        for part in parts.map(SVGPath.parse) {
            let box = part.boundingRect
            if let i = letters.firstIndex(where: { $0.box.contains(box) }) {
                letters[i].path.addPath(part)
            } else {
                letters.append((box, part))
            }
        }
        let minX = Wordmark.viewBox.x, width = Wordmark.viewBox.width
        glyphs = letters.sorted { $0.box.minX < $1.box.minX }
            .map { Glyph(path: $0.path, position: ($0.box.minX - minX) / width) }
    }
}

/// Enough of SVG's path language for the wordmark: M, L, H, V, Q, C and Z, absolute, with the repeats a
/// command's numbers can carry.
enum SVGPath {
    /// "M… Z M… Z" → each "M… Z" on its own.
    static func subpaths(_ d: String) -> [String] {
        var out: [String] = [], current = ""
        for ch in d {
            if ch == "M", !current.trimmingCharacters(in: .whitespaces).isEmpty { out.append(current); current = "" }
            current.append(ch)
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { out.append(current) }
        return out
    }

    static func parse(_ d: String) -> Path {
        var path = Path()
        var command: Character = "M"
        var numbers: [Double] = []
        var point = CGPoint.zero
        func flush() {
            var i = 0
            func take(_ n: Int) -> [Double]? {
                guard i + n <= numbers.count else { return nil }
                defer { i += n }
                return Array(numbers[i..<(i + n)])
            }
            switch command {
            case "M":
                guard let p = take(2) else { break }
                point = CGPoint(x: p[0], y: p[1]); path.move(to: point)
                while let p = take(2) { point = CGPoint(x: p[0], y: p[1]); path.addLine(to: point) }
            case "L":
                while let p = take(2) { point = CGPoint(x: p[0], y: p[1]); path.addLine(to: point) }
            case "H":
                while let p = take(1) { point = CGPoint(x: p[0], y: point.y); path.addLine(to: point) }
            case "V":
                while let p = take(1) { point = CGPoint(x: point.x, y: p[0]); path.addLine(to: point) }
            case "Q":
                while let p = take(4) {
                    point = CGPoint(x: p[2], y: p[3])
                    path.addQuadCurve(to: point, control: CGPoint(x: p[0], y: p[1]))
                }
            case "C":
                while let p = take(6) {
                    point = CGPoint(x: p[4], y: p[5])
                    path.addCurve(to: point, control1: CGPoint(x: p[0], y: p[1]), control2: CGPoint(x: p[2], y: p[3]))
                }
            case "Z":
                path.closeSubpath()
            default: break
            }
            numbers.removeAll(keepingCapacity: true)
        }
        var token = ""
        func endNumber() { if let v = Double(token) { numbers.append(v) }; token = "" }
        for ch in d {
            if ch.isLetter, ch != "e" {
                endNumber(); flush(); command = ch
                if ch == "Z" { flush() }
            } else if ch == " " || ch == "," {
                endNumber()
            } else if ch == "-", !token.isEmpty, token.last != "e" {
                endNumber(); token = "-"
            } else {
                token.append(ch)
            }
        }
        endNumber(); flush()
        return path
    }
}
