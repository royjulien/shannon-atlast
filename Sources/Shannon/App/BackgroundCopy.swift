#if DEBUG
import AppKit

/// A copy being tested while you work in something else (SHANNON_BACKGROUND): every window it opens, its
/// panels, alerts and popovers too, stays under all other apps' windows, and it never becomes the active
/// app. Done on AppKit itself, so nothing in the app can forget to.
@MainActor
enum BackgroundCopy {
    nonisolated static let on = ProcessInfo.processInfo.environment["SHANNON_BACKGROUND"] != nil
    /// Under every normal window, above the desktop.
    nonisolated static let level = NSWindow.Level(-20)

    static func start() {
        guard on else { return }
        swap(NSWindow.self, #selector(setter: NSWindow.level), #selector(NSWindow.background_setLevel(_:)))
        swap(NSWindow.self, #selector(NSWindow.order(_:relativeTo:)), #selector(NSWindow.background_order(_:relativeTo:)))
        swap(NSWindow.self, #selector(NSWindow.orderFrontRegardless), #selector(NSWindow.background_orderFrontRegardless))
        swap(NSWindow.self, #selector(NSWindow.makeKeyAndOrderFront(_:)), #selector(NSWindow.background_makeKeyAndOrderFront(_:)))
        swap(NSApplication.self, #selector(NSApplication.activate as (NSApplication) -> () -> Void), #selector(NSApplication.background_activate))
        swap(NSApplication.self, #selector(NSApplication.activate(ignoringOtherApps:)), #selector(NSApplication.background_activateIgnoring(ignoringOtherApps:)))
        swap(NSApplication.self, #selector(NSApplication.requestUserAttention(_:)), #selector(NSApplication.background_requestUserAttention(_:)))
    }

    /// The view under a point, and what holds it, take a press though the window isn't in front (it never is):
    /// AppKit gives the first press on a window behind to the window alone, unless the view says otherwise.
    static func takesPress(at point: NSPoint, in window: NSWindow) {
        guard on else { return }
        let yes: @convention(block) (AnyObject, AnyObject?) -> Bool = { _, _ in true }
        var view = window.contentView?.superview?.hitTest(point)
        while let now = view {
            class_replaceMethod(type(of: now), #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(yes), "c@:@")
            view = now.superview
        }
    }

    private static func swap(_ type: AnyClass, _ a: Selector, _ b: Selector) {
        guard let a = class_getInstanceMethod(type, a), let b = class_getInstanceMethod(type, b) else {
            NSLog("Shannon: background mode couldn't take over %@", NSStringFromSelector(a))
            return
        }
        method_exchangeImplementations(a, b)
    }
}

extension NSWindow {
    @objc fileprivate func background_setLevel(_ level: NSWindow.Level) { background_setLevel(BackgroundCopy.level) }

    @objc fileprivate func background_order(_ place: NSWindow.OrderingMode, relativeTo other: Int) {
        // Out of Mission Control too: a window under all the others confuses it.
        if place != .out { level = BackgroundCopy.level; collectionBehavior.insert(.transient) }
        background_order(place, relativeTo: other)
    }

    @objc fileprivate func background_orderFrontRegardless() {
        level = BackgroundCopy.level
        background_orderFrontRegardless()
    }

    @objc fileprivate func background_makeKeyAndOrderFront(_ sender: Any?) {
        level = BackgroundCopy.level
        background_makeKeyAndOrderFront(sender)
    }
}

extension NSApplication {
    @objc fileprivate func background_activate() {}
    @objc fileprivate func background_activateIgnoring(ignoringOtherApps: Bool) {}
    @objc fileprivate func background_requestUserAttention(_ type: NSApplication.RequestUserAttentionType) -> Int { 0 }
}
#endif
