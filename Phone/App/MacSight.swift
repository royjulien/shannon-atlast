import SwiftUI

/// The page you opened as your Mac sees it: its latest picture, and what you touched that the Mac hasn't done yet.
@MainActor @Observable
final class MacSight {
    private(set) var wanted: Sight.Wanted?
    private(set) var state: Sight.State?
    /// Its pieces, drawn once.
    struct Drawn { let load: Int64, width: Double, pieces: [(height: Double, image: UIImage)]; let number: Int }
    private(set) var drawn: Drawn?
    private var touches = Sight.Touches()
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var newest: Int64 = 0

    /// The Mac still has something to do for it.
    var isBusy: Bool { wanted != nil && (state?.isLoading != false || !touches.all.isEmpty) }

    /// What to tell the Mac of it.
    var asked: Sight.Wanted? { var asked = wanted; asked?.touches = touches.all; return asked }

    func open(_ address: String, chat: UUID?, size: CGSize, isWide: Bool) {
        close()
        wanted = .init(id: UUID(), address: address, chat: chat, width: Int(size.width), height: Int(size.height), isWide: isWide)
    }

    /// The phone was turned, or it's wanted as on a computer. True when the Mac has to hear of it.
    func fit(_ size: CGSize, isWide: Bool) -> Bool {
        guard var new = wanted, new.width != Int(size.width) || new.isWide != isWide else { return false }
        (new.width, new.height, new.isWide) = (Int(size.width), Int(size.height), isWide)
        wanted = new
        return true
    }

    func close() {
        (wanted, state, drawn, touches) = (nil, nil, nil, .init())
    }

    /// False when there's no page to touch, or too much waits already.
    func touch(_ what: Sight.Touch.What) -> Bool {
        // Aimed at what you see, which can be older than what the Mac has.
        guard let load = drawn?.load ?? state?.load else { return false }
        return touches.add(what, on: load)
    }

    func take(_ new: Sight.State) {
        guard new.id == wanted?.id else { return }
        touches.heard(new.done)
        if state != new { state = new }
    }

    func take(_ number: Int64, _ open: @escaping @Sendable () -> Sight.View?) {
        guard wanted != nil else { return }
        let before = work
        work = Task {
            await before?.value
            guard number > newest else { return }
            let new = await Task.detached(priority: .userInitiated) { () -> (Sight.View, [(height: Double, image: UIImage)])? in
                guard let view = open(), !view.pieces.isEmpty else { return nil }
                return (view, view.pieces.compactMap { piece in UIImage(data: piece.data).map { (piece.height, $0.preparingForDisplay() ?? $0) } })
            }.value
            guard let (view, pieces) = new, view.id == wanted?.id else { return }
            newest = number
            drawn = Drawn(load: view.load, width: view.width, pieces: pieces, number: (drawn?.number ?? 0) + 1)
        }
    }
}

/// The page's picture: it scrolls and gets bigger as a page does, and a tap goes to the Mac.
struct SightView: UIViewRepresentable {
    let drawn: MacSight.Drawn
    let place: Sight.Spot?
    let tap: (Double, Double) -> Void

    func makeCoordinator() -> Keeper { Keeper() }

    func makeUIView(context: Context) -> Scroller {
        let view = Scroller()
        view.delegate = context.coordinator
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Keeper.tapped)))
        return view
    }

    func updateUIView(_ view: Scroller, context: Context) {
        context.coordinator.tap = tap
        view.show(drawn)
        view.go(to: place, on: drawn)
    }

    @MainActor final class Keeper: NSObject, UIScrollViewDelegate {
        var tap: (Double, Double) -> Void = { _, _ in }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { (scrollView as? Scroller)?.page }
        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? Scroller else { return }
            let at = gesture.location(in: view.page)
            guard view.page.bounds.contains(at) else { return }
            view.mark(at)
            tap(at.x, at.y)
        }
    }

    final class Scroller: UIScrollView {
        /// In the page's own points; zoomed to the phone's width.
        let page = UIView()
        private var pieces: [UIImageView] = []
        private var drawn: MacSight.Drawn?
        private var fitted = CGFloat.zero
        private var went = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            alwaysBounceVertical = true
            contentInsetAdjustmentBehavior = .never
            page.layer.anchorPoint = .zero
            addSubview(page)
            isAccessibilityElement = true
            accessibilityLabel = "A picture of the page, from your Mac"
            accessibilityTraits = [.image, .allowsDirectInteraction]
        }
        required init?(coder: NSCoder) { fatalError() }

        func show(_ new: MacSight.Drawn) {
            guard new.number != drawn?.number || new.load != drawn?.load else { return }
            let isOther = new.load != drawn?.load, isWider = new.width != drawn?.width
            drawn = new
            while pieces.count > new.pieces.count { pieces.removeLast().removeFromSuperview() }
            while pieces.count < new.pieces.count { let view = UIImageView(); view.contentMode = .scaleToFill; page.addSubview(view); pieces.append(view) }
            var y = 0.0
            for (view, piece) in zip(pieces, new.pieces) {
                view.image = piece.image
                view.frame = CGRect(x: 0, y: y, width: new.width, height: piece.height)
                y += piece.height
            }
            page.bounds = CGRect(x: 0, y: 0, width: new.width, height: y)
            if isWider { fitted = 0 }
            fit()
            contentSize = CGSize(width: page.bounds.width * zoomScale, height: page.bounds.height * zoomScale)
            if isOther { setContentOffset(.zero, animated: false); went = 0 }
        }

        /// What you touched led there: once for each touch.
        func go(to spot: Sight.Spot?, on drawn: MacSight.Drawn) {
            guard let spot, spot.touch != went, bounds.height > 0 else { return }
            went = spot.touch
            let most = max(0, contentSize.height - bounds.height), y = min(max(0, spot.y * zoomScale - 80), most)
            // It's in sight already.
            if y >= contentOffset.y - 1, spot.y * zoomScale < contentOffset.y + bounds.height * 0.6 { return }
            setContentOffset(CGPoint(x: contentOffset.x, y: y), animated: !UIAccessibility.isReduceMotionEnabled)
        }

        override func layoutSubviews() { super.layoutSubviews(); fit() }

        private func fit() {
            guard let drawn, drawn.width > 0, bounds.width > 0, fitted != bounds.width else { return }
            fitted = bounds.width
            let whole = bounds.width / drawn.width
            (minimumZoomScale, maximumZoomScale) = (whole, max(whole * 4, 2))
            zoomScale = whole
            page.frame.origin = .zero
            contentSize = CGSize(width: page.bounds.width * whole, height: page.bounds.height * whole)
        }

        /// Your finger was felt: the Mac takes a moment.
        func mark(_ at: CGPoint) {
            let size = 36 / zoomScale, dot = UIView(frame: CGRect(x: at.x - size / 2, y: at.y - size / 2, width: size, height: size))
            dot.backgroundColor = UIColor.gray.withAlphaComponent(0.45)
            dot.layer.cornerRadius = size / 2
            dot.isUserInteractionEnabled = false
            page.addSubview(dot)
            UIView.animate(withDuration: 0.5, delay: 0.15, options: .curveEaseOut) { dot.alpha = 0 } completion: { _ in dot.removeFromSuperview() }
        }
    }
}
