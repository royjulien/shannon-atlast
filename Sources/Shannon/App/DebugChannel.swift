#if DEBUG
import AppKit
import SwiftUI
import UserNotifications
import WebKit
import SwiftTerm
import ShannonCore
import AtlastKit

/// Dev-only remote control, enabled with SHANNON_DEBUG=1. Lets scripts
/// drive the app and snapshot windows without Screen Recording permission:
///
///   scripts/debug.sh snapshot /tmp/out.png
///   scripts/debug.sh newTab [end] | newTabInGroup | sidebar | restoreClip N | pasteClip N | group Name color | rename Title | collapse | select N
///   scripts/debug.sh type 'ls -la\n' | dump /tmp/layout.json | moveTabToNewWindow
///   scripts/debug.sh split [down] | closePane | focusPane next|prev|left|right|up|down
/// UI state only the debug channel drives (a script can't hover).
@MainActor
@Observable
final class DebugUI {
    static let shared = DebugUI()
    var subagentPopover: String?
    /// Seamless: as if the pointer were over the floating chat.
    var dockHover = false
    /// Every edge you can drag, as if the pointer were on it.
    var edges = false
}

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

    private var filming = false

    private func holdQuit(_ held: Int, again: Int?) {
        guard let window = NSApp.orderedWindows.first(where: { $0 is TerminalWindow }) else { return }
        func post(_ type: NSEvent.EventType, repeating: Bool = false) {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: "q", charactersIgnoringModifiers: "q",
                                               isARepeat: repeating, keyCode: 12) else { return }
            NSApp.postEvent(event, atStart: false)
        }
        @MainActor func press(_ ms: Int) async {
            QuitWatch.shared.pretendDown = true
            post(.keyDown)
            let end = ContinuousClock.now + .milliseconds(ms)
            while ContinuousClock.now < end {
                try? await Task.sleep(for: .milliseconds(min(90, max(1, ms))))
                if ContinuousClock.now < end { post(.keyDown, repeating: true) }
            }
            QuitWatch.shared.pretendDown = false
            post(.keyUp)
        }
        Task { @MainActor in
            await press(held)
            if let again { try? await Task.sleep(for: .milliseconds(again)); await press(80) }
        }
    }

    /// The mouse on a web tab, as macOS sends it, without moving yours.
    private func pullTab(_ steps: [String], window index: Int, tab: Int) {
        guard model.layout.windows.indices.contains(index) else { return }
        let id = model.layout.windows[index].id, top = NSScreen.screens[0].frame.maxY
        guard let window = model.nsWindow(id), let start = model.atlast(id).debugTab(tab) else { return DebugLog.write("pullTab: no tab \(tab) in \(index)") }
        let frame = window.frame
        var at = start
        BackgroundCopy.takesPress(at: NSPoint(x: start.x - frame.minX, y: start.y - frame.minY), in: window)
        func post(_ type: NSEvent.EventType, _ point: CGPoint) {
            AtlastWindow.debugPointer = point
            let local = NSPoint(x: point.x - frame.minX, y: point.y - frame.minY)
            guard let event = NSEvent.mouseEvent(with: type, location: local, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(event, atStart: false)
        }
        Task { @MainActor in
            // The pointer comes over the tab first, as it always does.
            (window as? TerminalWindow)?.holdStill(at: NSPoint(x: at.x - frame.minX, y: at.y - frame.minY))
            try? await Task.sleep(for: .milliseconds(30))
            post(.leftMouseDown, at)
            @MainActor func glide(to end: CGPoint, _ count: Int = 6) async {
                let from = at
                for i in 1...count {
                    try? await Task.sleep(for: .milliseconds(16))
                    at = CGPoint(x: from.x + (end.x - from.x) * Double(i) / Double(count), y: from.y + (end.y - from.y) * Double(i) / Double(count))
                    post(.leftMouseDragged, at)
                }
            }
            for step in steps {
                let part = step.components(separatedBy: ":")
                switch part[0] {
                case "up":
                    try? await Task.sleep(for: .milliseconds(16))
                    post(.leftMouseUp, at)
                case "hold": try? await Task.sleep(for: .milliseconds(Int(part[1]) ?? 0))
                case "esc":
                    if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                    context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53) { NSApp.postEvent(event, atStart: false) }
                    try? await Task.sleep(for: .milliseconds(16))
                case "close": model.atlast(id).selectTab(number: tab + 1); model.atlast(id).closeTab()
                case "shut": if let n = Int(part[1]), model.layout.windows.indices.contains(n) { model.nsWindow(model.layout.windows[n].id)?.close() }
                case "strip":
                    guard let n = Int(part[1]), model.layout.windows.indices.contains(n), let band = model.atlast(model.layout.windows[n].id).debugBand else { continue }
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
        let a1 = args.count > 1 ? args[1] : ""
        let a2 = args.count > 2 ? args[2] : ""
        switch cmd {
        case "snapshot":
            snapshot(to: a1, window: Int(a2) ?? 0)
        case "capture":
            capture(to: a1, window: a2 == "last" ? -1 : Int(a2) ?? 0)
        case "click", "move":
            // click|move <x> <y>: the mouse in the first window, in points from its top left.
            if let window = debugWindow, let x = Double(a1), let y = Double(a2) {
                let point = NSPoint(x: x, y: window.frame.height - y)
                for type in cmd == "click" ? [NSEvent.EventType.leftMouseDown, .leftMouseUp] : [.mouseMoved] {
                    if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
            }
        case "openPage":
            // openPage <url>: a new web tab at that address, in the first window.
            if let w = keyWindowID ?? model.layout.windows.first?.id, let url = URL(string: a1) { model.showPage(in: w); model.atlast(w).open(url) }
        case "privateTab":
            // privateTab: as ⌥⌘N, in the first window.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.showPage(in: w); model.atlast(w).newPrivateTab() }
        case "closeWebTab":
            // closeWebTab: as ⌘W on a page, in the first window.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).closeTab() }
        case "webTab":
            // webTab <n>: the window's nth web tab, as ⌘1…9 on a page.
            if let w = keyWindowID ?? model.layout.windows.first?.id, let n = Int(a1) { model.atlast(w).selectTab(number: n) }
        case "inspector?":
            // inspector? <path> [js]: the active page's Web Inspector: shown or not, and what it shows.
            if let w = keyWindowID ?? model.layout.windows.first?.id {
                let atlast = model.atlast(w)
                Task { let state = await atlast.debugInspector(js: a2.isEmpty ? nil : a2); try? state.write(toFile: a1, atomically: true, encoding: .utf8) }
            }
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
                    try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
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
                    try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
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
                try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
            }
        case "rest":
            // rest <x> <y>: the pointer at a point of the window (from its content's top left), as its own tracking
            // reports it (TerminalWindow.onPointer): in Stacked, on the edge of the card underneath, it comes up.
            if let w = keyWindowID ?? model.layout.windows.first?.id, let x = Double(a1), let y = Double(a2) {
                model.pointer(at: CGPoint(x: x, y: y), in: w)
            }
        case "hit":
            // hit <x> <y> <path>: the views under a point of the first window.
            if let window = debugWindow, let x = Double(a1), let y = Double(a2), args.count > 3 {
                var chain: [String] = []
                var view = window.contentView?.superview?.hitTest(NSPoint(x: x, y: window.frame.height - y))
                while let v = view, chain.count < 8 { chain.append("\(type(of: v)) \(v.frame) moves:\(v.mouseDownCanMoveWindow)"); view = v.superview }
                try? chain.joined(separator: "\n").write(toFile: args[3], atomically: true, encoding: .utf8)
            }
        case "wheel":
            // wheel <x> <y> <dy> [steps] [mouse]: scrolls at a point of the first window, in points from its top
            // left, as a trackpad does (a gesture in phases), or a mouse's wheel.
            if let window = debugWindow, let x = Double(a1), let y = Double(a2),
               let dy = Int32(args.count > 3 ? args[3] : "-40") {
                let steps = args.count > 4 ? Int(args[4]) ?? 10 : 10, mouse = args.count > 5 && args[5] == "mouse"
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
                    if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        switch type {
                        case .leftMouseDown: view?.mouseDown(with: event)
                        case .leftMouseUp: view?.mouseUp(with: event)
                        default: view?.mouseDragged(with: event)
                        }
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
                        guard let event = NSEvent.mouseEvent(with: down ? .leftMouseDown : .leftMouseUp, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1) else { return }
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
            try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
        case "pullTab":
            // pullTab <window> <tab> <step>…: a web tab dragged with the mouse, a step each 16 ms. Windows as in the
            // layout. Steps: "x,y" to a point on the screen (y down from the top); "+x,y" by that much; "strip:<window>:<share>"
            // to a window's row; "esc"; "close" the tab, "shut:<window>" a window meanwhile; "hold:<ms>"; "up" lets go.
            pullTab(args.dropFirst(3).map { $0 }, window: Int(a1) ?? 0, tab: Int(a2) ?? 0)
        case "moveTab":
            // moveTab <window> <n>: "Move Tab to New Window".
            if let w = Int(a1), let n = Int(a2), model.layout.windows.indices.contains(w) { model.atlast(model.layout.windows[w].id).debugMoveToNewWindow(n) }
        case "mode?":
            // mode? <path>: whether the first window shows the page or the chat, and its tabs.
            if let w = model.layout.windows.first {
                try? "\(model.view(of: w.id).rawValue) active \(w.activeTab?.displayTitle ?? "-") of \(w.tabs.count) place \(model.place(of: w.id)?.rawValue ?? "-") profile \(model.atlast(w.id).homeProfileID)".write(toFile: a1, atomically: true, encoding: .utf8)
            }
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
                        try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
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
            try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
        case "front?":
            // front? <path>: the window in front of the others, and how many there are.
            let open = NSApp.orderedWindows.filter { $0 is TerminalWindow }
            let ids = open.compactMap { ($0 as? TerminalWindow)?.windowID.uuidString.prefix(4) }.joined(separator: " ")
            try? "\(open.first?.windowNumber ?? 0) of \(open.map(\.windowNumber).sorted()) front-to-back \(ids) saved \(AppModel.savedWindowOrder.map { $0.uuidString.prefix(4) }.joined(separator: " "))".write(toFile: a1, atomically: true, encoding: .utf8)
        case "pageChat":
            // pageChat floating|below|hidden [height]
            model.pageChat = AppModel.PageChat(rawValue: a1) ?? .floating
            if let h = Double(a2) { model.pageChatHeight = h }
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
            typealias CreateAll = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"),
                  let main = NSApp.windows.first(where: { $0 is TerminalWindow && $0.isVisible }) else { return }
            func family(_ w: NSWindow) -> [NSWindow] { [w] + (w.childWindows ?? []).flatMap(family) }
            var ids = family(main).reversed().map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
            guard let list = CFArrayCreate(nil, &ids, ids.count, nil),
                  let image = unsafeBitCast(symbol, to: CreateAll.self)(.null, list, 1 << 0)?.takeRetainedValue() else { return }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: a1))
        case "scene":
            // scene <png>: every window of the copy as they lie over each other, panels too (a tab held out of its row).
            typealias CreateAll = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return }
            var ids = NSApp.windows.filter { $0.isVisible && $0.frame.width > 1 && $0.frame.minX > -5000 }
                .sorted { ($0 is NSPanel ? -1 : $0.orderedIndex) < ($1 is NSPanel ? -1 : $1.orderedIndex) }
                .map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
            guard let list = CFArrayCreate(nil, &ids, ids.count, nil),
                  let image = unsafeBitCast(symbol, to: CreateAll.self)(.null, list, 0)?.takeRetainedValue() else { return }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: a1))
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
            try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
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
                var lines = ["window \(window.frame) full screen \(window.styleMask.contains(.fullScreen)) vibe \(BrowserVibe.current)"]
                var view: NSView? = close
                while let v = view { lines.append("\(type(of: v)) \(v.frame)"); view = v.superview }
                try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
            }
        case "atlastOpen":
            if let w = keyWindowID ?? model.layout.windows.first?.id, let url = URL(string: a1) { model.atlast(w).open(url) }
        case "atlastClose":
            // Closes the page's tab.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).closeTab() }
        case "atlastJS":
            // atlastJS <script>: runs it in the shown tab, as from a click.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).debugEval(args.dropFirst().joined(separator: " ")) }
        case "atlastInfo":
            if let w = keyWindowID ?? model.layout.windows.first?.id {
                try? model.atlast(w).debugState.write(toFile: a1, atomically: true, encoding: .utf8)
            }
        case "aiInstall":
            // aiInstall <ai>: installs it as Settings › AI's Install does.
            if let ai = AIProvider(rawValue: a1) { AISetup.shared.install(ai) }
        case "aiJob":
            // aiJob <ai> <path>: what its install or sign-in is doing, and what it printed.
            if let ai = AIProvider(rawValue: a1) {
                let job = AISetup.shared.job(ai)
                let line = job.map { "\($0.kind) \($0.step) \($0.fraction.map { String(format: "%.2f", $0) } ?? "-") failure \($0.failure ?? "-")" } ?? "none"
                try? (line + "\n---\n" + (AISetup.shared.logs[ai] ?? "")).write(toFile: a2, atomically: true, encoding: .utf8)
            }
        case "atlastValue":
            // atlastValue <path> <script>: what the script returns in the shown page.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).debugEval(args.dropFirst(2).joined(separator: " "), to: a1) }
        case "siteAccess":
            // siteAccess allow|deny: answers the shown page's microphone or camera card.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).debugSiteAccess(a1 == "allow") }
        case "pageAsks":
            // pageAsks microphone|camera|passkey: that card, as if the shown page had asked.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).debugAsk(a1) }
        case "atlastSelect":
            // atlastSelect <index>: goes to that tab.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).debugSelect(Int(a1) ?? 0) }
        case "autofillMenu":
            // autofillMenu <path>: the rows of the menu under the page's field; a path ending in .png gets its picture.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).debugAutofill(to: a1) }
        case "cards":
            // cards <path>|keep [date]|never|dismiss|forget: the offer to keep a card, in the window in front.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).debugCards(a1, a2) }
        case "atlastFocusPage":
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).focusPage() }
        case "atlastFocus":
            // atlastFocus <path>: where the keyboard is, and the focused element of the shown page.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).debugFocus(to: a1) }
        case "atlastMedia":
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).debugMedia(a1) }
        case "bench":
            // bench <sites file> <output json> [rounds] [block list json file]: page loads, cold, three ways.
            let sites = ((try? String(contentsOfFile: a1, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { URL(string: String($0)) }
            let block = args.count > 4 ? try? String(contentsOfFile: args[4], encoding: .utf8) : nil
            AtlastWindow.debugBench(sites: sites, rounds: Int(args.count > 3 ? args[3] : "") ?? 3, blockList: block, output: URL(fileURLWithPath: a2),
                                    compareOnly: args.count > 5 && args[5] == "compare")
        case "atlastAhead":
            // atlastAhead <address> on|off <typing seconds> <output>: Return in a new tab, timed.
            if let w = keyWindowID ?? model.layout.windows.first?.id, args.count > 4 {
                model.atlast(w).debugAhead(a1, ahead: a2 == "on", typing: Double(args[3]) ?? 1, output: URL(fileURLWithPath: args[4]))
            }
        case "aiSession":
            // aiSession <claude|openai|grok|google> [model] [effort]: a new session with that AI.
            if let w = keyWindowID ?? model.layout.windows.first?.id, let ai = AIProvider(rawValue: a1) {
                model.newSession(with: ai, model: a2.isEmpty ? nil : a2, effort: args.count > 3 ? args[3] : nil, in: w)
            }
        case "atlastSnap":
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.atlast(w).snapshotPage(to: a1) }
        case "front":
            NSApp.windows.compactMap { $0 as? TerminalWindow }.first?.orderFrontRegardless()
        case "back":
            NSApp.windows.compactMap { $0 as? TerminalWindow }.first?.orderBack(nil)
        case "typeLine":
            // Types a line into the first window's active pane and presses Return.
            if let w = keyWindowID ?? model.layout.windows.first?.id, let pane = model.window(w)?.activeTab?.focusedPaneID {
                model.send(a1, toPane: pane, pressReturn: true, focus: false)
            }
        case "typeTo":
            // typeTo <window> <tab> <line> [key]: the same in the nth window's nth session, both from 0; `key`: only
            // those keys, as pressed in its terminal.
            if let w = Int(a1), let t = Int(a2), args.count > 3, model.layout.windows.indices.contains(w), model.layout.windows[w].tabs.indices.contains(t) {
                let pane = model.layout.windows[w].tabs[t].focusedPaneID
                if args.last == "key" { model.sessions.existing(pane)?.view.send(txt: args[3]) } else { model.send(args[3], toPane: pane, pressReturn: true, focus: false) }
            }
        case "inFront":
            // inFront <n>: the nth window (from 0) over this copy's others, as when you click it.
            if let n = Int(a1), model.layout.windows.indices.contains(n) { model.windows?.focusWindow(for: model.layout.windows[n].id) }
        case "newsPointer":
            // newsPointer <circle|card> <on|off>: the pointer resting there, in the last window. SwiftUI says so only in a
            // window that's in front, which this copy's never is.
            if let w = model.layout.windows.last?.id { model.news.pointer(on: a1 == "card" ? .card : .circle, a2 == "on", in: w) }
        case "news?":
            // news? <path>: the card that's open, what there is, whose circle pulses and where the circles are.
            func name(_ id: UUID) -> String { String(id.uuidString.prefix(4)) }
            let news = model.news
            try? """
                card \(news.card.map { "\(name($0.item.chat)) \($0.item.asking ? "asks" : "done") in \(name($0.window))" } ?? "-")
                news \(news.news.map { "\(name($0.chat)) \($0.asking ? "asks" : "done")" })
                pulsing \(news.pulsing.map(name)) places \(news.places.map { "\(name($0)) \($1)" })
                """.write(toFile: a1, atomically: true, encoding: .utf8)
        case "rawKey":
            // Presses a key in the first window's active pane: down, up, enter or esc.
            if let w = keyWindowID ?? model.layout.windows.first?.id, let pane = model.window(w)?.activeTab?.focusedPaneID {
                let keys = ["down": "\u{1B}[B", "up": "\u{1B}[A", "enter": "\r", "esc": "\u{1B}", "ctrlc": "\u{3}"]
                if let key = keys[a1] { model.sessions.existing(pane)?.view.send(txt: key) }
            }
        case "fullAnswer":
            if let w = keyWindowID ?? model.layout.windows.first?.id {
                if a1 == "off" { model.seamlessAnswerOpen.remove(w) } else { model.seamlessAnswerOpen.insert(w) }
            }
        case "profile":
            // profile <id> [window index]: that window's browser goes to the profile, as its profile menu does.
            let n = Int(a2) ?? 0
            if model.layout.windows.indices.contains(n) { model.atlast(model.layout.windows[n].id).show(profile: a1) }
        case "profileWindow":
            // profileWindow <id>: a window opened for a profile, as the profile menu's Open in New Window does.
            model.openProfileWindow()?.show(profile: a1)
        case "profiles?":
            // profiles? <path>: each window's profile, as its browser has it, and its two sidebars.
            try? model.layout.windows.map { "\($0.tabs.count) tabs: \(model.atlast($0.id).homeProfileID) (saved \($0.browserProfile ?? "-")) left \(model.isRail($0.id) ? "folded" : "open") right \(model.isSidebarOpen($0.id) ? "open" : "closed")" }
                .joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
        case "vibe":
            model.browserVibe = BrowserVibe(rawValue: a1) ?? .safari
        case "linkTo":
            // linkTo <url>: keeps that page with the active chat, as the link between them does.
            if let w = keyWindowID ?? model.layout.windows.first?.id, let tab = model.window(w)?.activeTab { model.link(tab.id, to: URL(string: a1)) }
        case "useSide":
            // useSide chat|page: as clicking in that half does.
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.use(a1 == "page" ? .page : .chat, in: w) }
        case "pickView":
            // pickView chat|both|stack|web: as ⌃⌘1–4 do, animated.
            if let w = keyWindowID ?? model.layout.windows.first?.id, let view = WindowStage.View(rawValue: a1) {
                withAnimation(.snappy(duration: 0.2)) { model.pick(view, in: w) }
            }
        case "browse":
            if let w = keyWindowID ?? model.layout.windows.first?.id { model.pick(a1 == "off" ? .chat : a1 == "both" ? .both : .web, in: w) }
        case "newTab":
            if let w = keyWindowID { model.newTab(in: w, nextToActive: a1 != "end") }
        case "split":
            // split [down]: splits the focused pane of the active tab.
            if let w = keyWindowID { model.splitPane(inWindow: w, axis: a1 == "down" ? .vertical : .horizontal) }
        case "closePane":
            if let t = activeTab { model.closePane(t.focusedPaneID) }
        case "focusPane":
            // focusPane next|prev|left|right|up|down
            guard let w = keyWindowID else { return }
            switch a1 {
            case "prev": model.focusPane(inWindow: w, by: -1)
            case "left": model.focusPane(inWindow: w, toward: .left)
            case "right": model.focusPane(inWindow: w, toward: .right)
            case "up": model.focusPane(inWindow: w, toward: .up)
            case "down": model.focusPane(inWindow: w, toward: .down)
            default: model.focusPane(inWindow: w, by: 1)
            }
        case "newTabInGroup":
            if let g = activeTab?.groupID { model.newTab(inGroup: g) }
        case "sidebar":
            // sidebar [window]: opens or closes the right panel, in the nth window or the one with the keyboard.
            if let w = Int(a1).flatMap({ model.layout.windows.indices.contains($0) ? model.layout.windows[$0].id : nil }) ?? keyWindowID { model.toggleSidebar(w) }
        case "panel":
            // panel <what> [argument]: the right panel's project, as its buttons do it. dump <path>: where it stands.
            guard let w = keyWindowID ?? model.layout.windows.first?.id, let desk = model.projectDesk(in: w) else { return DebugLog.write("panel: no project") }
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
                func page(in view: NSView) -> DiffTextView? { view as? DiffTextView ?? view.subviews.lazy.compactMap(page).first }
                debugWindow?.contentView.flatMap(page)?.clicked(onLink: DiffPage.showLong + (rest.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""), at: 0)
            case "dump":
                let l = desk.local, m = desk.mine
                let lines = ["root \(desk.root) copy \(l?.isCopy == true) list \(desk.list?.rawValue ?? "-") merged \((desk.merged ?? []).map(\.number))", "github \(desk.github)", "branch \(l?.branch ?? "-") base \(l?.base ?? "-") ahead \(l?.ahead ?? 0) unpushed \(l?.unpushed ?? 0) unfinished \(l?.unfinished ?? "-")",
                             "mine \(m.map { "#\($0.number) \($0.state) “\($0.title)” \($0.mergeState ?? "-")" } ?? "-")", "open \(desk.open.map(\.number))",
                             "working \(desk.working ?? "-") steps \(desk.steps) at \(desk.stepAt) \(desk.stepSays ?? "")", "problem \(desk.problem.map { "\($0.title) | \($0.text) | newer \($0.getsNewer) ask \($0.ask != nil)" } ?? "-")",
                             "title \(desk.title ?? "-")", "body \(desk.body ?? "-")", "review \(model.review(in: w).map { "\($0.current ?? "-") whole \($0.whole ?? "-") of \($0.files.count)" } ?? "-")"]
                    + (l?.files ?? []).map { "\($0.uncommitted ? (desk.isTicked($0) ? "[x]" : "[ ]") : "   ") \($0.kind) \($0.path) +\($0.added) -\($0.removed)\($0.binary ? " binary" : "")" }
                func pages(in view: NSView) -> [DiffTextView] { (view as? DiffTextView).map { [$0] } ?? view.subviews.flatMap(pages) }
                let page = NSApp.windows.flatMap { $0.contentView.map(pages) ?? [] }.map { t in
                    "page \(t.frame) clip \(t.enclosingScrollView?.contentView.bounds ?? .zero) top \(t.firstVisibleRow().map { "\($0)" } ?? "-") keyboard \(t.window?.firstResponder === t)"
                }
                try? (lines + page).joined(separator: "\n").write(toFile: rest, atomically: true, encoding: .utf8)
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
            guard let w = keyWindowID ?? model.layout.windows.first?.id else { return }
            if !a2.isEmpty { UserDefaults.standard.set(a2, forKey: "settingsTab") }
            let host = NSHostingView(rootView: SettingsView(windowID: w, model: model))
            host.frame = NSRect(x: 0, y: 0, width: 900, height: 640)
            let holder = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            holder.isReleasedWhenClosed = false // ARC owns it
            holder.contentView = host
            host.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: a1))
                holder.close()
            }
        case "dictationCheck":
            // dictationCheck <path>: for each message field, the views above it that clip, and whether macOS's
            // cursor accessories (dictation's languages) would show: none of them may be empty.
            var lines: [String] = []
            func fields(in view: NSView) -> [BlockCursorTextView] {
                (view as? BlockCursorTextView).map { [$0] } ?? view.subviews.flatMap(fields)
            }
            for window in NSApp.windows where window.isVisible {
                for field in window.contentView.map(fields) ?? [] {
                    lines.append("field in \(type(of: window)) \(field.frame) visible \(field.visibleRect) answers \(["documentVisibleRect", "unionRectInVisibleSelectedRange", "preferredTextAccessoryPlacement"].filter { field.responds(to: NSSelectorFromString($0)) }) docVisible \(field.documentVisibleRect) union \(field.unionRectInVisibleSelectedRange) caretOnScreen \(field.firstRect(forCharacterRange: field.selectedRange(), actualRange: nil)) inWindow \(field.window != nil) hidden \(field.isHiddenOrHasHiddenAncestor) alpha \(field.alphaValue)")
                    var sup: NSView? = field.superview
                    var chain: [String] = []
                    while let v = sup { if v.alphaValue < 1 || v.isHidden || v.layer?.opacity ?? 1 < 1 { chain.append("\(type(of: v)) alpha \(v.alphaValue) layerOpacity \(v.layer?.opacity ?? 1)") }; sup = v.superview }
                    if !chain.isEmpty { lines.append("  faded above: " + chain.joined(separator: "; ")) }
                    lines.append("  indicator views: " + field.subviews.map { "\(type(of: $0)) \($0.frame) hidden \($0.isHidden)" }.joined(separator: ", "))
                    if let scroll = field.enclosingScrollView {
                        lines.append("  scroll \(scroll.frame) insets \(scroll.contentInsets) auto \(scroll.automaticallyAdjustsContentInsets) content \(scroll.contentSize)")
                    }
                    var view: NSView? = field
                    while let v = view {
                        if v.clipsToBounds {
                            let bad = v.frame.isEmpty || v.visibleRect.isEmpty
                            lines.append("  \(bad ? "EMPTY" : "ok   ") \(type(of: v)) frame \(v.frame) visible \(v.visibleRect)")
                        }
                        view = v.superview
                    }
                }
            }
            try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
        case "guideSnapshot":
            // guideSnapshot <permission> <path>: draws the System Settings guide for that permission to a PNG.
            guard let p = MacPermission(rawValue: a1) else { return }
            let host = NSHostingView(rootView: GuideCard(permission: p).padding(20))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let holder = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            holder.isReleasedWhenClosed = false
            holder.contentView = host
            host.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: a2))
                holder.close()
            }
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
                              let event = NSEvent.mouseEvent(with: .mouseMoved, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { continue }
                        owner.mouseMoved(with: event)
                    }
                    view.subviews.forEach(tell)
                }
                window.contentView.map(tell)
                let until = Date.now.addingTimeInterval(args.count > 3 ? Double(args[3]) ?? 0 : 0)
                Task { while Date.now < until { try? await Task.sleep(for: .milliseconds(15)); window.contentView.map(tell) } }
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
                try? (text + "\nmovable: \(window.isMovable) watching: \(watched)").write(toFile: a1, atomically: true, encoding: .utf8)
            }
        case "tabRow?":
            // tabRow? <path> <x,y>…: for each point (from the first window's top left), whether a press there
            // holds the window still for a tab.
            if let window = debugWindow as? TerminalWindow {
                let answers = args.dropFirst(2).map { p -> String in
                    let n = p.split(separator: ",").compactMap { Double($0) }
                    return "\(p) \(window.onTabRow?(CGPoint(x: n[0], y: n[1])) ?? false)"
                }
                try? answers.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
            }
        case "pickPermission":
            // pickPermission <id> [ai]: as if picked in the active chat's Permissions menu.
            if let pane = activeTab?.focusedPaneID {
                model.pickPermission(a1, ai: AIProvider(rawValue: a2) ?? model.ai(ofPane: pane) ?? .claude, inPane: pane)
            }
        case "permission?":
            // permission? <ai> <path>: the active chat's mode, as Chat shows it.
            if let pane = activeTab?.focusedPaneID, let ai = AIProvider(rawValue: a1) {
                try? "\(model.permission(ofPane: pane, ai: ai) ?? "-") \(model.permissionTrouble[pane] ?? "")".write(toFile: a2, atomically: true, encoding: .utf8)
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
            let host = NSHostingView(rootView: PlanUsageDetails(ai: model.ai(ofPane: pane) ?? .claude) {}.fixedSize())
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let holder = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            holder.isReleasedWhenClosed = false
            holder.contentView = host
            host.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: a1))
                holder.close()
            }
        case "plan?":
            // plan? <path>: asks how much of the plan is used, now; then writes what the chat on screen says of it.
            PlanWatch.shared.refresh(ifOlderThan: 0)
            guard let pane = activeTab?.focusedPaneID else { return }
            let ai = model.ai(ofPane: pane) ?? .claude, name = model.pickedClaudeModel(ofPane: pane) ?? model.agents[pane]?.usage?.model
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                try? "\(ai.rawValue) \(name ?? "-"): \(PlanWatch.shared.usage[ai]?.line(model: name, now: Date()).map { "\($0.text) [\($0.level)]" } ?? "nothing")"
                    .write(toFile: a1, atomically: true, encoding: .utf8)
            }
        case "openSettings":
            // openSettings <path>: toggles the Settings panel, draws it to a PNG, its frame and the window's to <path>.txt.
            guard let w = keyWindowID ?? model.layout.windows.first?.id else { return }
            SettingsPanel.shared.toggle(windowID: w, model: model)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                guard let panel = NSApp.windows.first(where: { $0 is KeyPanel && $0.isVisible }),
                      let view = panel.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: a1))
                let info = "panel \(panel.frame) parent \(panel.parent?.frame ?? .zero) key \(panel.isKeyWindow)"
                try? info.write(toFile: a1 + ".txt", atomically: true, encoding: .utf8)
            }
        case "readerType":
            // readerType <text>: types into the focused text (Chat's message field, a file), as the keyboard does.
            guard let window = NSApp.orderedWindows.first(where: { $0 is TerminalWindow }),
                  let field = window.firstResponder as? NSTextView else { return } // Chat's field, or a file editor
            field.insertText(a1, replacementRange: field.selectedRange())
        case "responder":
            // responder <path>: the key window and its first responder.
            let w = NSApp.keyWindow ?? NSApp.orderedWindows.first { $0 is TerminalWindow }
            try? "key=\(w.map { String(describing: type(of: $0)) } ?? "nil") responder=\(w?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil") ordered=\(NSApp.orderedWindows.map { String(describing: type(of: $0)) })"
                .write(toFile: a1, atomically: true, encoding: .utf8)
        case "screen":
            // screen <path>: the active pane's visible rows, as text.
            guard let t = activeTab, let term = model.sessions.existing(t.focusedPaneID)?.view.getTerminal() else { return }
            let rows = (0..<term.rows).map { term.getLine(row: $0)?.translateToString(trimRight: true) ?? "" }
            try? rows.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
        case "pickDialog":
            // pickDialog <n>: as a click on option n of the AI's dialog in the chat.
            guard let t = activeTab, let s = model.sessions.existing(t.focusedPaneID),
                  let open = s.openDialog(waiting: model.agents[t.focusedPaneID]?.status == .waiting) else { return }
            let options = DialogOption.parse(open.text, by: open.ai).compactMap { $0 }
            if let current = options.first(where: \.selected)?.number, let option = options.first(where: { $0.number == Int(a1) }) {
                model.pickDialogOption(option, from: current, in: t.focusedPaneID)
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
            try? lines.joined(separator: "\n").write(toFile: a2, atomically: true, encoding: .utf8)
        case "showSteps":
            // Flips "Show steps" in the active tab's focused pane, as its header's checkbox does.
            if let t = activeTab { model.toggleFocus(t.focusedPaneID) }
        case "readerStats?":
            // readerStats? <file>: how often Chat read its file (open, poll, earlier, later) since the last ask.
            let text = ConversationFeed.stats.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: "\n")
            ConversationFeed.stats = [:]
            try? ConversationFeed.trace.joined(separator: "\n").write(toFile: a1 + ".trace", atomically: true, encoding: .utf8)
            ConversationFeed.trace = []
            try? text.write(toFile: a1, atomically: true, encoding: .utf8)
        case "readerScroll":
            // Chat jumps to "top", "bottom", "latest" (as its button does) or a y, as a fast scroll would.
            model.debugScroll = (a1, UUID())
        case "runCommand":
            // Runs saved command N in the active tab, as clicking its row does.
            if let w = keyWindowID, let i = Int(a1), model.commands.items.indices.contains(i) {
                model.run(model.commands.items[i], inWindow: w)
            }
        case "restoreClip":
            // Puts history entry N back on the clipboard, as clicking the row does.
            if let i = Int(a1), model.clipboard.entries.indices.contains(i) {
                model.clipboard.restore(model.clipboard.entries[i])
            }
        case "pasteClip":
            // Pastes history entry N (0 = newest) into the active tab: its text, or its files' paths, each with a space after
            // (a picture is saved as a file first).
            if let t = activeTab, let i = Int(a1), model.clipboard.entries.indices.contains(i) {
                let entry = model.clipboard.entries[i]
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
                SubagentPopover(agent: agent, stale: false, transcriptPath: a1)))
            w.title = "Subagent"
            w.makeKeyAndOrderFront(nil)
            debugWindows.append(w)
        case "dockHover":
            // dockHover on|off: as moving the pointer over Seamless's floating chat, or away.
            DebugUI.shared.dockHover = a1 == "on"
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
            if let n = Int(a1), model.layout.windows.indices.contains(n) { model.nsWindow(model.layout.windows[n].id)?.close() }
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
                try? (names + ["active: \(window.activeTab?.displayTitle ?? "-")"]).joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
            }
        case "markTab":
            // Tab N (1-based, strip order) as its context menu would: "unread", "read", "important", "unimportant".
            if let w = keyWindowID, let n = Int(a2), let tabs = model.window(w)?.tabs, tabs.indices.contains(n - 1) {
                let id = tabs[n - 1].id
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
            var p: NSView? = v.superview
            while let x = p { lines.append("  ancestor \(type(of: x)) opaque=\(x.isOpaque) layerBG=\(String(describing: x.layer?.backgroundColor))"); p = x.superview }
            try? lines.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
        case "shift":
            // Same path as the menu item (⌃←/⌃→).
            if Int(a1) == -1 { app?.shiftTabLeft(nil) } else { app?.shiftTabRight(nil) }
        case "key":
            // key <keyCode> <mods: c=ctrl o=opt s=shift m=cmd>. Goes through the real event queue.
            guard let code = UInt16(a1), let window = NSApp.orderedWindows.first(where: { $0 is TerminalWindow }) else { return }
            var flags: NSEvent.ModifierFlags = []
            if a2.contains("c") { flags.insert(.control) }
            if a2.contains("o") { flags.insert(.option) }
            if a2.contains("s") { flags.insert(.shift) }
            if a2.contains("m") { flags.insert(.command) }
            let arrows: [UInt16: Int] = [123: NSLeftArrowFunctionKey, 124: NSRightArrowFunctionKey,
                                         125: NSDownArrowFunctionKey, 126: NSUpArrowFunctionKey]
            if arrows[code] != nil { flags.formUnion([.function, .numericPad]) }
            let keys: [UInt16: String] = [51: "\u{7f}", 50: "`", 53: "\u{1b}", 36: "\r", 0: "a", 1: "s", 2: "d", 3: "f", 11: "b", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 18: "1", 37: "l",
                                          38: "j", 40: "k", 42: "\\", 45: "n", 5: "g", 21: "4", 43: ",", 49: " "]
            let chars = arrows[code].map { String(UnicodeScalar($0)!) } ?? keys[code] ?? ""
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, characters: chars,
                                            charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
                    NSApp.postEvent(e, atStart: false)
                }
            }
        case "holdQuit":
            // holdQuit <ms> [again ms]: ⌘Q held that long, through the real event queue; pressed again that
            // much later. Never the keyboard itself, so it touches nothing else.
            holdQuit(Int(a1) ?? 100, again: Int(a2))
        case "quit?":
            // quit? <path> [png]: how far ⌘Q got, and what it shows.
            try? QuitWatch.shared.debugState(picture: a2.isEmpty ? nil : a2).write(toFile: a1, atomically: true, encoding: .utf8)
        case "shortcut":
            // shortcut <path> <character> <mods: s=shift o=opt c=ctrl>: ⌘ and that key, given to the window that way AppKit does
            // before the menu gets it; writes who has the keyboard and whether something in the window took it.
            guard let window = NSApp.orderedWindows.first(where: { $0 is TerminalWindow }) else { return }
            var flags: NSEvent.ModifierFlags = [.command]
            let mods = args.count > 3 ? args[3] : ""
            if mods.contains("s") { flags.insert(.shift) }
            if mods.contains("o") { flags.insert(.option) }
            if mods.contains("c") { flags.insert(.control) }
            guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: a2, charactersIgnoringModifiers: a2, isARepeat: false, keyCode: a2 == "g" ? 5 : 0) else { return }
            let took = window.performKeyEquivalent(with: e)
            try? "\(window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil") took \(took)".write(toFile: a1, atomically: true, encoding: .utf8)
        case "lostKeys":
            // lostKeys <path>: the window loses its keyboard (as after a video's full screen), then Space is
            // pressed in it; writes who has the keyboard after.
            guard let window = NSApp.orderedWindows.first(where: { $0 is TerminalWindow }) else { return }
            window.makeFirstResponder(nil)
            let before = window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, characters: " ",
                                            charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) {
                    window.sendEvent(e)
                }
            }
            let after = window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
            try? "before \(before) after \(after)".write(toFile: a1, atomically: true, encoding: .utf8)
        case "drag":
            // drag "x1,y1" "x2,y2": a left-button drag in the front window, points from its top-left
            // (snapshot pixels / 2). Then writes the pasteboard's text next to the debug log.
            guard let window = NSApp.orderedWindows.first(where: { $0 is TerminalWindow }) else { return }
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
            for (type, p) in events {
                if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    NSApp.postEvent(e, atStart: false)
                }
            }
        case "pasteboard":
            // Then puts back what the clipboard held before the drag.
            try? (NSPasteboard.general.string(forType: .string) ?? "<empty>").write(toFile: a1, atomically: true, encoding: .utf8)
            if let saved = Self.savedClipboard {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(saved, forType: .string)
                Self.savedClipboard = nil
            }
        case "resize":
            if let w = Double(a1), let h = Double(a2), let win = NSApp.orderedWindows.first(where: { $0 is TerminalWindow }) {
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
            if let w = keyWindowID, let i = Int(a1), model.projects.indices.contains(i) {
                ProjectDialog.editsFirstButton = a2 == "edit"
                model.editingProject = (model.projects[i].id, w)
            }
        case "projectLaunch":
            // Runs launcher M of project N, as clicking its row does.
            if let w = keyWindowID, let i = Int(a1), let j = Int(a2), model.projects.indices.contains(i),
               model.projects[i].launchers.indices.contains(j) {
                model.run(model.projects[i].launchers[j], of: model.projects[i].id, in: w)
            }
        case "viewCount":
            // How many AppKit views each window holds, by class, most first (to a file).
            var counts: [String: Int] = [:]
            func walk(_ v: NSView) { counts[String(describing: type(of: v)), default: 0] += 1; v.subviews.forEach(walk) }
            NSApp.windows.compactMap(\.contentView).forEach(walk)
            let lines = counts.sorted { $0.value > $1.value }.map { "\($0.value) \($0.key)" }
            try? (["total \(counts.values.reduce(0, +))"] + lines).joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
        case "storeCheck":
            // storeCheck <path>: whether tracking prevention is off and site fixes on, for the page shown.
            if let w = model.layout.windows.first?.id { try? model.atlast(w).debugStoreCheck().write(toFile: a1, atomically: true, encoding: .utf8) }
        case "pagePID":
            // pagePID <path>: the current page's process (kill it to try what macOS does under memory pressure).
            if let w = model.layout.windows.first?.id { try? model.atlast(w).debugPagePID().write(toFile: a1, atomically: true, encoding: .utf8) }
        case "place":
            // place <library|design|scheduled|plugins|none>: as its row in the sidebar.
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
            if let n = Int(a1), RoutineBook.shared.routines.indices.contains(n) { RoutineBook.shared.run(RoutineBook.shared.routines[n].id) }
        case "routineDue":
            // routineDue <n>: as if its time came while Shannon was closed (last ran two days ago).
            if let n = Int(a1), RoutineBook.shared.routines.indices.contains(n) {
                var r = RoutineBook.shared.routines[n]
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
            let a3 = args.count > 3 ? args[3] : ""
            guard let f = Int(a1), let o = Int(a2), ids.indices.contains(f), ids.indices.contains(o) else { break }
            switch a3 {
            case "end": model.projectDrag = nil; model.projectDropHint = nil
            case "drop":
                model.projectDrag = ids[f]
                model.dropProject(on: ids[o], after: model.projectDropHint?.after ?? true)
            default:
                model.projectDrag = ids[f]
                model.projectDropHint = ProjectDropHint(project: ids[o], after: a3 == "after")
            }
        case "zoom":
            // Zooms the window (animated), as double-clicking its title bar does.
            NSApp.orderedWindows.first(where: { $0 is TerminalWindow })?.zoom(nil)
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
            try? out.joined(separator: "\n").write(toFile: a1, atomically: true, encoding: .utf8)
        case "wintitle":
            // Appends the front window's title to a file (sample it repeatedly to see animation).
            let t = (NSApp.orderedWindows.first { $0 is TerminalWindow }?.title ?? "-") + "\n"
            if let h = FileHandle(forWritingAtPath: a1) { h.seekToEndOfFile(); h.write(Data(t.utf8)); try? h.close() }
            else { try? t.write(toFile: a1, atomically: true, encoding: .utf8) }
        case "seen":
            // As when window N comes to the front.
            if let n = Int(a1), model.layout.windows.indices.contains(n) { model.seen(windowID: model.layout.windows[n].id, reason: "debug") }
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
                try? out.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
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
            try? text.write(toFile: a1, atomically: true, encoding: .utf8)
        case "importTTYs":
            // Real import, restricted to the given ttys (comma-separated), for tests on throwaway windows.
            let ttys = Set(a1.split(separator: ",").map(String.init))
            if let w = keyWindowID, let found = try? TerminalAppImport.scan() {
                TerminalAppImport.perform(found.filter { ttys.contains($0.tty) }, into: w, model: model) { r in
                    DebugLog.write("import done tabs=\(r.tabs) handedOver=\(r.handedOver) tmux=\(r.tmux) failed=\(r.failed)")
                }
            }
        case "resumeAll":
            model.resumeAll()
        case "closeChats":
            // closeChats <window index>: closes every chat in that window, as their x buttons do.
            let n = Int(a1) ?? 0
            if model.layout.windows.indices.contains(n) { model.layout.windows[n].tabs.map(\.id).forEach(model.closeTab) }
        case "quit":
            RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } } // off the main queue, as ⌘Q is
        case "quitNow":
            // As ⌘Q, without asking about running commands or unsaved files.
            app?.quitWithoutAsking = true
            RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        default:
            NSLog("Shannon debug: unknown command \(cmd)")
        }
    }

    /// Renders every window (frame view + content) to PNG via the layer tree, which
    /// composites translucent layers correctly. Behind-window blur is not captured.
    /// Multiple windows get -0, -1… suffixes.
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
    /// The window the view commands act on (the key one, else the first of the layout), for the mouse ones too.
    private var debugWindow: NSWindow? {
        (keyWindowID ?? model.layout.windows.first?.id).flatMap { model.nsWindow($0) } ?? NSApp.windows.first(where: { $0 is TerminalWindow })
    }

    private func capture(to path: String, window index: Int) {
        typealias Create = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let window = NSApp.windows.first(where: { $0 is KeyPanel && $0.isVisible }) ?? (index < 0 ? debugWindow : nil) ?? NSApp.windows.filter({ $0 is TerminalWindow && $0.isVisible }).dropFirst(index).first.map({ $0.attachedSheet ?? $0 }),
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let create = unsafeBitCast(symbol, to: Create.self)
        // That window alone (1 << 3), without its shadow (1 << 0).
        guard let image = create(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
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
                func find(_ v: NSView, _ match: (NSView) -> Bool) -> [NSView] { match(v) ? [v] : v.subviews.flatMap { find($0, match) } }
                for case let web as WKWebView in find(view, { $0 is WKWebView }) where shown(web) {
                    let config = WKSnapshotConfiguration()
                    config.afterScreenUpdates = false
                    if let image = try? await web.takeSnapshot(configuration: config), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) { put(cg, over: web) }
                }
                for v in find(view, { String(describing: type(of: $0)).contains("ReaderView") }) where shown(v) {
                    guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                    v.cacheDisplay(in: v.bounds, to: r)
                    if let cg = r.cgImage { put(cg, over: v) }
                }
                for case let term as TerminalView in find(view, { $0 is TerminalView }) where shown(term) {
                    guard let r = term.bitmapImageRepForCachingDisplay(in: term.bounds) else { continue }
                    term.cacheDisplay(in: term.bounds, to: r)
                    if let cg = r.cgImage { put(cg, over: term) }
                }
                CATransaction.flush()
                ctx.saveGState()
                ctx.translateBy(x: window.frame.minX - main.frame.minX, y: window.frame.minY - main.frame.minY)
                if view.isFlipped, !layer.isGeometryFlipped { ctx.translateBy(x: 0, y: view.bounds.height); ctx.scaleBy(x: 1, y: -1) }
                (layer.presentation() ?? layer).render(in: ctx)
                ctx.restoreGState()
                pictures.forEach { $0.removeFromSuperlayer() }
            }
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}

#endif
