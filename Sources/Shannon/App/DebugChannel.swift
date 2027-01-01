#if DEBUG
import AppKit
import AVKit
import SwiftUI
import UserNotifications
import WebKit
import SwiftTerm
import PhoneLink
import ShannonCore
import AtlastKit

/// UI state only the debug channel drives (a script can't hover).
@MainActor
@Observable
final class DebugUI {
    static let shared = DebugUI()
    var subagentPopover: String?
    /// Every edge you can drag, as if the pointer were on it.
    var edges = false
    /// On the screen, for what reads where the pointer is. Nil: where it really is.
    var pointer: NSPoint?
}

private func write(_ text: String, to path: String) { try? text.write(toFile: path, atomically: true, encoding: .utf8) }
private func write(_ lines: [String], to path: String) { write(lines.joined(separator: "\n"), to: path) }

func savePNG(_ picture: NSBitmapImageRep?, to path: String) {
    try? picture?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

/// A view as it draws itself.
@MainActor func drawing(of view: NSView) -> NSBitmapImageRep? {
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
    view.cacheDisplay(in: view.bounds, to: rep)
    return rep
}

@MainActor private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow, clicks: Int = 1, pressure: Float = 1) -> NSEvent? {
    NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: pressure)
}

@MainActor private func key(_ type: NSEvent.EventType, _ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = [],
                            repeating: Bool = false, in window: NSWindow) -> NSEvent? {
    NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                     context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: repeating, keyCode: code)
}

/// c=ctrl o=opt s=shift m=cmd
private func flags(_ letters: String) -> NSEvent.ModifierFlags {
    let keys: [Character: NSEvent.ModifierFlags] = ["c": .control, "o": .option, "s": .shift, "m": .command]
    return NSEvent.ModifierFlags(letters.compactMap { keys[$0] })
}

/// Through the real event queue.
@MainActor private func post(_ event: NSEvent?) { if let event { NSApp.postEvent(event, atStart: false) } }

/// The views of a kind inside another, front to back in its tree; not what's inside them.
@MainActor private func views<T: NSView>(_ kind: T.Type = T.self, in view: NSView) -> [T] {
    (view as? T).map { [$0] } ?? view.subviews.flatMap { views(kind, in: $0) }
}

private func kind(_ object: Any?) -> String { object.map { String(describing: type(of: $0)) } ?? "nil" }

private extension Array {
    /// Nil past its end.
    subscript(nth n: Int?) -> Element? { n.flatMap { indices.contains($0) ? self[$0] : nil } }
}

/// Dev-only remote control, enabled with SHANNON_DEBUG=1. Lets scripts
/// drive the app and snapshot windows without Screen Recording permission:
///
///   scripts/debug.sh snapshot /tmp/out.png
///   scripts/debug.sh newTab [end] | newTabInGroup | sidebar | restoreClip N | pasteClip N | group Name color | rename Title | collapse | select N
///   scripts/debug.sh type 'ls -la\n' | dump /tmp/layout.json | moveTabToNewWindow
///   scripts/debug.sh split [down] | closePane | focusPane next|prev|left|right|up|down
@MainActor
final class DebugChannel {
    /// The clipboard before a `drag`, put back by `pasteboard`.
    private static var savedClipboard: String?
    /// One channel per instance, so a test instance never receives commands meant for another.
    static var name: Notification.Name {
        let id = ProcessInfo.processInfo.environment["SHANNON_DEBUG_ID"] ?? "dev"
        return Notification.Name("com.julienroy.shannon.debug.\(id)")
    }
    private let model: AppModel
    private var debugWindows: [NSWindow] = []
    private weak var app: AppDelegate?

    init?(model: AppModel, app: AppDelegate) {
        guard ProcessInfo.processInfo.environment["SHANNON_DEBUG"] == "1" else { return nil }
        self.model = model
        self.app = app
        DistributedNotificationCenter.default().addObserver(
            forName: Self.name, object: nil, queue: .main
        ) { [weak self] note in
            let args = (note.object as? String ?? "").components(separatedBy: "\u{1F}")
            MainActor.assumeIsolated { self?.run(args) }
        }
        NSLog("Shannon: debug channel enabled")
    }

    private var keyWindowID: UUID? {
        (NSApp.keyWindow as? TerminalWindow)?.windowID ?? model.layout.windows.last?.id
    }

    private var activeTab: TerminalTab? { keyWindowID.flatMap { model.window($0)?.activeTab } }
    private var browser: AtlastWindow? { keyWindowID.map(model.atlast) }
    private var frontWindow: NSWindow? { NSApp.orderedWindows.first { $0 is TerminalWindow } }

    /// The window the view commands act on, for the mouse ones too.
    private var debugWindow: NSWindow? {
        keyWindowID.flatMap { model.nsWindow($0) } ?? NSApp.windows.first(where: { $0 is TerminalWindow })
    }

    private var filming = false

    private func holdQuit(_ held: Int, again: Int?) {
        guard let window = frontWindow else { return }
        @MainActor func send(_ type: NSEvent.EventType, repeating: Bool = false) { post(key(type, 12, "q", .command, repeating: repeating, in: window)) }
        @MainActor func press(_ ms: Int) async {
            QuitWatch.shared.pretendDown = true
            send(.keyDown)
            let end = ContinuousClock.now + .milliseconds(ms)
            while ContinuousClock.now < end {
                try? await Task.sleep(for: .milliseconds(min(90, max(1, ms))))
                if ContinuousClock.now < end { send(.keyDown, repeating: true) }
            }
            QuitWatch.shared.pretendDown = false
            send(.keyUp)
        }
        Task { @MainActor in
            await press(held)
            if let again { try? await Task.sleep(for: .milliseconds(again)); await press(80) }
        }
    }

    /// The mouse on a web tab, as macOS sends it, without moving yours.
    private func pullTab(_ steps: [String], window index: Int, tab: Int, group: Bool = false) {
        guard let id = model.layout.windows[nth: index]?.id else { return }
        let top = NSScreen.screens[0].frame.maxY
        guard let window = model.nsWindow(id), let start = group ? model.atlast(id).debugGroup(tab) : model.atlast(id).debugTab(tab) else { return DebugLog.write("pullTab: no tab \(tab) in \(index)") }
        let frame = window.frame
        var at = start
        // "behind" first: as on a window that isn't in front (only before any other press: a view that takes one keeps doing so).
        if steps.first != "behind" { BackgroundCopy.takesPress(at: NSPoint(x: start.x - frame.minX, y: start.y - frame.minY), in: window) }
        @MainActor func send(_ type: NSEvent.EventType, _ point: CGPoint) {
            AtlastWindow.debugPointer = point
            post(mouse(type, at: NSPoint(x: point.x - frame.minX, y: point.y - frame.minY), in: window))
        }
        Task { @MainActor in
            // The pointer comes over the tab first, as it always does.
            (window as? TerminalWindow)?.holdStill(at: NSPoint(x: at.x - frame.minX, y: at.y - frame.minY))
            try? await Task.sleep(for: .milliseconds(30))
            send(.leftMouseDown, at)
            @MainActor func glide(to end: CGPoint, _ count: Int = 6) async {
                let from = at
                for i in 1...count {
                    try? await Task.sleep(for: .milliseconds(16))
                    at = CGPoint(x: from.x + (end.x - from.x) * Double(i) / Double(count), y: from.y + (end.y - from.y) * Double(i) / Double(count))
                    send(.leftMouseDragged, at)
                }
            }
            for step in steps {
                let part = step.components(separatedBy: ":")
                switch part[0] {
                case "behind": break
                case "up":
                    try? await Task.sleep(for: .milliseconds(16))
                    send(.leftMouseUp, at)
                case "hold": try? await Task.sleep(for: .milliseconds(Int(part[1]) ?? 0))
                case "esc":
                    post(key(.keyDown, 53, "\u{1B}", in: window))
                    try? await Task.sleep(for: .milliseconds(16))
                case "close": model.atlast(id).selectTab(number: tab + 1); model.atlast(id).closeTab()
                case "shut": if let shut = model.layout.windows[nth: Int(part[1])] { model.nsWindow(shut.id)?.close() }
                case "strip":
                    guard let into = model.layout.windows[nth: Int(part[1])], let band = model.atlast(into.id).debugBand else { continue }
                    await glide(to: CGPoint(x: band.minX + band.width * (Double(part[2]) ?? 0.5), y: band.midY))
                default:
                    let n = step.drop { $0 == "+" }.split(separator: ",").compactMap { Double($0) }
                    guard n.count == 2 else { continue }
                    await glide(to: step.hasPrefix("+") ? CGPoint(x: at.x + n[0], y: at.y - n[1]) : CGPoint(x: n[0], y: top - n[1]))
                }
            }
            try? await Task.sleep(for: .milliseconds(60))
            AtlastWindow.debugPointer = nil
        }
    }

    private func run(_ args: [String]) {
        guard let cmd = args.first else { return }
        let a1 = args[nth: 1] ?? "", a2 = args[nth: 2] ?? ""
        switch cmd {
        case "snapshot":
            snapshot(to: a1, window: Int(a2) ?? 0)
        case "capture":
            capture(to: a1, window: a2 == "last" ? -1 : Int(a2) ?? 0)
        case "click", "move":
            // click|move <x> <y>: the mouse in the first window, in points from its top left.
            if let window = debugWindow, let x = Double(a1), let y = Double(a2) {
                let point = NSPoint(x: x, y: window.frame.height - y)
                for type in cmd == "click" ? [NSEvent.EventType.leftMouseDown, .leftMouseUp] : [.mouseMoved] { post(mouse(type, at: point, in: window)) }
            }
        case "goTo":
            // goTo <address>: in the first window's tab, as typed in its address field.
            if let w = keyWindowID { model.atlast(w).debugGo(a1) }
        case "button":
            // button <n> <x> <y>: another mouse button in the first window: 2 the wheel, 3 back, 4 forward.
            if let window = debugWindow, let n = Int64(a1), let x = Double(a2), let y = Double(args[nth: 3] ?? "") {
                for type in [NSEvent.EventType.otherMouseDown, .otherMouseUp] {
                    let event = mouse(type, at: NSPoint(x: x, y: window.frame.height - y), in: window)?.cgEvent
                    event?.setIntegerValueField(.mouseEventButtonNumber, value: n)
                    post(event.flatMap(NSEvent.init(cgEvent:)))
                }
            }
        case "openPage":
            // openPage <url>: a new web tab at that address, in the first window.
            if let w = keyWindowID, let url = URL(string: a1) { model.showPage(in: w); model.atlast(w).open(url) }
        case "pageMenu":
            // pageMenu <x> <y> <item> <path>: a right click in the page, in points from its top left, and that item of
            // its menu picked. The menu itself never shows; what it had is written down.
            if let window = debugWindow, let page = views(WKWebView.self, in: window.contentView!).first(where: { !$0.isHiddenOrHasHiddenAncestor }), let x = Double(a1), let y = Double(a2) {
                let wanted = args[nth: 3] ?? "", path = args[nth: 4] ?? ""
                let hook = #selector(NSView.willOpenMenu(_:with:))
                guard let method = class_getInstanceMethod(WKWebView.self, hook) else { return }
                let block: @convention(block) (NSView, NSMenu, NSEvent) -> Void = { _, menu, _ in
                    nonisolated(unsafe) let menu = menu
                    let items = menu.items
                    nonisolated(unsafe) let item = items.first { $0.title == wanted }
                    menu.removeAllItems()
                    try? items.map(\.title).joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
                    RunLoop.main.perform(inModes: [.common, .eventTracking]) {
                        // Even with nothing in it, a menu waits for a click until it's told to close.
                        MainActor.assumeIsolated {
                            menu.cancelTrackingWithoutAnimation()
                            if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
                        }
                    }
                }
                class_replaceMethod(WKWebView.self, hook, imp_implementationWithBlock(block), method_getTypeEncoding(method))
                let point = page.convert(NSPoint(x: x, y: page.isFlipped ? y : page.bounds.height - y), to: nil)
                if let down = mouse(.rightMouseDown, at: point, in: window) { page.rightMouseDown(with: down) }
                if let up = mouse(.rightMouseUp, at: point, in: window) { page.rightMouseUp(with: up) }
            }
        case "menuAt":
            // menuAt <x> <y> <path> [item]: what a right click there in the first window offers, and that item picked. It never shows.
            if let window = debugWindow, let x = Double(a1), let y = Double(a2) {
                let point = NSPoint(x: x, y: window.frame.height - y)
                guard let event = mouse(.rightMouseDown, at: point, in: window), let content = window.contentView else { return }
                var view = content.superview?.hitTest(point) ?? content.hitTest(point), menu: NSMenu?
                while let now = view, menu == nil { menu = now.menu(for: event); view = now.superview }
                if let menu { menu.delegate?.menuNeedsUpdate?(menu); menu.update() }
                write(menu?.items.map { $0.isSeparatorItem ? "-" : $0.title } ?? ["none"], to: args[nth: 3] ?? "")
                let wanted = args.dropFirst(4).joined(separator: " ")
                if !wanted.isEmpty, let menu, let i = menu.items.firstIndex(where: { $0.title == wanted }) { menu.performActionForItem(at: i) }
            }
        case "pageClick":
            // pageClick <x> <y>|space: a click in the page, in points from its top left, or the space bar, given to the page
            // itself (a window behind the others gives it neither).
            if let window = debugWindow, let page = views(WKWebView.self, in: window.contentView!).first(where: { !$0.isHiddenOrHasHiddenAncestor }) {
                if a1 == "space" {
                    if let down = key(.keyDown, 49, " ", [], in: window) { page.keyDown(with: down) }
                    if let up = key(.keyUp, 49, " ", [], in: window) { page.keyUp(with: up) }
                } else if let x = Double(a1), let y = Double(a2) {
                    let point = page.convert(NSPoint(x: x, y: page.isFlipped ? y : page.bounds.height - y), to: nil)
                    if let down = mouse(.leftMouseDown, at: point, in: window) { page.mouseDown(with: down) }
                    if let up = mouse(.leftMouseUp, at: point, in: window) { page.mouseUp(with: up) }
                }
            }
        case "pageType":
            // pageType <text>|down|return: keys pressed in the page itself, as a person types (its events are trusted).
            if let window = debugWindow, let page = views(WKWebView.self, in: window.contentView!).first(where: { !$0.isHiddenOrHasHiddenAncestor }) {
                window.makeFirstResponder(page)
                let named: [String: (UInt16, String)] = ["down": (125, String(UnicodeScalar(NSDownArrowFunctionKey)!)), "return": (36, "\r")]
                for (code, text) in named[a1].map({ [$0] }) ?? a1.map({ (UInt16(0), String($0)) }) {
                    if let down = key(.keyDown, code, text, code == 125 ? [.function, .numericPad] : [], in: window) { page.keyDown(with: down) }
                    if let up = key(.keyUp, code, text, [], in: window) { page.keyUp(with: up) }
                }
            }
        case "privateTab":
            // privateTab: as ⌥⌘N, in the first window.
            if let w = keyWindowID { model.showPage(in: w); model.atlast(w).newPrivateTab() }
        case "closeWebTab", "atlastClose":
            // closeWebTab: as ⌘W on a page, in the first window.
            browser?.closeTab()
        case "webTab":
            // webTab <n>: the window's nth web tab, as ⌘1…9 on a page.
            if let n = Int(a1) { browser?.selectTab(number: n) }
        case "inspector?":
            // inspector? <path> [js]: the active page's Web Inspector: shown or not, and what it shows.
            if let browser { Task { write(await browser.debugInspector(js: a2.isEmpty ? nil : a2), to: a1) } }
        case "comeForward":
            // comeForward <path>: what macOS tells an app as you switch to it, step by step, and how long each keeps
            // the main thread. Nothing comes to the front.
            if let window = debugWindow {
                var lines: [String] = []
                func time(_ name: String, _ work: () -> Void) {
                    let from = DispatchTime.now().uptimeNanoseconds; work()
                    lines.append(String(format: "%@ %.1f ms", name, Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6))
                }
                let settle = { window.layoutIfNeeded(); CATransaction.flush() }
                time("settled before", settle)
                time("will become active") { NotificationCenter.default.post(name: NSApplication.willBecomeActiveNotification, object: NSApp) }
                time("did become active") { NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp) }
                time("drawn after it", settle)
                time("window key") { window.becomeKey(); window.becomeMain() }
                time("drawn after it", settle)
                time("window not key") { window.resignKey(); window.resignMain() }
                time("drawn after it", settle)
                let from = DispatchTime.now().uptimeNanoseconds
                DispatchQueue.main.async {
                    lines.append(String(format: "what was queued %.1f ms", Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6))
                    write(lines, to: a1)
                }
            }
        case "asKey":
            // asKey: the first window goes on as if it had the keyboard and Shannon were in front, though it's behind:
            // what SwiftUI does only then (its own focus, for one) can be tested too.
            if let window = debugWindow {
                let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
                for name in ["isKeyWindow", "isMainWindow"] { class_replaceMethod(type(of: window), NSSelectorFromString(name), imp_implementationWithBlock(yes), "c@:") }
                class_replaceMethod(type(of: NSApp!), NSSelectorFromString("isActive"), imp_implementationWithBlock(yes), "c@:")
                NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
                window.becomeMain()
                window.becomeKey()
            }
        case "focus?":
            // focus? <path> <seconds>: each time the keyboard goes from one thing to another in the first window, and when.
            if let window = debugWindow {
                var lines: [String] = []
                let watch = window.observe(\.firstResponder, options: [.initial]) { window, _ in
                    lines.append(Date.now.formatted(date: .omitted, time: .standard) + " " + (window.firstResponder.map { "\(type(of: $0))" } ?? "nobody").prefix(90))
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + (Double(a2) ?? 10)) {
                    watch.invalidate()
                    write(lines, to: a1)
                }
            }
        case "watchers?":
            // watchers? <path> [on]: the views that follow the pointer over the window, front to back, and what they
            // follow; with on, the window asks for mouse moves first.
            if let window = debugWindow, let content = window.contentView {
                if a2 == "on" { window.acceptsMouseMovedEvents = true }
                var lines = ["active \(NSApp.isActive) key \(window.isKeyWindow) moves \(window.acceptsMouseMovedEvents)"]
                func walk(_ view: NSView, _ depth: Int) {
                    let name = "\(type(of: view))"
                    if !view.trackingAreas.isEmpty || depth < 2 {
                        lines.append(String(repeating: " ", count: depth) + name.prefix(60) + " \(view.convert(view.bounds, to: nil)) hidden \(view.isHiddenOrHasHiddenAncestor)"
                            + view.trackingAreas.map { " [options \($0.options.rawValue) rect \($0.rect) owner \($0.owner.map { "\(type(of: $0))".prefix(30) } ?? "none")]" }.joined())
                    }
                    view.subviews.reversed().forEach { walk($0, depth + 1) }
                }
                walk(content.superview ?? content, 0)
                write(lines, to: a1)
            }
        case "rest":
            // rest <x> <y>: the pointer at a point of the window (from its content's top left), as its own tracking
            // reports it (TerminalWindow.onPointer): in Stacked, on the edge of the card underneath, it comes up.
            if let w = keyWindowID, let x = Double(a1), let y = Double(a2) {
                model.pointer(at: CGPoint(x: x, y: y), in: w)
            }
        case "hit":
            // hit <x> <y> <path>: the views under a point of the first window.
            if let window = debugWindow, let x = Double(a1), let y = Double(a2), let path = args[nth: 3] {
                let view = window.contentView?.superview?.hitTest(NSPoint(x: x, y: window.frame.height - y))
                write(view?.upward.prefix(8).map { "\(type(of: $0)) \($0.frame) moves:\($0.mouseDownCanMoveWindow)" } ?? [], to: path)
            }
        case "wheel":
            // wheel <x> <y> <dy> [steps] [mouse]: scrolls at a point of the first window, in points from its top
            // left, as a trackpad does (a gesture in phases), or a mouse's wheel.
            if let window = debugWindow, let x = Double(a1), let y = Double(a2),
               let dy = Int32(args[nth: 3] ?? "-40") {
                let steps = args[nth: 4].flatMap(Int.init) ?? 10, mouse = args[nth: 5] == "mouse"
                let screen = window.convertPoint(toScreen: NSPoint(x: x, y: window.frame.height - y))
                let global = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y)
                for i in 0..<steps {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.016) {
                        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: mouse ? .line : .pixel, wheelCount: 1,
                                                  wheel1: mouse ? (dy < 0 ? -1 : 1) : dy, wheel2: 0, wheel3: 0) else { return }
                        event.location = global
                        if !mouse {
                            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : i == steps - 1 ? 4 : 2)
                        }
                        for field: UInt32 in [91, 92] { event.setIntegerValueField(CGEventField(rawValue: field)!, value: Int64(window.windowNumber)) }
                        if let ns = NSEvent(cgEvent: event) { window.sendEvent(ns) }
                    }
                }
            }
        case "dragMouse":
            // dragMouse <x1> <y1> <x2> <y2>: from one point to another, in steps, from the top left.
            let at = args.dropFirst().compactMap(Double.init)
            guard at.count == 4, let window = debugWindow else { return }
            let steps = 12
            // Straight to the view there: a window that's never in front swallows the press itself.
            let view = window.contentView?.superview?.hitTest(NSPoint(x: at[0], y: window.frame.height - at[1]))
            for i in -1...(steps + 1) {
                let t = Double(min(max(i, 0), steps)) / Double(steps)
                let point = NSPoint(x: at[0] + (at[2] - at[0]) * t, y: window.frame.height - (at[1] + (at[3] - at[1]) * t))
                let type: NSEvent.EventType = i == -1 ? .leftMouseDown : i > steps ? .leftMouseUp : .leftMouseDragged
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i + 1) * 0.03) {
                    guard let event = mouse(type, at: point, in: window) else { return }
                    switch type {
                    case .leftMouseDown: view?.mouseDown(with: event)
                    case .leftMouseUp: view?.mouseUp(with: event)
                    default: view?.mouseDragged(with: event)
                    }
                }
            }
        case "tap":
            // tap <x> <y> [count] [hold ms]: a click straight on the view there, held as long as a hand does.
            let at = args.dropFirst().compactMap(Double.init)
            guard at.count >= 2, let window = debugWindow else { return }
            let point = NSPoint(x: at[0], y: window.frame.height - at[1])
            let view = window.contentView?.superview?.hitTest(point)
            let hold = at.count > 3 ? at[3] / 1000 : 0.08
            for n in 1...Int(at.count > 2 ? at[2] : 1) {
                for down in [true, false] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(n - 1) * 0.16 + (down ? 0 : hold)) {
                        guard let event = mouse(down ? .leftMouseDown : .leftMouseUp, at: point, in: window, clicks: n) else { return }
                        if down { view?.mouseDown(with: event) } else { view?.mouseUp(with: event) }
                    }
                }
            }
        case "webTabs?":
            // webTabs? <path>: every window's web tabs, front first, and what's left of a drag.
            var lines = NSApp.orderedWindows.compactMap { $0 as? TerminalWindow }.filter(\.isVisible).map { window in
                "\(model.layout.windowIndex(window.windowID) ?? -1): \(model.window(window.windowID)?.tabs.count ?? 0) sessions \(model.view(of: window.windowID).rawValue) "
                    + "\(NSStringFromRect(window.frame)) alpha \(window.alphaValue) saved \(model.window(window.windowID)?.browserTabs ?? "-") "
                    + model.atlast(window.windowID).debugTabs + " title \(window.title)"
            }
            lines.append(AtlastWindow.debugTabsElsewhere + " windows \(model.layout.windows.count) kept \(NSApp.windows.count { $0 is TerminalWindow && !$0.isVisible })")
            write(lines, to: a1)
        case "pullTab":
            // pullTab <window> <tab> <step>…: a web tab dragged with the mouse, a step each 16 ms. Windows as in the
            // layout. Steps: "x,y" to a point on the screen (y down from the top); "+x,y" by that much; "strip:<window>:<share>"
            // to a window's row; "esc"; "close" the tab, "shut:<window>" a window meanwhile; "hold:<ms>"; "up" lets go.
            pullTab(args.dropFirst(3).map { $0 }, window: Int(a1) ?? 0, tab: Int(a2) ?? 0)
        case "pullGroup":
            // pullGroup <window> <group> <step>…: the same, by a group's label.
            pullTab(args.dropFirst(3).map { $0 }, window: Int(a1) ?? 0, tab: Int(a2) ?? 0, group: true)
        case "group":
            // group <window> <name> [<from> <to>]: those tabs in a new group; without them, folds or unfolds it.
            guard let w = model.layout.windows[nth: Int(a1)] else { return }
            if args.count > 4, let from = Int(args[3]), let to = Int(args[4]) { model.atlast(w.id).debugMakeGroup(a2, from, to) } else { model.atlast(w.id).debugFold(a2) }
        case "row?":
            // row? <path>: each window's row of tabs as it's drawn.
            write(model.layout.windows.map { model.atlast($0.id).debugRow }, to: a1)
        case "moveTab":
            // moveTab <window> <n> [other]: "Move Tab to New Window", or "to Other Window".
            if let w = model.layout.windows[nth: Int(a1)], let n = Int(a2), args.count > 3 { model.atlast(w.id).debugMoveToOtherWindow(n) }
            else if let w = model.layout.windows[nth: Int(a1)], let n = Int(a2) { model.atlast(w.id).debugMoveToNewWindow(n) }
        case "mode?":
            // mode? <path>: whether the first window shows the page or the chat, and its tabs.
            if let w = model.layout.windows.first {
                write("\(model.view(of: w.id).rawValue) active \(w.activeTab?.displayTitle ?? "-") of \(w.tabs.count) place \(model.place(of: w.id)?.rawValue ?? "-") profile \(model.atlast(w.id).homeProfileID)", to: a1)
            }
        case "cursor?":
            // cursor? <path> <x> <y>: the pointer moves there in the first window, as every view under it is told, those
            // that are covered too: what shape comes of it, who may choose it, and which pages are told to leave it.
            guard let window = debugWindow as? TerminalWindow, let content = window.contentView, let x = Double(args[nth: 2] ?? ""), let y = Double(args[nth: 3] ?? "") else { return }
            let at = NSPoint(x: x, y: window.frame.height - y)
            guard let moved = mouse(.mouseMoved, at: at, in: window) else { return }
            NSCursor.arrow.set()
            let began = CACurrentMediaTime()
            window.pointerMoved(to: at)
            let took = (CACurrentMediaTime() - began) * 1000
            NSCursor.pointingHand.set() // as what's on top sets it
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            let under = all(content).filter { ($0 is NSTextView || $0 is ShannonTerminalView) && $0.visibleRect.contains($0.convert(at, from: nil)) }
            for view in under {
                view.mouseMoved(with: moved)
                if let update = NSEvent.enterExitEvent(with: .cursorUpdate, location: at, modifierFlags: [], timestamp: moved.timestamp, windowNumber: window.windowNumber,
                                                       context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) { view.cursorUpdate(with: update) }
            }
            let shape = [(NSCursor.arrow, "arrow"), (.iBeam, "text"), (.pointingHand, "hand")].first { $0.0 == NSCursor.current }?.1 ?? "other"
            let pages = all(content).compactMap { $0 as? WKWebView }.map { "\($0.value(forKey: "ignoresMouseMoveEvents") ?? "?")" }
            write("\(shape) told \(under.map { kind($0) }) owner \(kind(window.underPointer)) pages leaving it \(pages) in \(String(format: "%.2f", took)) ms", to: a1)
        case "do":
            // do <selector> [tag]: a menu command, as if picked (a copy that's never in front has no key window, so
            // its menu stays grey): the app's own, or what has the keyboard's.
            if let app, app.responds(to: Selector(a1)) { app.perform(Selector(a1), with: nil) }
            else if a1 == "terminate:" { DispatchQueue.main.async { NSApp.terminate(nil) } }
            else {
                let item = NSMenuItem()
                item.tag = Int(a2) ?? 0
                _ = debugWindow?.firstResponder?.tryToPerform(Selector(a1), with: item)
            }
        case "stalls":
            // stalls <path> <seconds>: each time the window didn't answer for 100 ms or more, and when.
            let end = Date.now.addingTimeInterval(Double(a2) ?? 30)
            Thread.detachNewThread {
                var lines: [String] = []
                while Date.now < end {
                    let asked = Date.now, answered = DispatchSemaphore(value: 0)
                    DispatchQueue.main.async { answered.signal() }
                    answered.wait()
                    let took = Date.now.timeIntervalSince(asked)
                    if took >= 0.1 {
                        lines.append(asked.formatted(date: .omitted, time: .standard) + String(format: " %.2f s", took))
                        write(lines, to: a1)
                    }
                    Thread.sleep(forTimeInterval: 0.01)
                }
            }
        case "menu":
            // menu <name>: the menu command with that name, picked.
            for item in (NSApp.mainMenu?.items ?? []).flatMap({ $0.submenu?.items ?? [] }) where item.title == a1 {
                if let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
                return
            }
        case "enabled?":
            // enabled? <path>: every menu command, and whether it's on now.
            var lines: [String] = []
            for top in NSApp.mainMenu?.items ?? [] {
                for item in top.submenu?.items ?? [] where !item.isSeparatorItem && !item.isHidden {
                    let on = item.target.map { ($0 as? NSMenuItemValidation)?.validateMenuItem(item) ?? true }
                    lines.append("\(top.title)\t\(item.title)\t\(on.map { $0 ? "on" : "off" } ?? "-")")
                }
            }
            write(lines, to: a1)
        case "front?":
            // front? <path>: the window in front of the others, and how many there are.
            let open = NSApp.orderedWindows.filter { $0 is TerminalWindow }
            let ids = open.compactMap { ($0 as? TerminalWindow)?.windowID.uuidString.prefix(4) }.joined(separator: " ")
            write("\(open.first?.windowNumber ?? 0) of \(open.map(\.windowNumber).sorted()) front-to-back \(ids) saved \(AppModel.savedWindowOrder.map { $0.uuidString.prefix(4) }.joined(separator: " "))", to: a1)
        case "film":
            // film <folder> <seconds> [again|last]: the first window every 0.1 s, each picture named by its moment;
            // `again`: from the opening screen, shown again; `last`: the last window, as fast as it goes.
            guard !filming else { return }
            filming = true
            Task { @MainActor in
                if args.last == "again" { model.launching = true }
                let began = Date.now, length = Double(a2) ?? 4
                while Date.now.timeIntervalSince(began) < length {
                    capture(to: a1 + String(format: "/%05.2f.png", Date.now.timeIntervalSince(began)), window: args.last == "last" ? -1 : 0)
                    try? await Task.sleep(for: .milliseconds(args.last == "last" ? 15 : 60))
                }
                if args.last == "again" { model.launching = false }
                filming = false
            }
        case "captureAll":
            // captureAll <png>: the first window with everything over it (Settings and its backdrop), composited.
            guard let main = NSApp.windows.first(where: { $0 is TerminalWindow && $0.isVisible }) else { return }
            func family(_ w: NSWindow) -> [NSWindow] { [w] + (w.childWindows ?? []).flatMap(family) }
            composite(family(main).reversed(), options: 1 << 0, to: a1)
        case "scene":
            // scene <png>: every window of the copy as they lie over each other, panels too (a tab held out of its row).
            composite(NSApp.windows.filter { $0.isVisible && $0.frame.width > 1 && $0.frame.minX > -5000 }
                .sorted { ($0 is NSPanel ? -1 : $0.orderedIndex) < ($1 is NSPanel ? -1 : $1.orderedIndex) }, options: 0, to: a1)
        case "edges":
            DebugUI.shared.edges = a1 != "off"
        case "controls":
            NSApp.perform(Selector(("accessibilitySetValue:forAttribute:")), with: true, with: "AXEnhancedUserInterface")
            // controls <path> [window index]: every control of a window as assistive apps see it, one per line:
            // role, label, help, value, enabled, frame from the top left of its window. Sheets and panels too.
            var lines: [String] = []
            for window in NSApp.windows where window.isVisible && window.frame.width > 1 {
                lines.append("== \(type(of: window)) \(Int(window.frame.width))x\(Int(window.frame.height)) \(window.title)")
                Self.walk(window, in: window, depth: 0) { element, role, depth in
                    let frame = element.frame
                    guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite else { return }
                    let x = frame.minX - window.frame.minX, y = window.frame.maxY - frame.maxY
                    lines.append([role, element.string("accessibilityLabel") ?? element.string("accessibilityTitle") ?? "", element.string("accessibilityHelp") ?? "",
                                  String(describing: element.value("accessibilityValue") ?? "").prefix(40).description, element.bool("isAccessibilityEnabled") ? "on" : "off",
                                  "\(Int(x)),\(Int(y)),\(Int(frame.width)),\(Int(frame.height))"]
                        .map { $0.replacingOccurrences(of: "\n", with: " ⏎ ").replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t"))
                }
            }
            write(lines, to: a1)
        case "press":
            // press <label or help, or its start> [n]: presses the nth control with that name, as VoiceOver would.
            NSApp.perform(Selector(("accessibilitySetValue:forAttribute:")), with: true, with: "AXEnhancedUserInterface")
            var left = Int(a2) ?? 0
            for window in NSApp.windows where window.isVisible {
                var done = false
                Self.walk(window, in: window, depth: 0) { element, _, _ in
                    guard !done else { return }
                    let names = ["accessibilityLabel", "accessibilityTitle", "accessibilityHelp"].compactMap(element.string).compactMap { $0 }
                    guard names.contains(where: { $0.hasPrefix(a1) }) else { return }
                    if left > 0 { left -= 1; return }
                    done = element.bool("accessibilityPerformPress")
                    DebugLog.write("press \(names) -> \(done)")
                }
                if done { return }
            }
            NSLog("debug press: nothing called %@", a1)
        case "buttons":
            // buttons <path>: where the first window's close button and title bar are.
            if let window = debugWindow, let close = window.standardWindowButton(.closeButton) {
                write(["window \(window.frame) full screen \(window.styleMask.contains(.fullScreen)) vibe \(BrowserVibe.current)"]
                    + close.upward.map { "\(type(of: $0)) \($0.frame)" }, to: a1)
            }
        case "atlastOpen":
            if let url = URL(string: a1) { browser?.open(url) }
        case "atlastJS":
            // atlastJS <script>: runs it in the shown tab, as from a click.
            browser?.debugEval(args.dropFirst().joined(separator: " "))
        case "atlastInfo":
            if let browser { write(browser.debugState, to: a1) }
        case "aiInstall":
            // aiInstall <ai>: installs it as Settings › AI's Install does.
            if let ai = AIProvider(rawValue: a1) { AISetup.shared.install(ai) }
        case "aiJob":
            // aiJob <ai> <path>: what its install or sign-in is doing, and what it printed.
            if let ai = AIProvider(rawValue: a1) {
                let job = AISetup.shared.job(ai)
                let line = job.map { "\($0.kind) \($0.step) \($0.fraction.map { String(format: "%.2f", $0) } ?? "-") failure \($0.failure ?? "-")" } ?? "none"
                write([line, "---", AISetup.shared.logs[ai] ?? ""], to: a2)
            }
        case "atlastValue":
            // atlastValue <path> <script>: what the script returns in the shown page.
            browser?.debugEval(args.dropFirst(2).joined(separator: " "), to: a1)
        case "siteAccess":
            // siteAccess allow|deny: answers the shown page's microphone or camera card.
            browser?.debugSiteAccess(a1 == "allow")
        case "pageAsks":
            // pageAsks microphone|camera|passkey: that card, as if the shown page had asked.
            browser?.debugAsk(a1)
        case "atlastSelect":
            // atlastSelect <index>: goes to that tab.
            browser?.debugSelect(Int(a1) ?? 0)
        case "autofillMenu":
            // autofillMenu <path>: the rows of the menu under the page's field; a path ending in .png gets its picture.
            browser?.debugAutofill(to: a1)
        case "cards":
            // cards <path>|keep [date]|never|dismiss|forget: the offer to keep a card, in the window in front.
            browser?.debugCards(a1, a2)
        case "atlastFocusPage":
            browser?.focusPage()
        case "atlastFocus":
            // atlastFocus <path>: where the keyboard is, and the focused element of the shown page.
            browser?.debugFocus(to: a1)
        case "atlastMedia":
            browser?.debugMedia(a1)
        case "bench":
            // bench <sites file> <output json> [rounds] [block list json file]: page loads, cold, three ways.
            let sites = ((try? String(contentsOfFile: a1, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { URL(string: String($0)) }
            let block = args[nth: 4].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
            AtlastWindow.debugBench(sites: sites, rounds: args[nth: 3].flatMap(Int.init) ?? 3, blockList: block, output: URL(fileURLWithPath: a2),
                                    compareOnly: args[nth: 5] == "compare")
        case "atlastAhead":
            // atlastAhead <address> on|off <typing seconds> <output>: Return in a new tab, timed.
            if args.count > 4 {
                browser?.debugAhead(a1, ahead: a2 == "on", typing: Double(args[3]) ?? 1, output: URL(fileURLWithPath: args[4]))
            }
        case "aiSession":
            // aiSession <claude|openai|grok|google> [model] [effort]: a new session with that AI.
            if let w = keyWindowID, let ai = AIProvider(rawValue: a1) {
                model.newSession(with: ai, model: a2.isEmpty ? nil : a2, effort: args[nth: 3], in: w)
            }
        case "atlastSnap":
            browser?.snapshotPage(to: a1)
        case "front":
            NSApp.windows.compactMap { $0 as? TerminalWindow }.first?.orderFrontRegardless()
        case "back":
            NSApp.windows.compactMap { $0 as? TerminalWindow }.first?.orderBack(nil)
        case "typeLine":
            // Types a line into the first window's active pane and presses Return.
            if let pane = activeTab?.focusedPaneID {
                model.send(a1, toPane: pane, pressReturn: true, focus: false)
            }
        case "typeTo":
            // typeTo <window> <tab> <line> [key]: the same in the nth window's nth session, both from 0; `key`: only
            // those keys, as pressed in its terminal.
            if let pane = model.layout.windows[nth: Int(a1)]?.tabs[nth: Int(a2)]?.focusedPaneID, let line = args[nth: 3] {
                if args.last == "key" { model.sessions.existing(pane)?.view.send(txt: line) } else { model.send(line, toPane: pane, pressReturn: true, focus: false) }
            }
        case "selectIn":
            // selectIn <window> <tab>: goes to the nth window's nth session, both from 0, as a click there does.
            if let tab = model.layout.windows[nth: Int(a1)]?.tabs[nth: Int(a2)] { model.select(tab.id) }
        case "inFront":
            // inFront <n>: the nth window (from 0) over this copy's others, as when you click it.
            if let w = model.layout.windows[nth: Int(a1)] { model.windows?.focusWindow(for: w.id) }
        case "bar":
            // bar <toggle|away|here|full|window|hidden|shown|real <seconds> <path>|click <x> <y>|whole <png>|png>: a click on the circle; as in another app and back; as in
            // full screen and back; as with the circle out of sight and back; the real one, at the top of your Mac for that long; what's under it, drawn.
            switch a1 {
            case "toggle": MenuBarCircle.shared.debugToggle()
            case "away", "here": model.news.away = a1 == "away"
            case "full", "window": model.news.pretendFull = a1 == "full"
            case "real": MenuBarCircle.shared.debugReal(for: Double(a2) ?? 2) { write($0, to: args.last ?? "") }
            case "hidden", "shown": MenuBarCircle.shared.pretendHidden = a1 == "hidden"
            case "whole": composite((MenuBarCircle.shared.debugWindows + [debugWindow].compactMap { $0 }), options: 1 << 0, to: a2)
            case "click":
                // bar click <x> <y>: in what's open, from its top left.
                if let panel = MenuBarCircle.shared.debugWindows.last, let x = Double(a2), let y = Double(args[nth: 3] ?? "") {
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { post(mouse(type, at: NSPoint(x: x, y: panel.frame.height - y), in: panel)) }
                }
            default: composite(MenuBarCircle.shared.debugWindows.reversed(), options: 1 << 0, to: a1)
            }
        case "stuckAhead":
            // stuckAhead <seconds>: looks at the commands left running, and again as if that much later.
            CommandWatch.shared.look()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                CommandWatch.shared.ahead = Double(a1) ?? 0
                CommandWatch.shared.look()
            }
        case "news?":
            // news? <path>: what the circle shows, the chats under it, the other profiles, and the commands left running.
            func name(_ id: UUID) -> String { String(id.uuidString.prefix(4)) }
            let news = model.news, face = news.face
            write("""
                face \(face.ring) \(face.profiles) count \(face.count ?? 0) telling \(face.telling.map { name($0.chat) } ?? "-") words \(news.words ?? "-") pulses \(face.pulses)
                chats \(news.chats.map { "\(name($0.id)) \($0.state) \($0.profile)" })
                neighbors \(news.neighbors.map { "\($0.id) \($0.state.map { "\($0)" } ?? "-")" }) home \(news.home ?? "-") page \(MenuBarCircle.shared.page.map { "\($0)" } ?? "-") badge \(NSApp.dockTile.badgeLabel ?? "-")
                stuck \(CommandWatch.shared.stuck.map { "\(name($0.key)) \($0.value.id.pid) \($0.value.name) \(Int($0.value.quiet))" }) unlisted \(CommandWatch.shared.unlisted.map { "\(name($0.key)) \($0.value.map(\.description))" })
                commands \(CommandWatch.shared.debugFound)
                """, to: a1)
        case "rawKey":
            // Presses a key in the first window's active pane: down, up, enter or esc.
            if let pane = activeTab?.focusedPaneID {
                let keys = ["down": "\u{1B}[B", "up": "\u{1B}[A", "enter": "\r", "esc": "\u{1B}", "ctrlc": "\u{3}"]
                if let key = keys[a1] { model.sessions.existing(pane)?.view.send(txt: key) }
            }
        case "profile":
            // profile <id> [window index]: that window's browser goes to the profile, as its profile menu does.
            if let w = model.layout.windows[nth: Int(a2) ?? 0] { model.atlast(w.id).show(profile: a1) }
        case "profileWindow":
            // profileWindow <id>: a window opened for a profile, as the profile menu's Open in New Window does.
            model.openProfileWindow()?.show(profile: a1)
        case "profiles?":
            // profiles? <path>: each window's profile, as its browser has it, and its two sidebars.
            write(model.layout.windows.map { "\($0.tabs.count) tabs: \(model.atlast($0.id).homeProfileID) (saved \($0.browserProfile ?? "-")) left \(model.isRail($0.id) ? "folded" : "open") right \(model.isSidebarOpen($0.id) ? "open" : "closed")" }, to: a1)
        case "vibe":
            model.browserVibe = BrowserVibe(rawValue: a1) ?? .safari
        case "linkTo":
            // linkTo <url>: keeps that page with the active chat, as the link between them does.
            if let t = activeTab { model.link(t.id, to: URL(string: a1)) }
        case "useSide":
            // useSide chat|page: as clicking in that half does.
            if let w = keyWindowID { model.use(a1 == "page" ? .page : .chat, in: w) }
        case "pickView":
            // pickView chat|both|stack|web: as ⌃⌘1–4 do, animated.
            if let w = keyWindowID, let view = WindowStage.View(rawValue: a1) {
                withAnimation(.snappy(duration: 0.2)) { model.pick(view, in: w) }
            }
        case "browse":
            if let w = keyWindowID { model.pick(a1 == "off" ? .chat : a1 == "both" ? .both : .web, in: w) }
        case "newTab":
            if let w = keyWindowID { model.newTab(in: w, nextToActive: a1 != "end") }
        case "cloud":
            // cloud claude|openai: a new chat in that AI's cloud.
            if let w = keyWindowID, let ai = AIProvider(rawValue: a1) { model.newCloudSession(with: ai, in: w) }
        case "split":
            // split [down]: splits the focused pane of the active tab.
            if let t = activeTab { model.splitPane(t.focusedPaneID, toward: a1 == "down" ? .down : .right) }
        case "closePane":
            if let t = activeTab { model.closePane(t.focusedPaneID) }
        case "focusPane":
            // focusPane next|prev|left|right|up|down
            guard let w = keyWindowID else { return }
            let sides: [String: PaneDirection] = ["left": .left, "right": .right, "up": .up, "down": .down]
            if let side = sides[a1] { model.focusPane(inWindow: w, toward: side) } else { model.focusPane(inWindow: w, by: a1 == "prev" ? -1 : 1) }
        case "newTabInGroup":
            // newTabInGroup [name]: a group's +; with no name, the active tab's group.
            if let g = model.layout.windows.flatMap(\.groups.values).first(where: { $0.name == a1 })?.id ?? activeTab?.groupID { model.newSession(inGroup: g) }
        case "sidebar":
            // sidebar [window]: opens or closes the right panel, in the nth window or the one with the keyboard.
            if let w = model.layout.windows[nth: Int(a1)]?.id ?? keyWindowID { model.toggleSidebar(w) }
        case "panel":
            // panel <what> [argument]: the right panel's project, as its buttons do it. dump <path>: where it stands.
            guard let w = keyWindowID, let desk = model.projectDesk(in: w) else { return DebugLog.write("panel: no project") }
            let rest = args.dropFirst(2).joined(separator: " ")
            switch a1 {
            case "tab": desk.list = ProjectDesk.List(rawValue: rest)
            case "name": desk.title = rest
            case "about": desk.body = rest
            case "say": desk.message = rest
            case "tick": desk.ticks[rest] = true
            case "untick": desk.ticks[rest] = false
            case "ship":
                let name = desk.title ?? "Untitled"
                desk.ship(title: name, body: desk.body ?? "", draft: rest == "draft", message: desk.mine == nil ? name : desk.message.isEmpty ? "More" : desk.message)
            case "rename": if let mine = desk.mine { desk.rename(mine, title: rest, body: mine.body) }
            case "merge": if let mine = desk.mine { desk.merge(mine) }
            case "back": desk.backToBase()
            case "newer": desk.getNewer {}
            case "write": desk.write(hint: "")
            case "refresh": desk.refresh()
            case "see": if let n = Int(rest) { desk.viewing = (desk.open + (desk.merged ?? [])).first { $0.number == n } }
            case "file": model.showReview(rest, in: w, desk: desk)
            case "whole": model.showReview(rest, whole: true, in: w, desk: desk)
            case "close": model.closeReview(in: w)
            case "long": // its "Show it", clicked
                debugWindow?.contentView.flatMap { views(DiffTextView.self, in: $0).first }?.clicked(onLink: DiffPage.showLong + (rest.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""), at: 0)
            case "dump":
                let l = desk.local, m = desk.mine
                let lines = ["root \(desk.root) copy \(l?.isCopy == true) list \(desk.list?.rawValue ?? "-") merged \((desk.merged ?? []).map(\.number))", "github \(desk.github)", "branch \(l?.branch ?? "-") base \(l?.base ?? "-") ahead \(l?.ahead ?? 0) unpushed \(l?.unpushed ?? 0) unfinished \(l?.unfinished ?? "-")",
                             "mine \(m.map { "#\($0.number) \($0.state) “\($0.title)” \($0.mergeState ?? "-")" } ?? "-")", "open \(desk.open.map(\.number))",
                             "working \(desk.working ?? "-") steps \(desk.steps) at \(desk.stepAt) \(desk.stepSays ?? "")", "problem \(desk.problem.map { "\($0.title) | \($0.text) | newer \($0.getsNewer) ask \($0.ask != nil)" } ?? "-")",
                             "title \(desk.title ?? "-")", "body \(desk.body ?? "-")", "review \(model.review(in: w).map { "\($0.current ?? "-") whole \($0.whole ?? "-") of \($0.files.count)" } ?? "-")"]
                    + (l?.files ?? []).map { "\($0.uncommitted ? (desk.isTicked($0) ? "[x]" : "[ ]") : "   ") \($0.kind) \($0.path) +\($0.added) -\($0.removed)\($0.binary ? " binary" : "")" }
                let page = NSApp.windows.compactMap(\.contentView).flatMap { views(DiffTextView.self, in: $0) }.map { t in
                    "page \(t.frame) clip \(t.enclosingScrollView?.contentView.bounds ?? .zero) top \(t.firstVisibleRow().map { "\($0)" } ?? "-") keyboard \(t.window?.firstResponder === t)"
                }
                write(lines + page, to: rest)
            default: break
            }
        case "attach":
            // attach <path>: adds a file to the focused pane's Reader, as dropping it does.
            if let t = activeTab {
                model.readerAttachRequest = (t.focusedPaneID, [URL(fileURLWithPath: a1)], UUID())
            }
        case "runForClaude":
            // Runs a command for the active tab's focused (Claude) pane, as its Run button does.
            if let t = activeTab { model.runForClaude(a1, from: t.focusedPaneID) }
        case "settingsSnapshot":
            // settingsSnapshot <path> [settings|features]: draws the Settings popover's content to a PNG.
            guard let w = keyWindowID else { return }
            if !a2.isEmpty { UserDefaults.standard.set(a2, forKey: "settingsTab") }
            draw(SettingsView(windowID: w, model: model), size: NSSize(width: 900, height: 640), to: a1)
        case "dictationCheck":
            // dictationCheck <path>: for each message field, the views above it that clip, and whether macOS's
            // cursor accessories (dictation's languages) would show: none of them may be empty.
            var lines: [String] = []
            for window in NSApp.windows where window.isVisible {
                for field in window.contentView.map({ views(BlockCursorTextView.self, in: $0) }) ?? [] {
                    lines.append("field in \(type(of: window)) \(field.frame) visible \(field.visibleRect) answers \(["documentVisibleRect", "unionRectInVisibleSelectedRange", "preferredTextAccessoryPlacement"].filter { field.responds(to: NSSelectorFromString($0)) }) docVisible \(field.documentVisibleRect) union \(field.unionRectInVisibleSelectedRange) caretOnScreen \(field.firstRect(forCharacterRange: field.selectedRange(), actualRange: nil)) inWindow \(field.window != nil) hidden \(field.isHiddenOrHasHiddenAncestor) alpha \(field.alphaValue)")
                    let chain = field.upward.dropFirst().filter { $0.alphaValue < 1 || $0.isHidden || $0.layer?.opacity ?? 1 < 1 }
                        .map { "\(type(of: $0)) alpha \($0.alphaValue) layerOpacity \($0.layer?.opacity ?? 1)" }
                    if !chain.isEmpty { lines.append("  faded above: " + chain.joined(separator: "; ")) }
                    lines.append("  indicator views: " + field.subviews.map { "\(type(of: $0)) \($0.frame) hidden \($0.isHidden)" }.joined(separator: ", "))
                    if let scroll = field.enclosingScrollView {
                        lines.append("  scroll \(scroll.frame) insets \(scroll.contentInsets) auto \(scroll.automaticallyAdjustsContentInsets) content \(scroll.contentSize)")
                    }
                    for v in field.upward where v.clipsToBounds {
                        let bad = v.frame.isEmpty || v.visibleRect.isEmpty
                        lines.append("  \(bad ? "EMPTY" : "ok   ") \(type(of: v)) frame \(v.frame) visible \(v.visibleRect)")
                    }
                }
            }
            write(lines, to: a1)
        case "guideSnapshot":
            // guideSnapshot <permission> <path>: draws the System Settings guide for that permission to a PNG.
            guard let p = MacPermission(rawValue: a1) else { return }
            draw(GuideCard(permission: p).padding(20), after: 0.7, to: a2)
        case "hover":
            // hover <x> <y> [seconds]: the pointer over a point of the first window (from its top left), as its tracking
            // sees it. For that long, since where yours really is wins again at the next update.
            if let window = debugWindow as? TerminalWindow, let x = Double(a1), let y = Double(a2) {
                let place = NSPoint(x: x, y: window.frame.height - y)
                window.holdStill(at: place)
                // As AppKit tells them: every view that follows the pointer there.
                func tell(_ view: NSView) {
                    for area in view.trackingAreas where area.options.contains(.mouseMoved) || area.options.contains(.mouseEnteredAndExited) {
                        guard let owner = area.owner as? NSResponder,
                              let event = mouse(.mouseMoved, at: place, in: window, clicks: 0, pressure: 0) else { continue }
                        owner.mouseMoved(with: event)
                    }
                    view.subviews.forEach(tell)
                }
                DebugUI.shared.pointer = window.convertPoint(toScreen: place)
                window.contentView.map(tell)
                ProfilePeek.shared.debugMoved()
                let until = Date.now.addingTimeInterval(args[nth: 3].flatMap(Double.init) ?? 0)
                Task {
                    while Date.now < until { try? await Task.sleep(for: .milliseconds(15)); window.contentView.map(tell) }
                    DebugUI.shared.pointer = nil
                }
            }
        case "dragRegion?":
            // dragRegion? <path>: where the Mac itself moves the first window on a press, as AppKit last told it.
            if let window = debugWindow {
                // Worked out again first, as the Mac does when the window's views change.
                for name in ["_setNeedsToResetDragMargins:", "_resetDragMarginsIfNeeded"] where window.responds(to: NSSelectorFromString(name)) {
                    if name.hasSuffix(":") { window.perform(NSSelectorFromString(name), with: true as NSNumber) } else { window.perform(NSSelectorFromString(name)) }
                }
                let sel = NSSelectorFromString("_lastDragRegionDataDescription")
                let text = window.responds(to: sel) ? (window.perform(sel)?.takeUnretainedValue()).map { "\($0)" } ?? "nil" : "unknown"
                let watched = window.contentView?.subviews.contains { "\(type(of: $0))".contains("PointerWatch") && !$0.trackingAreas.isEmpty } ?? false
                write([text, "movable: \(window.isMovable) watching: \(watched)"], to: a1)
            }
        case "tabRow?":
            // tabRow? <path> <x,y>…: for each point (from the first window's top left), whether a press there
            // holds the window still for a tab.
            if let window = debugWindow as? TerminalWindow {
                let answers = args.dropFirst(2).map { p -> String in
                    let n = p.split(separator: ",").compactMap { Double($0) }
                    let view = window.contentView?.superview?.hitTest(NSPoint(x: n[0], y: window.frame.height - n[1]))
                    return "\(p) \(window.onTabRow?(CGPoint(x: n[0], y: n[1])) ?? false) first press \(view?.acceptsFirstMouse(for: nil) ?? false) \(view.map { "\(type(of: $0))".prefix(60) } ?? "-")"
                }
                write(answers, to: a1)
            }
        case "pickPermission":
            // pickPermission <id> [ai]: as if picked in the active chat's Permissions menu.
            if let pane = activeTab?.focusedPaneID {
                model.pickPermission(a1, ai: AIProvider(rawValue: a2) ?? model.ai(ofPane: pane) ?? .claude, inPane: pane)
            }
        case "permission?":
            // permission? <ai> <path>: the active chat's mode, as Chat shows it.
            if let pane = activeTab?.focusedPaneID, let ai = AIProvider(rawValue: a1) {
                write("\(model.permission(ofPane: pane, ai: ai) ?? "-") \(model.permissionTrouble[pane] ?? "")", to: a2)
            }
        case "pickEffort":
            // pickEffort <level>: as if picked on the active chat's effort slider.
            if let pane = activeTab?.focusedPaneID { model.pick(model: nil, effort: a1, ai: model.ai(ofPane: pane) ?? .claude, inPane: pane) }
        case "session":
            // session [close]: the active chat's "This session".
            model.sessionCard = a1 == "close" ? nil : activeTab?.focusedPaneID
        case "planSnapshot":
            // planSnapshot <path>: draws the popover with every limit of the active chat's plan to a PNG.
            guard let pane = activeTab?.focusedPaneID else { return }
            draw(PlanUsageDetails(ai: model.ai(ofPane: pane) ?? .claude) {}.fixedSize(), to: a1)
        case "plan?":
            // plan? <path>: asks how much of the plan is used, now; then writes what the chat on screen says of it.
            PlanWatch.shared.refresh(ifOlderThan: 0)
            guard let pane = activeTab?.focusedPaneID else { return }
            let ai = model.ai(ofPane: pane) ?? .claude, name = model.pickedClaudeModel(ofPane: pane) ?? model.agents[pane]?.model
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                write("\(ai.rawValue) \(name ?? "-"): \(PlanWatch.shared.usage[ai]?.line(model: name, now: Date()).map { "\($0.text) [\($0.level)]" } ?? "nothing")", to: a1)
            }
        case "openSettings":
            // openSettings <path>: toggles the Settings panel, draws it to a PNG, its frame and the window's to <path>.txt.
            guard let w = keyWindowID else { return }
            SettingsPanel.shared.toggle(windowID: w, model: model)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard let panel = NSApp.windows.first(where: { $0 is KeyPanel && $0.isVisible }),
                      let picture = panel.contentView.flatMap(drawing(of:)) else { return }
                savePNG(picture, to: a1)
                write("panel \(panel.frame) parent \(panel.parent?.frame ?? .zero) key \(panel.isKeyWindow)", to: a1 + ".txt")
            }
        case "readerType":
            // readerType <text>: types into the focused text (Chat's message field, a file), as the keyboard does.
            guard let window = frontWindow,
                  let field = window.firstResponder as? NSTextView else { return } // Chat's field, or a file editor
            field.insertText(a1, replacementRange: field.selectedRange())
        case "focusOn":
            // focusOn <n>: the keyboard into the nth text field on show, from 0. `readerType` then types there.
            let fields = debugWindow.map { views(NSTextField.self, in: $0.contentView!).filter { $0.isEditable && !$0.isHiddenOrHasHiddenAncestor } } ?? []
            if let field = fields[nth: Int(a1) ?? 0] {
                DebugLog.write("focusOn \(a1) of \(fields.map { NSStringFromRect($0.convert($0.bounds, to: nil)) }) -> \(field.window?.makeFirstResponder(field) == true)")
            } else { DebugLog.write("focusOn \(a1): no such field") }
        case "return":
            // return: ⏎ in whatever is being typed in.
            (debugWindow?.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        case "responder":
            // responder <path>: the key window and its first responder.
            let w = NSApp.keyWindow ?? frontWindow
            write("key=\(kind(w)) responder=\(kind(w?.firstResponder)) ordered=\(NSApp.orderedWindows.map(kind))", to: a1)
        case "screen":
            // screen <path>: the active pane's visible rows, as text.
            guard let t = activeTab, let term = model.sessions.existing(t.focusedPaneID)?.view.getTerminal() else { return }
            let rows = term.liveLines().map { $0?.translateToString(trimRight: true) ?? "" }
            write(rows, to: a1)
        case "scrollTerminal":
            // scrollTerminal <window> <tab> <lines>: that terminal, up that far, as with the wheel.
            guard let pane = model.layout.windows[nth: Int(a1)]?.tabs[nth: Int(a2)]?.focusedPaneID, let view = model.sessions.existing(pane)?.view else { return }
            view.scrollUp(lines: Int(args[nth: 3] ?? "") ?? 0)
        case "watchDialog":
            // watchDialog <window> <tab> <seconds>: what the chat reads of that terminal's question while the app is
            // busy with other things, and what it would read without waiting for the drawing to end. Counts in the log.
            guard let pane = model.layout.windows[nth: Int(a1)]?.tabs[nth: Int(a2)]?.focusedPaneID, let session = model.sessions.existing(pane) else { return }
            Task { @MainActor in
                @MainActor func kind(_ d: TerminalSession.OpenDialog?) -> String { d.map { $0.isOther ? "half" : $0.simpleAsk != nil ? "card" : "drawn" } ?? "none" }
                var read: [String: Int] = [:], raw: [String: Int] = [:]
                let began = Date()
                while Date().timeIntervalSince(began) < Double(args[nth: 3] ?? "") ?? 5 {
                    raw[kind(session.openDialog(waiting: true, now: true)), default: 0] += 1
                    read[kind(session.openDialog(waiting: true)), default: 0] += 1
                    if Int.random(in: 0..<4) == 0 { usleep(.random(in: 20_000...250_000)) }
                    try? await Task.sleep(for: .milliseconds(5))
                }
                let t = session.view.getTerminal()
                DebugLog.write("watchDialog read \(read) raw \(raw) view at \(t.getTopVisibleRow()) live \(t.liveTop - t.buffer.totalLinesTrimmed) rows \(t.rows)")
            }
        case "pickDialog":
            // pickDialog <n>: as a click on option n of the AI's dialog in the chat.
            guard let t = activeTab, let s = model.sessions.existing(t.focusedPaneID),
                  let open = s.openDialog(waiting: model.agents[t.focusedPaneID]?.status == .waiting) else { return }
            let options = DialogOption.parse(open.text, by: open.ai).compactMap { $0 }
            if let option = options.first(where: { $0.number == Int(a1) }) {
                model.pickDialogOption(option, from: options.first(where: \.selected)?.number ?? 0, in: t.focusedPaneID)
            }
        case "openLink":
            // openLink <url>: as a click on a web link.
            if let url = URL(string: a1) { WebBrowser.open(url) }
        case "openFile":
            // openFile <path[:line]>: as a click on a file in Chat, from the active tab's focused pane.
            if let t = activeTab { model.openFile(a1, from: t.focusedPaneID) }
        case "freeze":
            // freeze <seconds>: blocks the main thread, to try the hang recorder.
            Thread.sleep(forTimeInterval: Double(a1) ?? 6)
        case "interfaceScale":
            // interfaceScale <1.3|reset> [sidebar|tabs]: that region's size (both without one), as ⌘+ / ⌘0 with the
            // pointer over it.
            for region in a2.isEmpty ? AppModel.zoomRegions : [a2] {
                model.zoomInterface(by: Double(a1).map { CGFloat($0) - model.interfaceScale(region) }, regions: [region])
            }
        case "mode":
            // mode light|dark: as the sun/moon by the gear.
            model.setLightMode(a1 == "light")
        case "font":
            // font <points> | reset: the terminal (and Chat) zoom, as ⌘+ / ⌘0 do.
            model.sessions.setFontSize(Double(a1).map { CGFloat($0) })
        case "reader":
            // Toggles the Reader in the active tab's focused pane, as ⇧⌘R does.
            if let t = activeTab { model.toggleReader(t.focusedPaneID) }
        case "readerTranscript":
            // Chat shows (read-only) another transcript, to try one as long as a real session's.
            model.debugTranscript = a1.isEmpty ? nil : a1
        case "fileOpening?":
            // fileOpening? <folder> <out>: how a click opens each file in the folder, and its link menu.
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: a1)) ?? []).sorted()
            let lines = names.map { name -> String in
                let path = (a1 as NSString).appendingPathComponent(name)
                let menu = FileLinkMenu.make(name, path: path) { _, _ in }.items.map(\.title).filter { !$0.isEmpty }
                return "\(name): \(AppModel.opening(for: path)) editable=\(AppModel.editable(path)) menu=\(menu.joined(separator: "|"))"
            }
            write(lines, to: a2)
        case "showSteps":
            // Flips "Show steps" in the active tab's focused pane, as its header's checkbox does.
            if let t = activeTab { model.toggleFocus(t.focusedPaneID) }
        case "readerStats?":
            // readerStats? <file>: how often Chat read its file (open, poll, earlier, later) since the last ask.
            let text = ConversationFeed.stats.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: "\n")
            ConversationFeed.stats = [:]
            write(ConversationFeed.trace, to: a1 + ".trace")
            ConversationFeed.trace = []
            write(text, to: a1)
        case "readerScroll":
            // Chat jumps to "top", "bottom", "latest" (as its button does) or a y, as a fast scroll would.
            model.debugScroll = (a1, UUID())
        case "runCommand":
            // Runs saved command N in the active tab, as clicking its row does.
            if let w = keyWindowID, let command = model.commands.items[nth: Int(a1)] { model.run(command, inWindow: w) }
        case "restoreClip":
            // Puts history entry N back on the clipboard, as clicking the row does.
            if let entry = model.clipboard.entries[nth: Int(a1)] { model.clipboard.restore(entry) }
        case "pasteClip":
            // Pastes history entry N (0 = newest) into the active tab: its text, or its files' paths, each with a space after
            // (a picture is saved as a file first).
            if let t = activeTab, let entry = model.clipboard.entries[nth: Int(a1)] {
                var text = model.clipboard.files(of: entry).map { AgentSessionRef.shellQuote($0.path) + " " }.joined()
                if case .text(let copied) = entry.content { text = copied }
                if !text.isEmpty { model.send(text, toPane: t.focusedPaneID, pressReturn: false) }
            }
        case "showSubagent":
            // Opens a subagent's popover content in a window, to capture it:
            // showSubagent <session transcript.jsonl> <Agent tool_use id>
            let agent = ClaudeSubagent(id: a2, description: "Subagent activity", type: "general-purpose",
                                       background: true, status: .completed, startedAt: nil)
            let w = NSWindow(contentViewController: NSHostingController(rootView:
                SubagentPopover(agent: agent, transcriptPath: a1)))
            w.title = "Subagent"
            w.makeKeyAndOrderFront(nil)
            debugWindows.append(w)
        case "subagentPopover":
            // Opens (N = 0 is the newest) or closes (no N) a subagent's hover popover.
            let subs = activeTab.flatMap { model.agents[$0.focusedPaneID]?.usage?.subagents } ?? []
            DebugUI.shared.subagentPopover = Int(a1).flatMap { n in subs.reversed().dropFirst(n).first?.id }
        case "activate":
            NSApp.activate()
            NSApp.windows.first { $0 is TerminalWindow }?.makeKeyAndOrderFront(nil)
        case "newWindow":
            model.newWindow()
        case "shutWindow":
            // shutWindow <n>: closes the nth window, as its red button does.
            if let w = model.layout.windows[nth: Int(a1)] { model.nsWindow(w.id)?.close() }
        case "select":
            if let w = keyWindowID, let n = Int(a1) {
                model.update(w) { $0.selectNumber(n) }
                if let t = model.window(w)?.activeTabID { model.select(t) } // same path as a click
            }
        case "cmdNumber":
            // ⌘N as the menu does it: the Nth session down the sidebar.
            if let w = keyWindowID, let n = Int(a1) { model.selectSidebarTab(number: n, in: w) }
        case "sidebarOrder?":
            // sidebarOrder? <path>: the sessions ⌘1…9 go to, in order, then the active one.
            if let w = keyWindowID, let window = model.window(w) {
                let names = model.sidebarTabs(in: w).compactMap { window.tab($0)?.displayTitle }
                write(names + ["active: \(window.activeTab?.displayTitle ?? "-")"], to: a1)
            }
        case "markTab":
            // Tab N (1-based, strip order) as its context menu would: "unread", "read", "important", "unimportant".
            if let w = keyWindowID, let id = model.window(w)?.tabs[nth: Int(a2).map { $0 - 1 }]?.id {
                switch a1 {
                case "unread": model.markUnread(id)
                case "read": model.markRead(id)
                case "important": model.setImportant(id, true)
                case "unimportant": model.setImportant(id, false)
                default: break
                }
            }
        case "rename":
            if let t = activeTab { model.rename(tab: t.id, to: a1) }
        case "group":
            guard let t = activeTab else { return }
            model.createGroup(with: t.id)
            model.editingGroupID = nil
            if let g = keyWindowID.flatMap({ model.window($0)?.tab(t.id)?.groupID }) {
                model.updateGroup(g) { g in
                    g.name = a1
                    if let c = GroupColor(rawValue: a2) { g.color = c }
                }
            }
        case "joinPrevGroup":
            // Moves the active tab into the group of the tab left of it.
            guard let w = keyWindowID, let win = model.window(w), let t = win.activeTab,
                  let i = win.index(of: t.id), i > 0, let g = win.tabs[i - 1].groupID else { return }
            model.addTab(t.id, toGroup: g)
        case "toggleGroup":
            // Collapses or expands a group by name, whichever tab is active.
            if let w = keyWindowID, let g = model.window(w)?.orderedGroups.first(where: { $0.name == a1 }) {
                model.toggleCollapsed(g.id)
            }
        case "collapse":
            if let g = activeTab?.groupID { model.toggleCollapsed(g) }
        case "editGroup":
            model.editingGroupID = activeTab?.groupID
        case "renaming":
            model.renamingTabID = activeTab?.id
        case "moveTabToNewWindow":
            if let t = activeTab { model.moveTabToNewWindow(t.id) }
        case "type":
            if let t = activeTab, let s = model.sessions.existing(t.focusedPaneID) {
                s.view.send(txt: a1.replacingOccurrences(of: "\\n", with: "\r"))
            }
        case "typeSlow":
            // Types into the active tab one character at a time, like a person (demo recording).
            guard let t = activeTab, let session = model.sessions.existing(t.focusedPaneID) else { return }
            let chars = Array(a1.replacingOccurrences(of: "\\n", with: "\r"))
            for (i, c) in chars.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.045) { session.view.send(txt: String(c)) }
            }
        case "dump":
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? enc.encode(model.layout).write(to: URL(fileURLWithPath: a1))
        case "probe":
            // Writes view/layer facts about the active terminal to a file.
            guard let t = activeTab, let v = model.sessions.existing(t.focusedPaneID)?.view else { return }
            var lines = ["frame=\(v.frame) superview=\(String(describing: v.superview)) window=\(v.window != nil)",
                         "wantsLayer=\(v.wantsLayer) layer=\(String(describing: v.layer))",
                         "layerBG=\(String(describing: v.layer?.backgroundColor))",
                         "nativeBG=\(v.nativeBackgroundColor) font=\(v.font)",
                         "shellTitle=\(model.sessions.existing(t.focusedPaneID)?.shellTitle ?? "nil") fg=\(model.sessions.existing(t.focusedPaneID)?.foregroundProcess ?? "nil") fgpid=\(ProcessInspector.foregroundGroup(ptyFD: v.process.childfd) ?? 0)",
                         "windowOpaque=\(v.window?.isOpaque ?? true) firstResponder=\(v.window?.firstResponder === v)"]
            lines += v.upward.dropFirst().map { "  ancestor \(type(of: $0)) opaque=\($0.isOpaque) layerBG=\(String(describing: $0.layer?.backgroundColor))" }
            write(lines, to: a1)
        case "shift":
            // Same path as the menu item (⌃←/⌃→).
            if Int(a1) == -1 { app?.shiftTabLeft(nil) } else { app?.shiftTabRight(nil) }
        case "key":
            // key <keyCode> <mods: c=ctrl o=opt s=shift m=cmd>. Goes through the real event queue.
            guard let code = UInt16(a1), let window = frontWindow else { return }
            var flags = flags(a2)
            let arrows: [UInt16: Int] = [123: NSLeftArrowFunctionKey, 124: NSRightArrowFunctionKey,
                                         125: NSDownArrowFunctionKey, 126: NSUpArrowFunctionKey]
            if arrows[code] != nil { flags.formUnion([.function, .numericPad]) }
            let keys: [UInt16: String] = [51: "\u{7f}", 50: "`", 53: "\u{1b}", 36: "\r", 0: "a", 1: "s", 2: "d", 3: "f", 11: "b", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 18: "1", 37: "l",
                                          38: "j", 40: "k", 42: "\\", 45: "n", 5: "g", 21: "4", 43: ",", 49: " "]
            let chars = arrows[code].map { String(UnicodeScalar($0)!) } ?? keys[code] ?? ""
            for type in [NSEvent.EventType.keyDown, .keyUp] { post(key(type, code, chars, flags, in: window)) }
        case "holdQuit":
            // holdQuit <ms> [again ms]: ⌘Q held that long, through the real event queue; pressed again that
            // much later. Never the keyboard itself, so it touches nothing else.
            holdQuit(Int(a1) ?? 100, again: Int(a2))
        case "quit?":
            // quit? <path> [png]: how far ⌘Q got, and what it shows.
            write(QuitWatch.shared.debugState(picture: a2.isEmpty ? nil : a2), to: a1)
        case "shortcut":
            // shortcut <path> <character> <mods: s=shift o=opt c=ctrl>: ⌘ and that key, given to the window that way AppKit does
            // before the menu gets it; writes who has the keyboard and whether something in the window took it.
            guard let window = frontWindow else { return }
            guard let e = key(.keyDown, a2 == "g" ? 5 : 0, a2, flags("m" + (args[nth: 3] ?? "")), in: window) else { return }
            let took = window.performKeyEquivalent(with: e)
            write("\(kind(window.firstResponder)) took \(took)", to: a1)
        case "lostKeys":
            // lostKeys <path>: the window loses its keyboard (as after a video's full screen), then Space is
            // pressed in it; writes who has the keyboard after.
            guard let window = frontWindow else { return }
            window.makeFirstResponder(nil)
            let before = kind(window.firstResponder)
            for type in [NSEvent.EventType.keyDown, .keyUp] { if let e = key(type, 49, " ", in: window) { window.sendEvent(e) } }
            write("before \(before) after \(kind(window.firstResponder))", to: a1)
        case "drag":
            // drag "x1,y1" "x2,y2": a left-button drag in the front window, points from its top-left
            // (snapshot pixels / 2). Then writes the pasteboard's text next to the debug log.
            guard let window = frontWindow else { return }
            func point(_ s: String) -> NSPoint {
                let n = s.split(separator: ",").compactMap { Double($0) }
                return NSPoint(x: n[0], y: window.frame.height - n[1])
            }
            let from = point(a1), to = point(a2)
            Self.savedClipboard = NSPasteboard.general.string(forType: .string)
            NSPasteboard.general.clearContents()
            var events: [(NSEvent.EventType, NSPoint)] = [(.leftMouseDown, from)]
            for i in 1...10 {
                let f = Double(i) / 10
                events.append((.leftMouseDragged, NSPoint(x: from.x + (to.x - from.x) * f, y: from.y + (to.y - from.y) * f)))
            }
            events.append((.leftMouseUp, to))
            for (type, p) in events { post(mouse(type, at: p, in: window)) }
        case "pasteboard":
            // Then puts back what the clipboard held before the drag.
            write(NSPasteboard.general.string(forType: .string) ?? "<empty>", to: a1)
            if let saved = Self.savedClipboard {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(saved, forType: .string)
                Self.savedClipboard = nil
            }
        case "resize":
            if let w = Double(a1), let h = Double(a2), let win = frontWindow {
                win.setContentSize(NSSize(width: w, height: h))
            }
        case "sheet":
            // sheet chrome|terminal|group|none: a dialog, with made-up tabs from Terminal, to look at.
            guard let w = model.layout.windows.first?.id else { return }
            switch a1 {
            case "chrome": model.atlast(w).importFromChrome()
            case "group": model.editingGroupID = model.window(w)?.activeTab?.groupID
            case "terminal":
                let ref = AgentSessionRef(sessionID: UUID().uuidString, title: "Discount codes in the cart", arguments: ["claude"])
                model.importing = ([
                    ImportCandidate(tty: "/dev/ttys901", terminalWindowID: 1, terminalTabIndex: 0, cwd: "/Users/ana/shop", customTitle: nil, kind: .claude(ref: ref, pid: 1, busy: true)),
                    ImportCandidate(tty: "/dev/ttys902", terminalWindowID: 1, terminalTabIndex: 1, cwd: "/Users/ana/shop", customTitle: "Tests", kind: .shell(runningCommand: "npm")),
                    ImportCandidate(tty: "/dev/ttys903", terminalWindowID: 2, terminalTabIndex: 0, cwd: "/Users/ana/books", customTitle: nil, kind: .tmux(session: "server")),
                ], w)
            default: model.importing = nil; model.editingGroupID = nil
            }
        case "projectEdit":
            // Opens project N's editor (0 = the first in the sidebar), as its sliders button does.
            // projectEdit <n> edit: with its first start button open for changing.
            if let w = keyWindowID, let project = model.projects[nth: Int(a1)] {
                ProjectDialog.editsFirstButton = a2 == "edit"
                model.editingProject = (project.id, w)
            }
        case "projectLaunch":
            // Runs launcher M of project N, as clicking its row does.
            if let w = keyWindowID, let project = model.projects[nth: Int(a1)], let launcher = project.launchers[nth: Int(a2)] {
                model.run(launcher, of: project.id, in: w)
            }
        case "viewCount":
            // How many AppKit views each window holds, by class, most first (to a file).
            var counts: [String: Int] = [:]
            func walk(_ v: NSView) { counts[String(describing: type(of: v)), default: 0] += 1; v.subviews.forEach(walk) }
            NSApp.windows.compactMap(\.contentView).forEach(walk)
            let lines = counts.sorted { $0.value > $1.value }.map { "\($0.value) \($0.key)" }
            write(["total \(counts.values.reduce(0, +))"] + lines, to: a1)
        case "storeCheck":
            // storeCheck <path>: whether tracking prevention is off and site fixes on, for the page shown.
            if let w = model.layout.windows.first?.id { write(model.atlast(w).debugStoreCheck(), to: a1) }
        case "pagePID":
            // pagePID <path>: the current page's process (kill it to try what macOS does under memory pressure).
            if let w = model.layout.windows.first?.id { write(model.atlast(w).debugPagePID(), to: a1) }
        case "sounds?":
            // sounds? <path> [old|js…]: every web tab's sound, as the tab, WebKit and the page have it. "old": those whose
            // title ends in Old may sleep with their sound output running, as before 0.2.41 (start with SHANNON_PAGES_SLEEP=1).
            if let w = model.layout.windows.first?.id {
                let more = args.dropFirst(2).joined(separator: " ")
                Task { write(await model.atlast(w).debugSounds(more), to: a1) }
            }
        case "playing?":
            // playing? <path>: how the video open in Videos is doing.
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            let views = NSApp.windows.compactMap(\.contentView).flatMap(all)
            if let view = views.lazy.compactMap({ $0 as? AVPlayerView }).first, let player = view.player {
                write("rate \(player.rate) at \(player.currentTime().seconds) ready \(view.isReadyForDisplay) in \(view.videoBounds) of \(view.bounds) keyboard \((view.window?.firstResponder as? NSView)?.isDescendant(of: view) == true) muted \(player.isMuted)", to: a1)
            } else if let view = views.lazy.compactMap({ $0 as? WKWebView }).first(where: { $0.url?.pathExtension == "webm" }) {
                view.evaluateJavaScript("(v => v ? [v.paused, v.currentTime, v.videoWidth, v.readyState, v.error && v.error.message].join(' ') : 'no video')(document.querySelector('video'))") { said, _ in write("web \(said ?? "-")", to: a1) }
            } else { write("none", to: a1) }
        case "place":
            // place <library|videos|design|scheduled|plugins|none>: as its row in the sidebar.
            if let w = model.layout.windows.first?.id {
                if let place = WindowStage.Place(rawValue: a1) { model.go(to: place, in: w) } else { model.leavePlace(in: w) }
            }
        case "routineAdd":
            // routineAdd <hour|day|weekday|week> <HH:MM> <name words…> — the prompt is "Say hello from <name>".
            let name = args.dropFirst(3).joined(separator: " ")
            let project = model.window(model.layout.windows.first?.id ?? UUID())?.activeTab.flatMap(model.project(ofTab:))
            var r = Routine(name: name, prompt: "Say hello from \(name), in one short line.", projectID: project?.id)
            r.repeats = ["hour": .hourly, "day": .daily, "weekday": .weekdays, "week": .weekly][a1] ?? .daily
            let hm = a2.split(separator: ":").compactMap { Int($0) }
            if hm.count == 2 { r.hour = hm[0]; r.minute = hm[1] }
            RoutineBook.shared.add(r)
        case "routineRun":
            // routineRun <n>: as its Run Now.
            if let r = RoutineBook.shared.routines[nth: Int(a1)] { RoutineBook.shared.run(r.id) }
        case "routineClose":
            // routineClose <n>: the × on its row, folded.
            if let r = RoutineBook.shared.routines[nth: Int(a1)], let run = model.layout.windows.flatMap(\.tabs).first(where: { $0.routineID == r.id }),
               let runs = model.listedRuns(with: run) { model.requestClose(runs) }
        case "routineDue":
            // routineDue <n>: as if its time came while Shannon was closed (last ran two days ago).
            if var r = RoutineBook.shared.routines[nth: Int(a1)] {
                r.lastRun = Date().addingTimeInterval(-2 * 86_400)
                r.created = r.lastRun!
                RoutineBook.shared.update(r)
                RoutineBook.shared.runWhatsDue()
            }
        case "welcome":
            // welcome [none|finish]: the first steps in the first window, left for later, or gone through.
            if a1 == "none" || a1 == "finish" { model.endWelcome(finished: a1 == "finish") } else if let w = model.layout.windows.first?.id { model.welcome(in: w) }
        case "welcomeStep":
            // welcomeStep <0-4>: the step the open welcome shows.
            if let step = Int(a1).flatMap(Onboarding.Step.init(rawValue:)) { Onboarding.shared.step = step }
        case "tour":
            // tour [next|end]: the look around in the first window, on, or over.
            if a1 == "next" { Onboarding.shared.next(model) } else if a1 == "end" { Onboarding.shared.endTour(model) }
            else if let w = model.layout.windows.first?.id { Onboarding.shared.showAround(in: w, model) }
        case "newRoutine":
            if let w = model.layout.windows.first?.id { RoutineBook.shared.startNew(in: w) }
        case "pref":
            // pref <key> <true|false>: sets a Bool preference (needsYouFirst), as its button does;
            // sidebarRail folds the key window's sidebar, for its profile.
            if a1 == "sidebarRail", let w = keyWindowID { model.setRail(w, a2 == "true") }
            else if a2 == "true" || a2 == "false" { UserDefaults.standard.set(a2 == "true", forKey: a1) }
            else { UserDefaults.standard.set(a2, forKey: a1) } // a text one: settingsTab browser.entries
        case "projectDrag":
            // projectDrag <from> <onto> <before|after|drop|end>: a project drag by index, held
            // over another project (a marker shows), dropped there, or ended.
            let ids = model.projects.map(\.id)
            guard let from = ids[nth: Int(a1)], let onto = ids[nth: Int(a2)] else { break }
            switch args[nth: 3] {
            case "end": model.projectDrag = nil; model.projectDropHint = nil
            case "drop":
                model.projectDrag = from
                model.dropProject(on: onto, after: model.projectDropHint?.after ?? true)
            case let place:
                model.projectDrag = from
                model.projectDropHint = ProjectDropHint(project: onto, after: place == "after")
            }
        case "zoom":
            // Zooms the window (animated), as double-clicking its title bar does.
            frontWindow?.zoom(nil)
        case "views":
            // Every terminal container in every window, with what's stacked inside it.
            var out: [String] = []
            func walk(_ v: NSView) {
                if v is TerminalContainer.ContainerView {
                    out.append("container \(v.frame) in \(v.window?.title ?? "-")")
                    for s in v.subviews {
                        out.append("  \(type(of: s)) \(s.frame) layer=\(s.layer != nil) hidden=\(s.isHidden)")
                    }
                }
                v.subviews.forEach(walk)
            }
            NSApp.windows.compactMap { $0 as? TerminalWindow }.compactMap(\.contentView).forEach(walk)
            write(out, to: a1)
        case "wintitle":
            // Appends the front window's title to a file (sample it repeatedly to see animation).
            let t = (frontWindow?.title ?? "-") + "\n"
            if let h = FileHandle(forWritingAtPath: a1) { h.seekToEndOfFile(); h.write(Data(t.utf8)); try? h.close() }
            else { write(t, to: a1) }
        case "seen":
            // As when window N comes to the front.
            if let w = model.layout.windows[nth: Int(a1)] { model.seen(windowID: w.id, reason: "debug") }
        case "resume":
            if let t = activeTab { model.resumeAgent(t.focusedPaneID) }
        case "state":
            // agents, attention and badge, as JSON lines
            var out = ["badge=\(NSApp.dockTile.badgeLabel ?? "-") attention=\(model.attention.count)"]
            let titles = Dictionary(model.layout.windows.flatMap(\.tabs).map { ($0.id, $0.displayTitle) }, uniquingKeysWith: { a, _ in a })
            out.append("activity dots: " + model.activity.compactMap { titles[$0] }.sorted().joined(separator: ", "))
            for (id, a) in model.agents {
                let title = model.layout.location(ofPane: id)?.tab.displayTitle ?? "?"
                out.append("\(title): \(a.status.rawValue) waitingFor=\(a.waitingFor ?? "-") attention=\(model.attentionPanes.contains(id))")
            }
            for tab in model.layout.windows.flatMap(\.tabs) {
                for pane in tab.panes where pane.agentSession != nil || pane.tmuxSession != nil {
                    let rec = model.recovery(pane.id).map { "\($0)" } ?? "-"
                    let which = tab.isSplit ? " pane \(pane.id.uuidString.prefix(4))" : ""
                    out.append("saved \(tab.displayTitle)\(which): claude=\(pane.agentSession?.sessionID ?? "-") cwd=\(pane.agentSession?.cwd ?? "-") tmux=\(pane.tmuxSession?.session ?? "-") \(pane.tmuxSession?.socketArgs ?? []) recovery=\(rec)")
                }
            }
            let path = a1
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                out.insert("notifications=\(settings.authorizationStatus.rawValue) (2=authorized, 1=denied, 0=not asked) alerts=\(settings.alertSetting.rawValue)", at: 0)
                write(out, to: path)
            }
        case "importScan":
            // Dry run: what an import would do, without touching anything.
            let text: String
            do {
                let found = try TerminalAppImport.scan()
                text = TerminalImportPlan.groups(found).map { g in
                    "[\(g.name)]\n" + g.members.map { c in
                        "  \(c.tty) win=\(c.terminalWindowID) sel=\(c.selectedByDefault) title=\(c.tabTitle ?? "-") kind=\(c.kind)"
                    }.joined(separator: "\n")
                }.joined(separator: "\n")
            } catch { text = "error: \(error.localizedDescription)" }
            write(text, to: a1)
        case "importTTYs":
            // Real import, restricted to the given ttys (comma-separated), for tests on throwaway windows.
            let ttys = Set(a1.split(separator: ",").map(String.init))
            if let w = keyWindowID, let found = try? TerminalAppImport.scan() {
                TerminalAppImport.perform(found.filter { ttys.contains($0.tty) }, into: w, model: model) { r in
                    DebugLog.write("import done tabs=\(r.tabs) handedOver=\(r.handedOver) tmux=\(r.tmux) failed=\(r.failed)")
                }
            }
        case "update":
            // update <version|none>: as if that version were downloaded; update restart: the sidebar's button.
            if a1 == "restart" { AppDelegate.restartToUpdate() } else { Updater.shared.pretend(a1 == "none" ? nil : a1) }
        case "star":
            // star: as if the third job had just ended. star give | no: the card's buttons.
            if a1 == "give" { StarAsking.shared.give() } else if a1 == "no" { StarAsking.shared.notNow() } else { StarAsking.shared.pretend() }
        case "resumeAll":
            model.resumeAll()
        case "closeChats":
            // closeChats <window index>: closes every chat in that window, as their x buttons do.
            model.layout.windows[nth: Int(a1) ?? 0]?.tabs.map(\.id).forEach(model.closeTab)
        case "quit":
            RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } } // off the main queue, as ⌘Q is
        case "phoneCode":
            // phoneCode <path>: shows a code for an iPhone, and writes the link in it.
            PhoneDesk.shared.showCode()
            write(PhoneDesk.shared.reception?.invite.link ?? "", to: a1)
        case "phones?":
            // phones? <path>: the phones connected, how each is reached, and iCloud's trouble.
            let desk = PhoneDesk.shared
            write(desk.phones.map { "\($0.name) \($0.id) near \(desk.near.contains($0.id)) heard \(desk.heard[$0.id]?.formatted(.iso8601) ?? "-")" }
                + ["cloud \(PhoneDesk.hasCloud) problem \(desk.awayProblem ?? "-")"], to: a1)
        case "phoneCloud":
            // phoneCloud <path>: plays a phone that's out, through iCloud alone, and writes how long each thing took.
            Task { await self.phoneCloud(a1) }
        case "phoneRemove":
            PhoneDesk.shared.phones.forEach { PhoneDesk.shared.remove($0.id) }
        case "quitNow":
            // As ⌘Q, without asking about running commands or unsaved files.
            app?.quitWithoutAsking = true
            RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        default:
            NSLog("Shannon debug: unknown command \(cmd)")
        }
    }

    /// Every accessible element under one. SwiftUI's nodes answer the methods without declaring the
    /// protocol, so they are asked by name.
    private static func walk(_ element: Any, in window: NSWindow, depth: Int, _ visit: (AXNode, String, Int) -> Void) {
        guard depth < 80, let object = element as? NSObject else { return }
        let node = AXNode(object: object)
        let role = node.string("accessibilityRole")?.replacingOccurrences(of: "AX", with: "") ?? "?"
        if !["Group", "ScrollArea", "Window", "?", "Unknown", "SplitGroup", "List", "Splitter", "ScrollBar"].contains(role) { visit(node, role, depth) }
        for child in node.children { walk(child, in: window, depth: depth + 1, visit) }
    }

    struct AXNode {
        let object: NSObject
        func value(_ name: String) -> Any? {
            let selector = Selector(name)
            return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
        }
        func string(_ name: String) -> String? { value(name) as? String }
        var children: [Any] {
            let own = value("accessibilityChildren") as? [Any] ?? []
            // A window's or view's tree can leave its hosting view out until an assistive app asks.
            if let window = object as? NSWindow, let content = window.contentView { return own + [content] }
            if own.isEmpty, let view = object as? NSView { return view.subviews }
            return own
        }
        var frame: CGRect {
            typealias Get = @convention(c) (NSObject, Selector) -> CGRect
            let selector = Selector(("accessibilityFrame"))
            guard object.responds(to: selector) else { return .zero }
            return unsafeBitCast(object.method(for: selector), to: Get.self)(object, selector)
        }
        func bool(_ name: String) -> Bool {
            typealias Get = @convention(c) (NSObject, Selector) -> Bool
            let selector = Selector(name)
            guard object.responds(to: selector) else { return true }
            return unsafeBitCast(object.method(for: selector), to: Get.self)(object, selector)
        }
    }

    /// capture <png> [n|last]: the first (or nth, or the layout's last) window as the screen composites it, glass and blur included. An app may
    /// capture its own windows without the screen recording permission; the call is gone from the SDK.
    private func capture(to path: String, window index: Int) {
        typealias Create = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let window = NSApp.windows.first(where: { $0 is KeyPanel && $0.isVisible }) ?? (index < 0 ? debugWindow : nil) ?? NSApp.windows.filter({ $0 is TerminalWindow && $0.isVisible }).dropFirst(index).first.map({ $0.attachedSheet ?? $0 }),
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let create = unsafeBitCast(symbol, to: Create.self)
        // That window alone (1 << 3), without its shadow (1 << 0).
        guard let image = create(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue() else { return }
        savePNG(NSBitmapImageRep(cgImage: image), to: path)
    }

    /// Several windows in one picture, front to back.
    private func composite(_ windows: [NSWindow], options: UInt32, to path: String) {
        typealias Create = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        var ids = windows.map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"),
              let list = CFArrayCreate(nil, &ids, ids.count, nil),
              let image = unsafeBitCast(symbol, to: Create.self)(.null, list, options)?.takeRetainedValue() else { return }
        savePNG(NSBitmapImageRep(cgImage: image), to: path)
    }

    /// Draws a view in a window of its own, never on screen, once it had a moment to settle.
    private func draw(_ view: some View, size: NSSize? = nil, after wait: Double = 0.5, to path: String) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size ?? host.fittingSize)
        let holder = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        holder.isReleasedWhenClosed = false // ARC owns it
        holder.contentView = host
        host.layoutSubtreeIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            savePNG(drawing(of: host), to: path)
            holder.close()
        }
    }

    /// A window (the first, or the nth) as it's drawn, its panels over it, without the screen: works while the display sleeps, when
    /// the window server has no picture to give (`capture`). What each web page and conversation shows goes in as a
    /// picture where it is, so what's over and around it still is.
    private func snapshot(to path: String, window index: Int) {
        Task { @MainActor in
            guard let main = NSApp.windows.filter({ $0 is TerminalWindow && $0.isVisible }).dropFirst(index).first, let frame = main.contentView?.superview else { return }
            func family(_ w: NSWindow) -> [NSWindow] { [w] + (w.childWindows ?? []).filter { $0.isVisible }.flatMap(family) }
            let scale = main.backingScaleFactor, size = frame.bounds.size
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return }
            ctx.scaleBy(x: scale, y: scale)
            for window in family(main) + (main.attachedSheet.map { [$0] } ?? []) {
                guard let view = window.contentView?.superview ?? window.contentView, let layer = view.layer else { continue }
                var pictures: [CALayer] = []
                func put(_ image: CGImage, over v: NSView) {
                    guard let host = v.layer else { return }
                    let l = CALayer()
                    l.contents = image
                    l.frame = host.bounds
                    l.zPosition = 1000
                    host.addSublayer(l)
                    pictures.append(l)
                }
                func shown(_ v: NSView) -> Bool { !v.isHiddenOrHasHiddenAncestor && v.bounds.width > 1 && v.bounds.height > 1 }
                func readers(_ v: NSView) -> [NSView] { kind(v).contains("ReaderView") ? [v] : v.subviews.flatMap(readers) }
                for web in views(WKWebView.self, in: view) where shown(web) {
                    let config = WKSnapshotConfiguration()
                    config.afterScreenUpdates = false
                    if let image = try? await web.takeSnapshot(configuration: config), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) { put(cg, over: web) }
                }
                for v in readers(view) + views(TerminalView.self, in: view) where shown(v) {
                    if let picture = drawing(of: v)?.cgImage { put(picture, over: v) }
                }
                CATransaction.flush()
                ctx.saveGState()
                ctx.translateBy(x: window.frame.minX - main.frame.minX, y: window.frame.minY - main.frame.minY)
                if view.isFlipped, !layer.isGeometryFlipped { ctx.translateBy(x: 0, y: view.bounds.height); ctx.scaleBy(x: 1, y: -1) }
                (layer.presentation() ?? layer).render(in: ctx)
                ctx.restoreGState()
                pictures.forEach { $0.removeFromSuperlayer() }
            }
            savePNG(rep, to: path)
        }
    }

    private func phoneCloud(_ path: String) async {
        var lines: [String] = []
        func did(_ what: String) { lines.append(what); write(lines.joined(separator: "\n") + "\n", to: path) }
        func took(_ since: Date) -> String { Date().timeIntervalSince(since).formatted(.number.precision(.fractionLength(1))) + " s" }
        PhoneDesk.shared.showCode()
        guard let (join, pair) = try? PhoneDesk.shared.reception?.invite.accept(phone: "iCloud test") else { return did("no code") }
        let cloud = CloudRoad(pair: pair.id)
        var numbers = Numbering(), list: ChatList?, talk: Talk?, places: Places?, pictures: Pictures?, film: Film?
        func look() async throws {
            for parcel in try await cloud.look(mine: [Parcel.here]).sorted(by: { $0.number < $1.number }) where parcel.kind == .page {
                if parcel.name == Parcel.list, let new = try? pair.open(ChatList.self, parcel, from: .mac) { list = new }
                if parcel.name == Parcel.talk, let new = try? pair.open(Talk.self, parcel, from: .mac) { talk = new }
                if parcel.name == Parcel.places, let new = try? pair.open(Places.self, parcel, from: .mac) { places = new }
                if parcel.name == Parcel.pictures, let new = try? pair.open(Pictures.self, parcel, from: .mac) { pictures = new }
                if parcel.name == Parcel.film, let new = try? pair.open(Film.self, parcel, from: .mac) { film = new }
            }
        }
        func until(_ what: String, _ done: () -> Bool) async -> Bool {
            let start = Date()
            while Date().timeIntervalSince(start) < 60 {
                do { try await look() } catch { did("\(what): \(error)"); if what == "gone" { return true } }
                if done() { did("\(what) after \(took(start))"); return true }
                try? await Task.sleep(for: .seconds(1.8))
            }
            did("\(what): never")
            return false
        }
        do {
            let start = Date()
            try await cloud.join(join, number: numbers.next())
            did("joined in \(took(start))")
            guard await until("list", { list != nil }), let chat = list?.chats.first(where: { $0.state != .needsYou }) else { return }
            func here() async throws { try await cloud.send(pair.page(Parcel.here, Here(isOpen: true, chat: chat.id, earlier: 0, phone: "iCloud test"), from: .phone, number: numbers.next())) }
            try await here()
            guard await until("talk", { talk?.isLoading == false }) else { return }
            var queue = OrderQueue()
            for n in 1...3 {
                let order = queue.add(.say(chat: chat.id, "message \(n) by iCloud", photos: []))
                try await here()
                try await cloud.send(pair.order(order))
                _ = await until("message \(n) heard") { list?.outcomes.contains { $0.id == order.id } == true }
                _ = await until("message \(n) answered") { talk?.parts.contains { if case .said(let text, _) = $0.kind { text.contains("message \(n) by") } else { false } } == true }
            }
            var there = Here(isOpen: true, phone: "iCloud test")
            there.place = Place.videos.rawValue
            func at() async throws { there.at = Date(); try await cloud.send(pair.page(Parcel.here, there, from: .phone, number: numbers.next())) }
            try await at()
            if await until("places", { places?.videos.isEmpty == false }), let videos = places?.videos {
                there.pictures = videos.compactMap(\.picture)
                try await at()
                _ = await until("pictures") { pictures?.all.isEmpty == false }
                did("pictures \(pictures?.all.values.map(\.count) ?? [])")
                if let first = videos.first(where: { $0.name.contains("tour") }) ?? videos.first {
                    there.film = first.id
                    there.filmHas = 0
                    try await at()
                    _ = await until("film") { film?.video == first.id }
                    did("film \(film?.data.count ?? 0) bytes, \(film?.problem ?? "whole")")
                }
            }
            do { try await cloud.subscribe([.needsYou: "A chat needs you", .done: "A chat is done"]); did("subscribed") } catch { did("subscribe: \(error)") }
            do { try await cloud.listen(as: .phone); did("listens") } catch { did("listen: \(error)") }
            do { try await cloud.tell(.done, pair.page(Parcel.note + UUID().uuidString, News(chat: chat.id, title: "A test", place: "", isDone: true), from: .mac, number: numbers.next())); did("told") } catch { did("tell: \(error)") }
            PhoneDesk.shared.remove(pair.id)
            _ = await until("gone") { false }
        } catch { did("\(error)") }
        did("over")
    }

}

#endif
