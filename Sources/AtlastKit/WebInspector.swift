import AppKit
import SwiftUI
import WebKit

/// WebKit's own Web Inspector, as Safari has it: Elements (with picking an element on the page, ⇧⌘C, its tag,
/// classes and size shown as you hover), Console, Network and Storage, docked in the window beside the page.
/// WebKit has it for every page; its controls aren't public API, so each step checks it's there first and
/// does nothing if a later macOS renames it.
@MainActor public enum WebInspector {
    public enum Part: Sendable { case toggle, pickElement, console }

    /// On for a page's settings: the inspector, and "Inspect Element" in its right-click menu.
    static func enable(_ preferences: WKPreferences) {
        let key = "developerExtrasEnabled"
        if preferences.responds(to: NSSelectorFromString("_setDeveloperExtrasEnabled:")) { preferences.setValue(true, forKey: key) }
    }

    static func show(_ part: Part, for page: WKWebView) {
        guard let inspector = inspector(of: page) else { return }
        let visible = flag(inspector, "visible")
        switch part {
        case .toggle:
            if visible { call(inspector, "close") } else { open(inspector) }
        case .pickElement:
            if !visible { open(inspector) }
            call(inspector, "toggleElementSelection")
        case .console:
            if !visible { open(inspector) }
            call(inspector, "showConsole")
        }
    }

    /// Per page, the room its docked inspector takes on each side of it.
    @Observable final class Room {
        var byPage: [ObjectIdentifier: EdgeInsets] = [:]
        /// The same, unobserved: compared here without the view that measures (the page's own, as it's laid
        /// out) coming to depend on it, and being laid out again by its own measuring, without end.
        @ObservationIgnored var known: [ObjectIdentifier: EdgeInsets] = [:]
    }
    static let room = Room()

    static func setRoom(_ now: EdgeInsets, for page: WKWebView) {
        let key = ObjectIdentifier(page)
        guard (room.known[key] ?? .init()) != now else { return }
        let value = now == .init() ? nil : now
        room.known[key] = value
        // After this layout pass, not in it.
        DispatchQueue.main.async { room.byPage[key] = value }
        if value != nil { makeGap(for: page) }
    }

    static func room(for page: WKWebView) -> EdgeInsets { room.byPage[ObjectIdentifier(page)] ?? .init() }

    /// Between the page and its inspector, as between the other cards. WebKit puts the two edge to edge and would
    /// put them back if either was moved, so the inspector's own page leaves this much empty on that side, and the
    /// window's ground is drawn over it (InspectorCard). Its handle covers that too, so the gap is what you drag.
    public nonisolated static let gap: CGFloat = 8

    private static func makeGap(for page: WKWebView) {
        Task { @MainActor [weak page] in
            let css = """
            (() => { if (!document.body || !document.getElementById('main')) return false;
              if (document.getElementById('beside')) return true;
              const style = document.createElement('style'); style.id = 'beside';
              const gap = \(Int(gap)), wide = gap + 5;
              style.textContent = `
                body.docked { border: 0 !important; overflow: visible !important }
                body.docked.right { left: ${gap}px !important; right: 0 !important; width: auto !important }
                body.docked.right #docked-resizer { left: ${-gap}px !important; right: auto !important; width: ${wide}px !important }
                body.docked.left { right: ${gap}px !important; left: 0 !important; width: auto !important }
                body.docked.left #docked-resizer { right: ${-gap}px !important; left: auto !important; width: ${wide}px !important }
                body.docked.bottom { top: ${gap}px !important; bottom: 0 !important; height: auto !important }
                body.docked.bottom #docked-resizer { top: ${-gap}px !important; bottom: auto !important; height: ${wide}px !important }`;
              document.head.append(style); window.dispatchEvent(new Event('resize')); return true })()
            """
            for _ in 0..<40 {
                guard let page, let ui = dockedView(of: page) as? WKWebView else { return }
                if (try? await ui.evaluateJavaScript(css)) as? Bool == true { return }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    /// The page's inspector when it's docked (not in a window of its own): beside the page, or left behind
    /// where the page was, or out of the window with a tab that went out of sight.
    static func dockedView(of page: WKWebView) -> NSView? {
        guard let inspector = inspector(of: page), flag(inspector, "visible") else { return nil }
        let selector = NSSelectorFromString("inspectorWebView")
        guard inspector.responds(to: selector), let view = inspector.perform(selector)?.takeUnretainedValue() as? NSView else { return nil }
        guard view.superview == nil || view.superview is WebContainer else { return nil }
        return view
    }

    /// The page and its docked inspector side by side in `bounds`, on the side WebKit docked it (its
    /// autoresizing says which), the inspector as wide or tall as it was, leaving the page at least a third.
    static func layOut(page: NSView, inspector: NSView, in bounds: NSRect) {
        let mask = inspector.autoresizingMask
        if mask.contains(.minXMargin) || mask.contains(.maxXMargin) {
            let width = min(inspector.frame.width, (bounds.width * 2 / 3).rounded())
            let right = mask.contains(.minXMargin)
            inspector.frame = NSRect(x: right ? bounds.width - width : 0, y: 0, width: width, height: bounds.height)
            page.frame = NSRect(x: right ? 0 : width, y: 0, width: bounds.width - width, height: bounds.height)
        } else {
            let height = min(inspector.frame.height, (bounds.height * 2 / 3).rounded())
            inspector.frame = NSRect(x: 0, y: 0, width: bounds.width, height: height)
            page.frame = NSRect(x: 0, y: height, width: bounds.width, height: bounds.height - height)
        }
    }

    /// A view WebKit put beside the page for its docked inspector.
    static func isInspectorView(_ view: NSView) -> Bool { String(describing: type(of: view)).contains("Inspector") }

    /// Whether the page's inspector is up.
    public static func isVisible(for page: WKWebView) -> Bool { inspector(of: page).map { flag($0, "visible") } ?? false }

    /// WebKit keeps the inspector's place in the app's defaults: on the right, as Chrome docks it, until you
    /// move it (the bottom would sit under the message field floating on the page).
    private static func dockRightFirstTime() {
        let prefix = "__WebInspectorPageGroupLevel1__.WebKit2"
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: prefix + "InspectorAttachmentSide") == nil || defaults.object(forKey: prefix + "InspectorStartsAttached") == nil else { return }
        defaults.set(1, forKey: prefix + "InspectorAttachmentSide")
        defaults.set(480, forKey: prefix + "InspectorAttachedWidth")
        defaults.set(true, forKey: prefix + "InspectorStartsAttached")
    }

    private static func open(_ inspector: NSObject) {
        dockRightFirstTime()
        // Docked in the window (WebKit's "starts attached"), as Chrome and Safari open it; its own buttons move
        // it to the bottom or to a window of its own, and it opens that way after.
        call(inspector, "show")
    }

    private static func inspector(of page: WKWebView) -> NSObject? {
        let selector = NSSelectorFromString("_inspector")
        guard page.responds(to: selector) else { return nil }
        return page.perform(selector)?.takeUnretainedValue() as? NSObject
    }

    private static func call(_ object: NSObject, _ name: String) {
        let selector = NSSelectorFromString(name)
        if object.responds(to: selector) { _ = object.perform(selector) }
    }

    private static func flag(_ object: NSObject, _ key: String) -> Bool {
        let getter = NSSelectorFromString("is" + key.prefix(1).uppercased() + key.dropFirst())
        guard object.responds(to: getter) else { return false }
        return (object.value(forKey: key) as? Bool) ?? false
    }

    #if DEBUG
    /// The inspector's own page: where it is, and how much it shows.
    public static func debugState(of page: WKWebView, js: String? = nil) async -> String {
        guard let inspector = inspector(of: page) else { return "no inspector" }
        let selector = NSSelectorFromString("inspectorWebView")
        guard inspector.responds(to: selector), let ui = inspector.perform(selector)?.takeUnretainedValue() as? WKWebView else {
            return "visible \(flag(inspector, "visible")) connected \(flag(inspector, "connected")), no web view"
        }
        if let js { return ((try? await ui.evaluateJavaScript(js)) as? String) ?? "no answer" }
        let text = (try? await ui.evaluateJavaScript("document.body ? document.body.className + ' ' + getComputedStyle(document.body).padding + ' ' + document.body.innerText.slice(0, 300) : '-'")) as? String ?? "?"
        let around = (page.superview?.subviews ?? []).map { "\(type(of: $0)) \($0.frame) mask \($0.autoresizingMask.rawValue)" }.joined(separator: "; ")
        let home = "inspector in \(ui.superview.map { "\(type(of: $0)) same:\($0 === page.superview)" } ?? "nothing") window \(ui.window.map { "\(type(of: $0)) \($0.windowNumber)" } ?? "none") page window \(page.window?.windowNumber ?? -1)"
        return "\(home) || around: \(around) || visible \(flag(inspector, "visible")) frame \(ui.frame) url \(ui.url?.absoluteString ?? "-") loading \(ui.isLoading) text: \(text.replacingOccurrences(of: "\n", with: " | "))"
    }
    #endif
}
