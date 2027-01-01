import AppKit
import SwiftUI
import AtlastKit

/// Shannon's circle at the top of the Mac, in every app, and what opens under it. In a window that fills the screen,
/// where macOS hides the top of the Mac, the circle is in the window's own top row and opens the same.
@MainActor @Observable
final class MenuBarCircle {
    static let shared = MenuBarCircle()

    /// What's open under it: one chat, or all of them.
    enum Page: Equatable { case chat(UUID), all, profile(String) }
    private(set) var page: Page?
    var isOpen: Bool { page != nil }
    /// It opened from that profile's picture in a window, and has only its chats; nil: from the circle.
    private(set) var profile: String?
    @ObservationIgnored private var spot: ProfilePeek.Spot?

    @ObservationIgnored private var item: NSStatusItem?
    @ObservationIgnored private var panel: KeyPanel?
    @ObservationIgnored private weak var model: AppModel?
    /// On the screen: what it opened from. A click there is its own.
    @ObservationIgnored private var anchor = NSRect.zero
    @ObservationIgnored private var watches: [Any] = []
    @ObservationIgnored private var moved: NSObjectProtocol?
    #if DEBUG
    /// A test's circle isn't at the top of your Mac: it's in a window under all the others.
    @ObservationIgnored private var standIn: NSWindow?
    /// As with no room for it, or behind an app in full screen.
    @ObservationIgnored var pretendHidden = false
    #endif

    func start(_ model: AppModel) {
        self.model = model
        #if DEBUG
        if BackgroundCopy.on { return standIn = makeStandIn() }
        #endif
        putUp(model)
    }

    private func putUp(_ model: AppModel) {
        let item = NSStatusBar.system.statusItem(withLength: 28)
        item.autosaveName = "circle"
        item.button.map { button in
            button.target = self
            button.action = #selector(pressed)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            let host = Unclickable(rootView: AnyView(BarFace(model: model, place: .menuBar) { [weak self] in self?.fit($0) }))
            host.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(host)
            NSLayoutConstraint.activate([host.centerXAnchor.constraint(equalTo: button.centerXAnchor), host.centerYAnchor.constraint(equalTo: button.centerYAnchor)])
        }
        self.item = item
    }

    /// As wide as what it says.
    private func fit(_ width: CGFloat) {
        guard let item, abs(item.length - width) > 0.5, width > 1 else { return }
        item.length = width
        item.button?.setAccessibilityLabel(model.map { BarFace.spoken($0) } ?? "Shannon")
    }

    /// Somebody can see it: not hidden by macOS for want of room, nor with the top of the Mac, as another app in full
    /// screen does.
    var isInSight: Bool {
        #if DEBUG
        if BackgroundCopy.on, item == nil { return !pretendHidden }
        #endif
        guard let window = item?.button?.window, item?.isVisible == true, window.occlusionState.contains(.visible) else { return false }
        return NSScreen.screens.contains { $0.frame.contains(NSPoint(x: window.frame.midX, y: window.frame.midY)) }
    }

    @objc private func pressed() {
        guard let button = item?.button, let window = button.window else { return }
        var circle = window.convertToScreen(button.convert(button.bounds, to: nil))
        // With two screens it's on both, and macOS can answer with the other one's.
        let mouse = NSEvent.mouseLocation
        if NSEvent.pressedMouseButtons != 0, !circle.insetBy(dx: -4, dy: -8).contains(mouse), let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            let height = max(circle.height, screen.frame.maxY - screen.visibleFrame.maxY)
            circle = NSRect(x: mouse.x - circle.width / 2, y: screen.frame.maxY - height, width: circle.width, height: height)
        }
        toggle(from: circle)
    }

    /// `anchor`: on the screen, where the circle is.
    func toggle(from anchor: NSRect) {
        if isOpen, profile == nil { return close() }
        close()
        guard let model else { return }
        self.anchor = anchor
        let news = model.news, asking = news.chats.filter { $0.state == .asking }
        // The one it tells now, or the only one that asks; else all there is.
        page = news.face.telling.map { .chat($0.chat) } ?? (asking.count == 1 ? .chat(asking[0].id) : .all)
        putUp(from: anchor, model, keyboard: true)
    }

    /// The same for one profile, beside its picture or under it. The keyboard stays where it is, unless it opened it.
    func peek(_ spot: ProfilePeek.Spot, at anchor: NSRect, keyboard: Bool) -> Bool {
        close()
        guard let model else { return false }
        let chats = model.news.chats.filter { $0.profile == spot.profile }, asking = chats.filter { $0.state == .asking }
        guard !chats.isEmpty else { return false }
        self.anchor = anchor
        self.spot = spot
        profile = spot.profile
        page = asking.count == 1 ? .chat(asking[0].id) : chats.count == 1 && chats[0].state == .done ? .chat(chats[0].id) : .profile(spot.profile)
        putUp(from: anchor, model, keyboard: keyboard)
        return true
    }

    private func putUp(from anchor: NSRect, _ model: AppModel, keyboard: Bool) {
        let news = model.news
        let panel = KeyPanel(contentRect: NSRect(x: anchor.midX, y: anchor.minY, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.title = "Shannon’s chats"
        panel.onCancel = { [weak self] in self?.close() }
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let room = min((screen?.visibleFrame.height ?? 800) - 40, profile == nil ? .infinity : 560)
        let host = FirstClick(rootView: BarPanel(model: model, room: room) { [weak self] in self?.place($0, on: screen) })
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
        place(host.fittingSize, on: screen)
        // Shannon stays behind the app you're in: only this takes the keyboard.
        #if DEBUG
        panel.takesKeys = !BackgroundCopy.on
        if BackgroundCopy.on || !keyboard { panel.orderFront(nil) } else { panel.makeKeyAndOrderFront(nil) } // never a test's
        #else
        if keyboard { panel.makeKeyAndOrderFront(nil) } else { panel.orderFront(nil) }
        #endif
        watch()
        news.look() // you're looking at it
    }

    /// Under the circle, whole on its screen.
    private func place(_ size: CGSize, on screen: NSScreen?) {
        guard let panel, size.width > 1, size.height > 1 else { return }
        let bounds = screen?.frame ?? anchor, width = size.width.rounded(.up), height = size.height.rounded(.up)
        if let spot { return place(panel, beside: spot, width, height, in: screen?.visibleFrame ?? bounds) }
        let x = min(max((anchor.midX - width / 2).rounded(), bounds.minX + 8), bounds.maxX - width - 8)
        let frame = NSRect(x: x, y: (anchor.minY - 6 - height).rounded(), width: width, height: height)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        DispatchQueue.main.async { panel.invalidateShadow() }
    }

    /// Beside its picture, with their feet in line, and up from there; or under it, with their right edges in line.
    private func place(_ panel: NSPanel, beside spot: ProfilePeek.Spot, _ width: CGFloat, _ height: CGFloat, in bounds: NSRect) {
        var x = anchor.maxX - width, y = anchor.minY - 6 - height
        if !spot.under {
            x = anchor.maxX + spot.margin + 6
            if x + width > bounds.maxX - 8 { x = anchor.minX - spot.margin - 6 - width }
            y = anchor.minY
        }
        let frame = NSRect(x: max(bounds.minX + 8, min(x, bounds.maxX - width - 8)).rounded(), y: max(bounds.minY + 8, min(y, bounds.maxY - height - 8)).rounded(), width: width, height: height)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        DispatchQueue.main.async { panel.invalidateShadow() }
    }

    /// Where it is on the screen.
    var frame: NSRect? { panel?.frame }

    func showAll() { if isOpen { page = profile.map(Page.profile) ?? .all; ProfilePeek.shared.moved() } }
    func show(_ chat: UUID) { if isOpen { page = .chat(chat) } }

    func close() {
        guard let panel else { return }
        watches.forEach(NSEvent.removeMonitor)
        watches = []
        if let moved { NSWorkspace.shared.notificationCenter.removeObserver(moved) }
        moved = nil
        // You were writing in it: back to the window it's from.
        let back = spot.flatMap { panel.isKeyWindow ? model?.nsWindow($0.window) : nil }
        self.panel = nil
        page = nil
        profile = nil
        spot = nil
        panel.orderOut(nil)
        if NSApp.isActive { back?.makeKey() }
        ProfilePeek.shared.closed()
        model?.news.look()
    }

    /// A click anywhere else closes it, in any app, and so does going to another desktop.
    private func watch() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in MainActor.assumeIsolated { self?.clicked(in: nil) } },
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                MainActor.assumeIsolated { self?.clicked(in: event.window) }
                return event
            },
        ]
        watches = monitors.compactMap { $0 }
        moved = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    private func clicked(in window: NSWindow?) {
        if let panel, window === panel { return ProfilePeek.shared.hold() }
        guard let panel, window?.parent !== panel, !anchor.contains(NSEvent.mouseLocation) else { return }
        close()
    }

    #if DEBUG
    private func makeStandIn() -> NSWindow? {
        guard let model else { return nil }
        let window = NSWindow(contentRect: NSRect(x: 900, y: 860, width: 420, height: 32), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Top of the Mac"
        window.contentView = NSHostingView(rootView: HStack { Spacer(); BarFace(model: model, place: .menuBar) { _ in }; Color.clear.frame(width: 60) }
            .frame(width: 420, height: 32).background(Color(nsColor: Look.pair(dark: 0x1A2A30, light: 0xDDE5E5))))
        window.orderBack(nil)
        return window
    }

    /// As a click on the circle.
    func debugToggle() { toggle(from: standIn.map { NSRect(x: $0.frame.maxX - 110, y: $0.frame.minY, width: 40, height: 32) } ?? anchor) }
    /// The real one, at the top of your Mac for a moment: where it is, how wide, and whether it knows it can be seen.
    func debugReal(for seconds: Double, _ note: @escaping (String) -> Void) {
        guard item == nil, let model else { return }
        putUp(model)
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            let window = item?.button?.window
            note("in sight \(isInSight) frame \(window?.frame ?? .zero) length \(item?.length ?? 0) label \(item?.button?.accessibilityLabel() ?? "-") number \(window?.windowNumber ?? 0)")
            item.map(NSStatusBar.system.removeStatusItem)
            item = nil
        }
    }
    var debugWindows: [NSWindow] { [standIn, panel].compactMap { $0 } }
    #endif
}

/// Open by hovering, it isn't the window you type in: the first click in it counts all the same.
private final class FirstClick<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The button under it takes the click.
private final class Unclickable: NSHostingView<AnyView> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
