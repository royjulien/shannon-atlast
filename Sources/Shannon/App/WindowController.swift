import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

final class TerminalWindow: NSWindow {
    var windowID: UUID!
    /// Which half took the keyboard: the chat or the page.
    var onSide: ((WindowStage.Side) -> Void)?

    static func side(of view: NSView) -> WindowStage.Side? {
        for current in view.upward {
            if AtlastHost.isPage(current) { return .page }
            if current is TerminalContainer.ContainerView { return .chat }
        }
        return nil
    }

    /// Tells a terminal it took the keyboard (SwiftTerm's view doesn't let us override
    /// `becomeFirstResponder`), so a clicked pane becomes its tab's focused one.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let made = super.makeFirstResponder(responder)
        if made, let term = responder as? ShannonTerminalView { term.onFocus?() }
        if made, let view = responder as? NSView, let side = Self.side(of: view) { onSide?(side) }
        return made
    }

    /// The page the window is using (the half that last had the keyboard was the page), for keys that
    /// would otherwise reach nobody.
    var pageForKeys: (() -> NSView?)?

    /// A key with nothing in the window to take it (the keyboard was lost, as after a video's full screen)
    /// goes to the page you were using, instead of a beep: Space pauses the video again.
    override func keyDown(with event: NSEvent) {
        let nobody = firstResponder == nil || firstResponder === self
        if nobody, let page = pageForKeys?(), makeFirstResponder(page) {
            page.keyDown(with: event)
            return
        }
        super.keyDown(with: event)
    }

    /// Whether a point (from the content's top left) is on a row of web tabs.
    var onTabRow: ((CGPoint) -> Bool)?
    /// The tab a press is on, at a point as above, on a view.
    var tabPress: ((CGPoint, NSView) -> TabPress?)?
    /// A press on a tab while the window wasn't in front, still held, and where.
    private var pressBehind: (tab: TabPress, at: NSPoint)?

    /// Back (or forward) with the mouse: its side buttons, or the swipe some mice and trackpads send instead.
    var onBackForward: ((_ forward: Bool) -> Void)?
    /// The tab the wheel button went down on: let go on it too, it closes.
    private var middlePress: TabPress?

    private func tab(under event: NSEvent) -> TabPress? {
        let at = event.locationInWindow
        guard attachedSheet == nil, let contentView, let view = contentView.superview?.hitTest(at) else { return nil }
        return tabPress?(CGPoint(x: at.x, y: contentView.bounds.height - at.y), view)
    }

    /// The buttons past the left and right ones. Whether that was all there was to do with it: the page never hears
    /// of the side buttons, as in other browsers, and a wheel click on a page is the page's.
    private func tookOtherButton(_ event: NSEvent) -> Bool {
        switch event.type {
        case .swipe where event.deltaX != 0:
            onBackForward?(event.deltaX < 0)
            return true
        case .otherMouseDown where event.buttonNumber == 2:
            middlePress = tab(under: event)
            return middlePress != nil
        case .otherMouseUp where event.buttonNumber == 2:
            guard let press = middlePress else { return false }
            middlePress = nil
            if tab(under: event)?.isSame(as: press) == true { press.close() }
            return true
        case .otherMouseDown where event.buttonNumber == 3 || event.buttonNumber == 4:
            if attachedSheet == nil { onBackForward?(event.buttonNumber == 4) }
            return true
        case .otherMouseUp, .otherMouseDragged: return event.buttonNumber == 3 || event.buttonNumber == 4
        default: return false
        }
    }

    /// The Mac keeps the first press on a window behind to itself, unless the view under it says otherwise, and
    /// SwiftUI's don't: a drag that starts with it would do nothing but bring the window forward.
    private func watchPressBehind(_ event: NSEvent) {
        let at = event.locationInWindow
        switch event.type {
        case .leftMouseDown:
            pressBehind = nil
            guard !isKeyWindow, attachedSheet == nil, !event.modifierFlags.contains(.control), let contentView,
                  let view = contentView.superview?.hitTest(at), !view.acceptsFirstMouse(for: event) else { return }
            pressBehind = tabPress?(CGPoint(x: at.x, y: contentView.bounds.height - at.y), view).map { ($0, at) }
        case .leftMouseDragged:
            guard let press = pressBehind, hypot(at.x - press.at.x, at.y - press.at.y) >= 6 else { return }
            pressBehind = nil
            press.tab.pull()
        case .leftMouseUp:
            pressBehind?.tab.show()
            pressBehind = nil
        default: break
        }
    }
    /// Where the pointer is over the window, from the content's top left (nil: it left), active or not.
    var onPointer: ((CGPoint?) -> Void)?

    fileprivate func pointer(at location: NSPoint?) {
        guard let onPointer else { return }
        guard let location, let contentView else { return onPointer(nil) }
        onPointer(CGPoint(x: location.x, y: contentView.bounds.height - location.y))
    }
    private var pointerWatch: PointerWatch?

    /// The window holds still while the pointer is on a row of web tabs, so dragging a tab moves the tab.
    /// The Mac moves a window by its title bar on its own, as soon as a press there starts to drag and before
    /// Shannon hears of the press, so the window has to be told before the press: as the pointer comes over
    /// the tabs. Views can't opt out of that band one by one; only the whole window can. `pressed` is for a
    /// press or release: nothing changes while the button is held, so a tab dragged off its row stays a tab.
    func holdStill(at location: NSPoint, pressed: Bool = false) {
        guard pressed || NSEvent.pressedMouseButtons & 1 == 0, let contentView, let onTabRow else { return }
        let still = onTabRow(CGPoint(x: location.x, y: contentView.bounds.height - location.y))
        if isMovable == still { isMovable = !still }
    }

    /// Closed for good. AppKit can keep the window itself for long; what was in it goes now, or its views would
    /// go on being drawn, and ask for a browser that's gone.
    func letGo() {
        onTabRow = nil
        tabPress = nil
        pressBehind = nil
        middlePress = nil
        onBackForward = nil
        onPointer = nil
        onSide = nil
        pageForKeys = nil
        pointerWatch = nil
        contentView = NSView()
    }

    /// Follows the pointer over the window, active or not, for `holdStill` and `onPointer`.
    func watchTabRows() {
        guard let contentView, pointerWatch == nil else { return }
        let watch = PointerWatch(frame: contentView.bounds)
        watch.autoresizingMask = [.width, .height]
        contentView.addSubview(watch)
        pointerWatch = watch
    }

    /// Takes no clicks; only watches the pointer. A view of its own, keeping its tracking area through
    /// updates: SwiftUI and the window's frame clear the tracking areas others put on their views.
    private final class PointerWatch: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if trackingAreas.isEmpty {
                addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                               owner: self, userInfo: nil))
            }
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); updateTrackingAreas() }
        override func mouseMoved(with event: NSEvent) { moved(to: event.locationInWindow) }
        override func mouseEntered(with event: NSEvent) { moved(to: event.locationInWindow) }
        private func moved(to location: NSPoint) {
            (window as? TerminalWindow)?.holdStill(at: location)
            (window as? TerminalWindow)?.pointer(at: location)
        }
        override func mouseExited(with event: NSEvent) {
            if NSEvent.pressedMouseButtons & 1 == 0, window?.isMovable == false { window?.isMovable = true }
            (window as? TerminalWindow)?.pointer(at: nil)
        }
    }

    /// The text, terminal or page under the pointer, and where that was looked up (PointerOwner.swift).
    weak var underPointer: NSView?
    var pointerAt: NSPoint?

    /// Mac text-editing keys (⌥←, ⌘⌫, …) for the terminal with the keyboard.
    override func sendEvent(_ event: NSEvent) {
        if tookOtherButton(event) { return }
        if event.type == .mouseMoved { pointerMoved(to: event.locationInWindow) }
        if event.type == .leftMouseDown { holdStill(at: event.locationInWindow, pressed: true) }
        watchPressBehind(event)
        if event.type == .keyDown, let term = firstResponder as? ShannonTerminalView,
           term.handleTextEditingKey(event) { return }
        if event.type == .leftMouseDown { mouseDownAt = event.locationInWindow }
        super.sendEvent(event)
        if event.type == .leftMouseUp {
            // After the tab has its mouse-up (a drop can open a window): where the pointer is now decides.
            holdStill(at: mouseLocationOutsideOfEventStream, pressed: true)
            copySelectionInReader(at: event.locationInWindow, clicks: event.clickCount)
        } else if event.type == .leftMouseDown, NSEvent.pressedMouseButtons & 1 == 0 {
            // Selecting text tracks the drag inside mouseDown and takes the mouse-up with
            // it, so it never comes through here: the drag is over once mouseDown returns.
            if let up = NSApp.currentEvent, up.type == .leftMouseUp {
                copySelectionInReader(at: up.locationInWindow, clicks: up.clickCount)
            } else {
                copySelectionInReader(at: mouseLocationOutsideOfEventStream, clicks: event.clickCount)
            }
        }
    }

    private var mouseDownAt: NSPoint?

    /// Chat copies what you select, as the terminal does: a drag or a double-click
    /// that leaves text selected in its conversation (not its message field) copies it.
    private func copySelectionInReader(at location: NSPoint, clicks: Int) {
        guard let down = mouseDownAt else { return }
        mouseDownAt = nil // once per click, whichever path sees its end
        guard hypot(down.x - location.x, down.y - location.y) > 3 || clicks >= 2,
              UserDefaults.standard.object(forKey: "readerCopyOnSelect") as? Bool ?? true else { return }
        // The text view that took the selection, not a hit test: SwiftUI's hosting views
        // (a pane's header) can answer for points over the conversation.
        DispatchQueue.main.async { [weak self] in
            guard let text = self?.firstResponder as? NSTextView, !(text is BlockCursorTextView),
                  text.selectedRange().length > 0 else { return }
            if text.upward.contains(where: { String(describing: type(of: $0)).contains("ReaderView") }) { text.copy(nil) }
        }
    }
}

extension NSView {
    /// This view and all it's in, from the inside out.
    var upward: some Sequence<NSView> { sequence(first: self) { $0.superview } }
}

/// One per layout window. Keeps the NSWindow title and frame in sync with the model.
@MainActor
final class WindowController: NSWindowController, NSWindowDelegate {
    let windowID: UUID
    private let model: AppModel
    /// Set when the model closes the window (moved-out last tab); skips cleanup.
    var closingProgrammatically = false
    /// The window buttons, where Atlast has them.
    private var buttonPlacer: WindowButtonPlacer?

    init(windowID: UUID, model: AppModel) {
        self.windowID = windowID
        self.model = model
        let frame = model.window(windowID)?.frame.map {
            NSRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)
        } ?? NSRect(x: 0, y: 0, width: 1360, height: 860)

        let window = TerminalWindow(contentRect: frame,
                                    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                    backing: .buffered, defer: false)
        window.windowID = windowID
        window.onSide = { [weak model] in model?.use($0, in: windowID) }
        window.onTabRow = { [weak model] point in model?.atlast(windowID).tabRowContains(point) ?? false }
        window.tabPress = { [weak model] point, view in model?.atlast(windowID).tabPress(at: point, on: view) }
        window.onBackForward = { [weak model] forward in
            guard let model, model.stage(windowID).allowsPageCommands else { return }
            if forward { model.atlast(windowID).goForward() } else { model.atlast(windowID).goBack() }
        }
        window.onPointer = { [weak model] point in model?.pointer(at: point, in: windowID) }
        window.pageForKeys = { [weak model] in
            guard let model, model.stage(windowID).side == .page || !model.stage(windowID).showsChat else { return nil }
            return model.atlast(windowID).shownPage
        }
        window.contentMinSize = NSSize(width: 560, height: 420)
        window.tabbingMode = .disallowed // we draw our own tabs
        window.isReleasedWhenClosed = false
        // One opaque surface: the title bar takes the tab strip's color and shows no title
        // (the header names the pane and its folder; the title still feeds the Window menu).
        // Dark or light comes from the app's appearance (Appearance.applyMode).
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = Theme.chrome
        if model.sessions.profile.isTranslucent { // only with an imported Terminal.app profile
            window.isOpaque = false
            window.backgroundColor = .clear
        }
        window.contentView = NSHostingView(rootView: WindowContentView(windowID: windowID, model: model)
            .environment(\.openURL, WebBrowser.action))
        window.watchTabRows()
        window.setFrame(frame, display: false)
        if model.window(windowID)?.frame == nil {
            // Cascade from the current key window instead of stacking exactly on top.
            if let key = NSApp.keyWindow {
                window.setFrameTopLeftPoint(key.cascadeTopLeft(from: NSPoint(x: key.frame.minX, y: key.frame.maxY)))
            } else {
                window.center()
            }
        }
        super.init(window: window)
        buttonPlacer = WindowButtonPlacer(window: window)
        model.atlast(windowID).attach(to: window)
        window.delegate = self
        observeTitle()
        storeFrame()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Re-registers on every change (withObservationTracking fires once).
    private func observeTitle() {
        withObservationTracking {
            updateTitle()
        } onChange: { [weak self] in
            DispatchQueue.main.async { self?.observeTitle() }
        }
    }

    private func updateTitle() {
        window?.titleVisibility = .hidden // Atlast's window: no title, the backdrop runs under the buttons
        guard let w = model.window(windowID) else { return }
        guard let tab = w.activeTab else { // web tabs alone: the page's
            let page = model.atlast(windowID).title ?? "New tab"
            if window?.title != page { window?.title = page }
            return
        }
        let group = tab.groupID.flatMap { w.group($0) }
        // Terminal.app's layout: folder — program title — process ◂ command — cols×rows. Group and tab name go in
        // front. It shows in the Window menu and Mission Control: Claude Code's spinner is left out, or the
        // whole window would be laid out again at each of its frames.
        let info = model.titleBars[tab.focusedPaneID]
        let cwd = tab.pane(tab.focusedPaneID)?.cwd
        let folder = cwd.map(TerminalSession.prettyFolder)
        let program = info?.programTitle?.trimmingCharacters(in: .whitespaces)
        var parts: [String?] = [group?.name, tab.customTitle]
        parts.append(folder)
        if let program, !program.isEmpty { parts.append(program) }
        else if tab.customTitle == nil, tab.autoTitle != folder { parts.append(tab.autoTitle) }
        parts.append(info?.command)
        if let info, info.cols > 0 { parts.append("\(info.cols)×\(info.rows)") }
        var seen = Set<String>()
        let title = parts.compactMap { $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: " — ")
        if window?.title != title { window?.title = title }
        if let cwd, window?.representedURL?.path != cwd {
            window?.representedURL = URL(fileURLWithPath: cwd)
        }
    }

    private func storeFrame() {
        guard let f = window?.frame else { return }
        model.setFrame(WindowFrame(x: f.origin.x, y: f.origin.y, width: f.width, height: f.height), for: windowID)
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) { storeFrame() }
    func windowDidBecomeKey(_ notification: Notification) {
        // It can come up right under the pointer, on its tabs (one just dropped there): the next press drags the tab.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let window = self?.window as? TerminalWindow else { return }
            window.holdStill(at: window.mouseLocationOutsideOfEventStream)
        }
        model.seen(windowID: windowID, reason: "window key")
        model.windowBecameKey(windowID)
    }
    func windowDidEndLiveResize(_ notification: Notification) { storeFrame() }
    func windowDidResize(_ notification: Notification) {
        if window?.inLiveResize == false { storeFrame() } // zoom, tiling, full screen
    }

    /// Set once you said yes: the window closes for good.
    private var closing = false

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let tabs = model.window(windowID)?.tabs ?? [], panes = tabs.flatMap(\.paneIDs)
        let (working, commands) = model.interrupted(by: panes)
        if closing || (working.isEmpty && commands.isEmpty && !model.hasUnsaved(panes)) { return true }
        Task {
            guard await model.confirmUnsaved(in: tabs, window: sender),
                  await model.confirmClosing(panes, title: "Close this window?", window: sender) else { return }
            closing = true
            sender.close()
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        if !closingProgrammatically, !(NSApp.delegate as? AppDelegate)!.isTerminating {
            model.windowClosedByUser(windowID)
        }
        let window = window as? TerminalWindow
        model.closeAtlast(windowID) { window?.letGo() }
        if let window { Dialogs.shared.closed(window) }
        (NSApp.delegate as? AppDelegate)?.controllerDidClose(self)
    }
}
