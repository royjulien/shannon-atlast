import AppKit
import SwiftUI

/// Animations that never stop while something works (a dot pulsing, a glyph turning), run by Core Animation
/// in the window server. Drawn with SwiftUI's TimelineView they woke the app 8 to 20 times a second each,
/// and every wake laid the whole window out again: a working ChatGPT tab cost a third of a CPU doing nothing.

/// A dot that fades in and out, about once every 1.6 s.
struct PulsingCircle: NSViewRepresentable {
    let color: NSColor
    /// The faintest it gets.
    var low: Float = 0.45

    func makeNSView(context: Context) -> LayerView {
        let view = LayerView()
        view.draw = { layer in
            layer.cornerRadius = min(layer.bounds.width, layer.bounds.height) / 2
            layer.backgroundColor = color.cgColor
        }
        view.animate = { layer in
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = low
            fade.duration = 0.785
            fade.autoreverses = true
            fade.repeatCount = .infinity
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "pulse")
        }
        return view
    }

    func updateNSView(_ view: LayerView, context: Context) {
        view.draw = { layer in
            layer.cornerRadius = min(layer.bounds.width, layer.bounds.height) / 2
            layer.backgroundColor = color.cgColor
        }
        view.redraw()
    }
}

/// A view with one layer that `draw` sets up (again when its size or the light or dark look changes) and
/// `animate` sets going, once it's in a window. Its own layer, not the view's, which AppKit lays out.
final class LayerView: NSView {
    var draw: (CALayer) -> Void = { _ in }
    var animate: (CALayer) -> Void = { _ in }
    private let content = CALayer()
    private var drawnSize = CGSize.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(content)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        content.contentsScale = window.backingScaleFactor
        place()
        redraw()
        content.removeAllAnimations()
        animate(content)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        redraw()
    }

    override func layout() {
        super.layout()
        place()
        if bounds.size != drawnSize { redraw() }
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.bounds = CGRect(origin: .zero, size: bounds.size)
        content.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    /// Colors resolved for this view's look (light or dark).
    func redraw() {
        drawnSize = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance { draw(content) }
        CATransaction.commit()
    }
}
