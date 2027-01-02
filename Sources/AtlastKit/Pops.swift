import AppKit
import SwiftUI

// What opens under a button (your profiles, what's playing, downloads, the message field's +): a card with a thin
// edge, drawn by the window itself over the chat and the page alike, the same everywhere.

/// The ones open, one per window at most.
@MainActor @Observable
public final class Pops {
    public static let shared = Pops()

    struct Pop: Identifiable {
        let id: UUID
        let window: ObjectIdentifier
        /// The button, from the window's top left.
        var button: CGRect
        let edge: VerticalEdge
        let align: HorizontalAlignment
        let width: CGFloat
        let gap: CGFloat
        var content: () -> AnyView
        let close: () -> Void
    }

    private(set) var open: [ObjectIdentifier: Pop] = [:]
    /// Where the card is drawn, from the window's top left: a press beside it closes it.
    @ObservationIgnored fileprivate var cards: [ObjectIdentifier: CGRect] = [:]
    @ObservationIgnored private var monitor: Any?

    func current(in window: NSWindow?) -> Pop? { window.flatMap { open[ObjectIdentifier($0)] } }

    fileprivate func show(_ pop: Pop) {
        let before = open[pop.window]
        open[pop.window] = pop
        if let before, before.id != pop.id { before.close() }
        watch()
    }

    fileprivate func hide(_ id: UUID) {
        for (window, pop) in open where pop.id == id { open[window] = nil; cards[window] = nil }
        if open.isEmpty, let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    }

    /// Closes the one open in a window.
    public func close(in window: NSWindow?) {
        guard let pop = current(in: window) else { return }
        hide(pop.id)
        pop.close()
    }

    /// A press anywhere else closes it, and still does what it does there. On its own button, the button closes it.
    private func watch() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
            let at = event.locationInWindow, window = event.window
            MainActor.assumeIsolated { Pops.shared.pressed(at, in: window) }
            return event
        }
    }

    private func pressed(_ at: NSPoint, in window: NSWindow?) {
        for (key, pop) in open {
            if let window, ObjectIdentifier(window) == key, let content = window.contentView {
                let point = CGPoint(x: at.x, y: content.bounds.height - at.y)
                if pop.button.contains(point) || cards[key]?.contains(point) == true { continue }
            }
            hide(pop.id)
            pop.close()
        }
    }
}

extension View {
    /// Opens `content` as a card at this view: under it, or over it with `from: .top`; its left or right edge
    /// (`align`) at this view's. Esc, a press elsewhere or another one opening closes it.
    public func pops<Content: View>(_ open: Binding<Bool>, width: CGFloat, from edge: VerticalEdge = .bottom, align: HorizontalAlignment = .leading,
                                    gap: CGFloat = 6, @ViewBuilder content: @escaping () -> Content) -> some View {
        background(PopButton(open: open, width: width, edge: edge, align: align, gap: gap, content: content))
    }
}

/// Tells the window where the button is.
private struct PopButton<Content: View>: NSViewRepresentable {
    @Binding var open: Bool
    let width: CGFloat
    let edge: VerticalEdge
    let align: HorizontalAlignment
    let gap: CGFloat
    let content: () -> Content

    func makeNSView(context: Context) -> Place { Place() }

    func updateNSView(_ view: Place, context: Context) {
        guard open else { return view.hide() }
        // What's around the button is around what it opens too: its browser, its colors.
        let around = context.environment, content = content
        view.show { [id = view.id, width, edge, align, gap, $open] window, button in
            Pops.Pop(id: id, window: ObjectIdentifier(window), button: button, edge: edge, align: align, width: width, gap: gap,
                     content: { AnyView(content().environment(\.self, around).environment(\.interfaceScale, 1).environment(\.isEnabled, true)) },
                     close: { $open.wrappedValue = false })
        }
    }

    static func dismantleNSView(_ view: Place, coordinator: ()) { view.hide() }

    final class Place: NSView {
        let id = UUID()
        private var make: ((NSWindow, CGRect) -> Pops.Pop)?
        private var shown = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ make: @escaping (NSWindow, CGRect) -> Pops.Pop) {
            self.make = make
            // Not in the middle of drawing: the window's own layer is drawn from what this changes.
            DispatchQueue.main.async { [weak self] in self?.put() }
        }

        private func put() {
            guard let make, let window, let content = window.contentView else { return }
            let frame = convert(bounds, to: nil)
            shown = true
            Pops.shared.show(make(window, CGRect(x: frame.minX, y: content.bounds.height - frame.maxY, width: frame.width, height: frame.height)))
        }

        func hide() {
            make = nil
            guard shown else { return }
            shown = false
            DispatchQueue.main.async { [id] in Pops.shared.hide(id) }
        }

        /// The button moved with the window's size: its card goes along.
        override func layout() {
            super.layout()
            if shown { DispatchQueue.main.async { [weak self] in self?.put() } }
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { hide() } }
    }
}

/// Draws a window's open card over everything in it. Once per window.
public struct PopLayer: View {
    @State private var window: NSWindow?
    private let pops = Pops.shared
    public init() {}

    public var body: some View {
        let pop = pops.current(in: window)
        GeometryReader { geo in
            if let pop {
                PopCard(pop: pop, room: geo.size)
                    .id(pop.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: UnitPoint(x: pop.button.midX / max(geo.size.width, 1), y: pop.button.midY / max(geo.size.height, 1)))))
            }
        }
        .animation(.easeOut(duration: 0.12), value: pop?.id)
        .background(WindowFinder { window = $0 }.allowsHitTesting(false))
        .allowsHitTesting(pop != nil)
        .ignoresSafeArea()
    }
}

private struct PopCard: View {
    let pop: Pops.Pop
    let room: CGSize
    private static let margin: CGFloat = 8
    /// More than fits: it scrolls.
    @State private var tall = false
    @State private var height: CGFloat = 0

    var body: some View {
        let wanted = pop.align == .trailing ? pop.button.maxX - pop.width : pop.button.minX
        let x = max(Self.margin, min(wanted, room.width - pop.width - Self.margin))
        let below = pop.edge == .bottom
        let y = pop.button.maxY + pop.gap
        let height = max(below ? room.height - y - Self.margin : pop.button.minY - pop.gap - Self.margin, 80)
        let shape = RoundedRectangle(cornerRadius: Look.menu, style: .continuous)
        Group {
            if tall { ScrollView { inside(height) }.clipShape(shape) } else { inside(height) }
        }
            .frame(width: pop.width, alignment: .leading)
            .background(shape.fill(.look(Look.card)).shadow(color: .black.opacity(0.35), radius: 25, y: 12))
            .overlay(shape.strokeBorder(.look(Look.fieldEdge)))
            .contentShape(.rect)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Pops.shared.cards[pop.window] = $0 }
            .background(EscapeKey { Pops.shared.close(in: NSApp.windows.first { ObjectIdentifier($0) == pop.window }) })
            .accessibilityElement(children: .contain)
            .frame(height: height, alignment: below ? .top : .bottom)
            .offset(x: x, y: below ? y : Self.margin)
    }

    private func inside(_ room: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) { pop.content() }
            .padding(6)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0; if (height > room) != tall { tall = height > room } }
            .onChange(of: room) { if (height > room) != tall { tall = height > room } }
    }
}
