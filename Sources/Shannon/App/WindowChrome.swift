import AppKit
import SwiftUI

/// The top of the window: the row its buttons are in, with the sidebar's button and the views, or, Chrome-like,
/// with the web tabs.
enum WindowChrome {
    /// The band the window buttons sit in.
    static var bandHeight: CGFloat { BrowserVibe.current == .chrome ? 42 : 48 }
    /// From the window's top-left corner to the middle of the close button.
    static var buttonCenter: CGPoint { CGPoint(x: 24, y: BrowserVibe.current == .chrome ? 25 : 24) }
    static let buttonGap: CGFloat = 20
    /// Where the last of them ends.
    static let buttonsEnd: CGFloat = 70
}

/// Where the web tabs and the address sit (Settings → Appearance → Browser style).
enum BrowserVibe: String, CaseIterable {
    /// Everything on cards: the web tabs in the window's top row, the address on the page's card.
    case safari
    /// As Safari: the address in the window's top row, the tabs over the page. A page on its own fills the window
    /// and runs on under the sidebar.
    case safariFull
    /// As Chrome: the web tabs at the very top, one bar under them, then everything else, in one piece.
    case chrome

    var title: String {
        switch self {
        case .safari: "Cards"
        case .safariFull: "Safari-like"
        case .chrome: "Chrome-like"
        }
    }

    var help: String {
        switch self {
        case .safari: "Tabs at the top, the address on the page"
        case .safariFull: "The address at the top, tabs on the page"
        case .chrome: "Tabs at the very top, no gaps"
        }
    }

    static let key = "browserVibe"
    static let changed = Notification.Name("ShannonBrowserVibeChanged")
    static var current: BrowserVibe { current(in: .standard) }

    /// The style picked. With none picked yet, Cards on a new Shannon; one used before Cards was the usual keeps
    /// the style it had. Written down the first time, so it stays that way.
    static func current(in defaults: UserDefaults) -> BrowserVibe {
        if let picked = BrowserVibe(rawValue: defaults.string(forKey: key) ?? "") { return picked }
        let usual: BrowserVibe = defaults.bool(forKey: "featuresShown") ? .safariFull : .safari
        defaults.set(usual.rawValue, forKey: key)
        return usual
    }
}

/// Keeps the window buttons in their place (macOS puts them back on resize,
/// key changes and leaving full screen).
@MainActor
final class WindowButtonPlacer {
    private weak var window: NSWindow?
    private var observers: [NSObjectProtocol] = []

    init(window: NSWindow) {
        self.window = window
        let names: [Notification.Name] = [
            NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didExitFullScreenNotification,
            NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didDeminiaturizeNotification,
            NSWindow.didChangeOcclusionStateNotification,
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: BrowserVibe.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
            // Again once the new layout is in: that pass can put the buttons back where macOS has them.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self?.place() }
        })
        // macOS also moves them back without any of those events (a window opened behind another app),
        // in the middle of its own layout: put back as soon as that is over.
        if let close = window.standardWindowButton(.closeButton), let titlebar = close.superview, let container = titlebar.superview {
            for view in [close, titlebar, container] {
                view.postsFrameChangedNotifications = true
                observers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: nil) { [weak self] _ in
                    DispatchQueue.main.async { self?.place() }
                })
            }
        }
        place()
        DispatchQueue.main.async { [weak self] in self?.place() }
    }

    isolated deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func place() {
        guard let window, !window.styleMask.contains(.fullScreen),
              let close = window.standardWindowButton(.closeButton),
              let mini = window.standardWindowButton(.miniaturizeButton),
              let zoom = window.standardWindowButton(.zoomButton),
              let titlebar = close.superview, let container = titlebar.superview else { return }
        let height = WindowChrome.bandHeight
        let frame = NSRect(x: 0, y: window.frame.height - height, width: window.frame.width, height: height)
        if container.frame != frame { container.frame = frame }
        if titlebar.frame != container.bounds { titlebar.frame = container.bounds }
        let gap = WindowChrome.buttonGap
        for (index, button) in [close, mini, zoom].enumerated() {
            let origin = NSPoint(x: WindowChrome.buttonCenter.x - close.frame.width / 2 + CGFloat(index) * gap,
                                 y: height - WindowChrome.buttonCenter.y - button.frame.height / 2)
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
        }
    }
}

/// The band at the top of the window acts as its title bar: drag to move, double-click to zoom.
struct TitleBarArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { TitleBarView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class TitleBarView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize": window.miniaturize(nil)
                case "None", "Do Nothing": break
                default: window.zoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }
}
