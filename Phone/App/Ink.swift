import SwiftUI

/// The Mac app's colors (AtlastKit/Look.swift), each with one meaning, on a black or a light page.
enum Ink {
    /// The page, what sits on it, and what sits on that.
    static let page = pair(0x000000, 0xF6F3F0), card = pair(0x151311, 0xFFFFFF), raised = pair(0x211E1B, 0xEBE6E1)
    static let line = pair(0x2C2926, 0xDDD7D1), edge = pair(0x45403B, 0xC4BDB6)
    /// The bar of the places, the one you're in, and a sheet over the page.
    static let bar = pair(0x1C1A18, 0xFFFFFF), chosen = pair(0x37322E, 0xEBE6E1), sheet = pair(0x0E0D0C, 0xF6F3F0)
    static let text = pair(0xF3F1EF, 0x1A1715), muted = pair(0xADA69F, 0x5C554E), faint = pair(0x968F88, 0x6B645D)
    /// The button that matters, and its words.
    static let main = text, mainInk = pair(0x0B0A09, 0xFFFFFF)
    static let needsYou = pair(0xF2C14E, 0x8A5A00), needsBox = pair(0x231C0B, 0xFFF6DF), needsEdge = pair(0x4A3B14, 0xE8D5A3)
    static let done = pair(0x5B9FE6, 0x0A5FC0), running = pair(0x4FD1A5, 0x0F7D62), danger = pair(0xFF8F86, 0xB3261E), work = pair(0xF08A5D, 0xB5502E)

    static func pair(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    /// Titles, in the brand's own letters, growing with the text size you chose.
    static func title(_ size: CGFloat, _ style: Font.TextStyle = .title2) -> Font { .custom("JostRoman-SemiBold", size: size, relativeTo: style) }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// The button that matters in a place, or another beside it. As tall as a thumb needs.
struct WideButton: ButtonStyle {
    var isMain = false
    var height: CGFloat = 50
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(isMain ? .semibold : .medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(isMain ? Ink.mainInk : Ink.text)
            .padding(.horizontal, 14).padding(.vertical, min(12, (height - 20) / 2))
            .frame(maxWidth: .infinity, minHeight: height)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(isMain ? Ink.main : .clear))
            .overlay { if !isMain { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.edge) } }
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect)
    }
}

/// A chat's circle, as on the Mac.
struct VoiceRing: UIViewRepresentable {
    enum Mode: Hashable, Sendable { case working, needsYou, done, background, quiet, secret, loading }
    let mode: Mode
    /// Something still runs beside the chat; an AI's mark sits inside.
    var turning = false, hollow = false

    init(mode: Mode) { self.mode = mode }
    init(_ state: ChatState, turning: Bool = false, hollow: Bool = false) {
        (self.turning, self.hollow) = (turning, hollow)
        mode = switch state { case .quiet: .quiet; case .background: .background; case .working: .working; case .done: .done; case .needsYou: .needsYou }
    }

    func makeUIView(context: Context) -> RingView { RingView() }
    func updateUIView(_ view: RingView, context: Context) { view.show(mode, turning: turning, hollow: hollow) }

    final class RingView: UIView {
        private var mode = Mode.quiet, turning = false, hollow = false
        func show(_ mode: Mode, turning: Bool, hollow: Bool) {
            guard (mode, turning, hollow) != (self.mode, self.turning, self.hollow) else { return }
            (self.mode, self.turning, self.hollow) = (mode, turning, hollow)
            draw(force: true)
        }
        private let root = CALayer()
        private var drawn = CGSize.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            // Drawn as on the Mac, where up is up.
            root.isGeometryFlipped = true
            layer.addSublayer(root)
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: RingView, _: UITraitCollection) in view.draw(force: true) }
            // iOS stops every animation when the app is left.
            NotificationCenter.default.addObserver(self, selector: #selector(back), name: UIApplication.willEnterForegroundNotification, object: nil)
        }
        required init?(coder: NSCoder) { fatalError() }

        @objc private func back() { draw(force: true) }
        override func layoutSubviews() { super.layoutSubviews(); draw(force: false) }
        override func didMoveToWindow() { super.didMoveToWindow(); draw(force: true) }

        private func draw(force: Bool) {
            guard window != nil, bounds.width > 1, bounds.height > 1, force || drawn != bounds.size else { return }
            drawn = bounds.size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            root.frame = bounds
            VoiceRingDrawing(mode: mode, turning: turning, hollow: hollow, dark: traitCollection.userInterfaceStyle == .dark).draw(on: root, in: bounds, scale: traitCollection.displayScale)
            CATransaction.commit()
        }
    }
}

extension ChatState {
    /// For VoiceOver, which can't see the circle.
    var words: String {
        switch self { case .quiet: "Free"; case .background: "Something still runs"; case .working: "Working"; case .done: "Done, not read"; case .needsYou: "Needs you" }
    }
}
