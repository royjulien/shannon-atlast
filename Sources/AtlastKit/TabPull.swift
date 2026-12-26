import SwiftUI
import WebKit

/// Which window's row of tabs a held tab belongs to. Screen coordinates (y up). (specs/TabWindows.tla says what
/// follows from it, checked over every order of events.)
enum TabBand {
    /// A window tabs can go to, and the band its row takes: the window's whole width.
    struct Place<ID: Hashable> {
        let id: ID
        let window: CGRect
        let band: CGRect
    }

    /// How far past its row a tab can stray before it comes out of it, as in Chrome.
    static let slack: CGFloat = 16

    /// `top`: the window under the pointer, if it's one of `places`. `over`: the one the tab is in now.
    static func at<ID>(_ point: CGPoint, places: [Place<ID>], top: ID?, over: ID?) -> ID? {
        if let top, let place = places.first(where: { $0.id == top }), place.band.contains(point) { return top }
        // A little off the row it's in, still in it: over the page below, or just past the window's edge. Not where
        // another window lies over it.
        if let over, let place = places.first(where: { $0.id == over }), place.band.insetBy(dx: -slack, dy: -slack).contains(point),
           top == over || !place.window.contains(point) { return over }
        return nil
    }

    /// The window a tab gets when it's let go at `point`: as big as the one it left, or three quarters of the
    /// screen if that one filled it (you'd see no second window otherwise), with the tab under the pointer and
    /// all of it on the screen. `grab`: the pointer from the window's top left.
    static func window(at point: CGPoint, grab: CGPoint, from size: CGSize, screen: CGRect) -> CGRect {
        var size = size
        if fills(size, screen) { size = CGSize(width: (screen.width * 0.75).rounded(), height: (screen.height * 0.8).rounded()) }
        size = CGSize(width: min(size.width, screen.width), height: min(size.height, screen.height))
        let grab = CGPoint(x: min(grab.x, size.width - 40), y: grab.y)
        let x = min(max(point.x - grab.x, screen.minX), screen.maxX - size.width)
        let y = min(max(point.y + grab.y - size.height, screen.minY), screen.maxY - size.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }

    static func fills(_ size: CGSize, _ screen: CGRect) -> Bool { size.width >= screen.width * 0.9 && size.height >= screen.height * 0.9 }
}

/// A tab, or a group by its label, held by the mouse, from the moment it's picked up to the moment the button comes up. It follows the
/// mouse itself, not the view the tab was picked up on: rows, windows and tabs can come and go meanwhile.
///
/// Nothing in the tab lists changes until it's let go, and then all at once. Esc gives it up.
@MainActor
final class TabPull {
    private(set) static var current: TabPull?
    static let glide = 0.18

    private let item: HeldItem
    /// What moves, as of now: pages close tabs and open others while their group is held.
    private var tabs: [BrowserTab] {
        switch item {
        case .tab(let tab): home.tabs.filter { $0 === tab }
        case .group(let id): home.tabs.filter { $0.groupID == id }
        }
    }
    private var kind: TabRowPlace.Kind { if case .tab(let tab) = item, tab.pinned { .pins } else { .tabs } }
    /// The window it was picked up in, and the tabs it's among until it's let go.
    private let browser: Browser
    private let home: Profile
    /// The pointer on it, as a share of its width, and from its top.
    private let hold: CGSize
    /// The pointer from its window's top left, as it was picked up.
    private let grab: CGPoint
    /// The window whose row it's in now; nil: it's out, and gets a window of its own.
    private var over: Browser?
    /// The only tab of a window with nothing else in it: the window itself moves, as in Chrome.
    private let carried: NSWindow?
    private let carriedFrom: NSRect
    /// Let go or given up: waiting for the button to come up.
    private var finished = false
    private var monitor: Any?
    private var watch: Timer?
    /// How many times in a row the button was up.
    private var up = 0

    #if DEBUG
    /// Tests: where the pointer is on the screen (the real one stays put).
    static var debugPointer: CGPoint?
    #endif

    private static var pressed: Bool {
        #if DEBUG
        if debugPointer != nil { return true }
        #endif
        return NSEvent.pressedMouseButtons & 1 == 1
    }

    /// The tab's view saw a press turn into a drag. Called on every move from then on; only the first counts.
    static func pickUp(_ item: HeldItem, at start: CGPoint, frame: CGRect, in browser: Browser) {
        guard current == nil, pressed, let window = browser.window, frame.width > 0 else { return }
        let pull = TabPull(item, at: start, frame: frame, in: browser, window)
        guard !pull.tabs.isEmpty else { return }
        current = pull
        pull.follow()
        pull.move()
    }

    private init(_ item: HeldItem, at start: CGPoint, frame: CGRect, in browser: Browser, _ window: NSWindow) {
        self.item = item
        self.browser = browser
        home = browser.currentProfile
        hold = CGSize(width: min(max((start.x - frame.minX) / frame.width, 0), 1), height: start.y - frame.minY)
        grab = start
        over = browser
        let moving = switch item { case .tab: 1; case .group(let id): browser.members(of: id).count }
        let only = home.tabs.count == moving && browser.holdsOnlyTabs?() == true && !window.styleMask.contains(.fullScreen)
        carried = only ? window : nil
        carriedFrom = window.frame
    }

    private func follow() {
        Autofill.shared.hide()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self] event in
            let type = event.type, escape = type == .keyDown && event.keyCode == 53
            return MainActor.assumeIsolated { self?.saw(type, escape: escape) ?? false } ? nil : event
        }
        let watch = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(watch, forMode: .common)
        self.watch = watch
    }

    /// Whether the event was for the drag alone.
    private func saw(_ type: NSEvent.EventType, escape: Bool) -> Bool {
        switch type {
        case .leftMouseDragged: move()
        case .leftMouseUp: release()
        case .keyDown where escape && !finished: giveUp(); return true
        default: break
        }
        return false
    }

    private func tick() {
        // A release nobody told the app about (another app took the mouse, the window went): it ends all the same.
        up = Self.pressed ? 0 : up + 1
        if up > 6 { release() } else { scrollRow() }
    }

    private var pointer: CGPoint {
        #if DEBUG
        if let point = Self.debugPointer { return point }
        #endif
        return NSEvent.mouseLocation
    }

    // MARK: While it's held

    /// The windows it can go to: those of its profile, whose sign-ins it has.
    private var places: [TabBand.Place<ObjectIdentifier>] {
        browser.app.openBrowsers.compactMap { other in
            guard other.currentProfile.home === home.home, let window = other.window, window !== carried, window.isVisible,
                  let band = other.tabBand else { return nil }
            return .init(id: ObjectIdentifier(other), window: window.frame, band: band)
        }
    }

    /// The window under the pointer, among all apps' windows: a tab isn't dropped into one you can't see.
    private func browser(under point: CGPoint) -> Browser? {
        var below = (carried ?? TabPicturePanel.shared.window)?.windowNumber ?? 0
        #if DEBUG
        if Self.debugPointer != nil, below == 0 { below = Self.lowestOfOthers } // a copy that stays under your windows
        #endif
        let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: below)
        return browser.app.openBrowsers.first { $0.window?.windowNumber == number }
    }

    #if DEBUG
    /// The bottom one of other apps' windows: what's under it is as if nothing covered this copy's.
    private static var lowestOfOthers: Int {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let mine = Int(ProcessInfo.processInfo.processIdentifier)
        return all.last { ($0[kCGWindowLayer as String] as? Int ?? 0) >= 0 && $0[kCGWindowOwnerPID as String] as? Int != mine }?[kCGWindowNumber as String] as? Int ?? 0
    }
    #endif

    private func move() {
        guard !finished else { return }
        guard !tabs.isEmpty else { return stop() } // its page closed it
        let point = pointer
        let id = TabBand.at(point, places: places, top: browser(under: point).map(ObjectIdentifier.init), over: over.map(ObjectIdentifier.init))
        let next = id.flatMap { id in browser.app.openBrowsers.first { ObjectIdentifier($0) == id } }
        if next !== over { leave(over) }
        over = next
        if let next { hover(next, point) } else { pullOut(point) }
    }

    /// In a window's row: its tabs make room, and the tab slides along with the pointer.
    private func hover(_ browser: Browser, _ point: CGPoint) {
        TabPicturePanel.shared.hide()
        guard var row = browser.row(kind), let strip = browser.tabStrip, let at = browser.windowPoint(point) else { return }
        carried?.alphaValue = 0 // it's about to join the other window
        let id = item.id, size = row.size(of: id)
        let left = min(max(at.x - hold.width * size.width, strip.minX), max(strip.minX, strip.maxX - size.width))
        // The row it's measured on is the one drawn last: just picked up, a group's own tabs are still in it.
        var closed = Set<Int>()
        if case .group(let group) = item {
            row = row.without(Set(tabs.map { "t-\($0.id)" }))
            closed = TopItem.insideGroups(browser.topItems(browser.currentProfile).filter { !$0.isIn(group) })
        }
        let drag = TabDrag(item: id, row: kind, to: row.index(at: left + size.width / 2, of: id, closed: closed))
        browser.tabPicture = CGRect(origin: CGPoint(x: left, y: row.frame.minY), size: size)
        if browser.tabDrag != drag { browser.tabDrag = drag }
    }

    /// Held at an end of a row that's longer than its strip: the row scrolls under it.
    private func scrollRow() {
        guard !finished, kind == .tabs, let over, let window = over.window, let content = window.contentView, let at = over.windowPoint(pointer),
              let row = over.tabRows[.tabs]?.frame, let strip = over.tabStrip,
              let view = Self.scroller(of: row, strip, in: content, height: window.frame.height) else { return }
        let clip = view.contentView, seen = view.convert(view.bounds, to: nil), most = (view.documentView?.frame.width ?? 0) - clip.bounds.width
        let way: CGFloat = at.x > seen.maxX - 32 ? 1 : at.x < seen.minX + 32 ? -1 : 0
        let x = min(max(clip.bounds.minX + way * 7, 0), max(most, 0))
        guard way != 0, abs(x - clip.bounds.minX) > 0.5 else { return }
        clip.scroll(to: NSPoint(x: x, y: clip.bounds.minY))
        view.reflectScrolledClipView(clip)
    }

    /// The scroll view a row lies in (both from the window's top left).
    fileprivate static func scroller(of row: CGRect, _ strip: CGRect, in view: NSView, height: CGFloat) -> NSScrollView? {
        let frame = view.convert(view.bounds, to: nil), mine = CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
        guard !view.isHidden, mine.intersects(strip) else { return nil }
        if let scroll = view as? NSScrollView, let page = scroll.documentView {
            let all = page.convert(page.bounds, to: nil)
            if all.minX <= row.minX + 1, all.maxX >= row.maxX - 1, all.width >= row.width { return scroll }
        }
        for child in view.subviews { if let found = scroller(of: row, strip, in: child, height: height) { return found } }
        return nil
    }

    /// Out of every row: a picture of the window it would get, or that window itself.
    private func pullOut(_ point: CGPoint) {
        if let carried {
            let screen = Self.screen(at: point)
            if TabBand.fills(carried.frame.size, screen) {
                carried.setFrame(TabBand.window(at: point, grab: grab, from: carried.frame.size, screen: screen), display: true)
            }
            let size = carried.frame.size
            carried.setFrameOrigin(CGPoint(x: point.x - min(grab.x, size.width - 40), y: point.y + grab.y - size.height))
            carried.alphaValue = 1
            return
        }
        let out = TabDrag(item: item.id, row: kind, to: nil)
        if browser.currentProfile === home, browser.tabDrag != out { browser.tabDrag = out }
        let tabs = tabs
        guard let lead = browser.lead(of: tabs, in: home) else { return }
        var group: TabGroup?
        if case .group(let id) = item { group = browser.group(id, in: home) }
        TabPicturePanel.shared.show(lead, of: group.map { ($0, tabs.count) }, at: point, hold: hold.width)
    }

    private func leave(_ browser: Browser?) {
        guard let browser, browser.tabDrag?.holds(item.id) == true else { return }
        browser.tabDrag = nil
    }

    // MARK: Letting go

    private func release() {
        if !finished {
            move() // to where the button came up
            if !finished { drop() }
        }
        end()
    }

    private func drop() {
        finished = true
        let point = pointer, tabs = tabs
        guard let lead = browser.lead(of: tabs, in: home) else { return stopped() }
        if let over, let to = over.tabDrag?.to {
            if over !== browser { browser.tabDrag = nil }
            if over.currentProfile !== home { over.takeIn(tabs, from: home) }
            over.place(item, at: to)
            land(in: over, .dropped)
            if over !== browser {
                over.window?.makeKeyAndOrderFront(nil)
                over.select(lead)
            }
        } else if over == nil {
            browser.tabDrag = nil
            if carried == nil {
                let screen = Self.screen(at: point), strip = browser.tabStrip?.minX ?? 0
                // The tab is the new window's first: that's where the pointer holds it.
                let width = browser.tabRows[kind]?.size(of: item.id).width ?? 0
                let together = if case .group = item { true } else { false }
                browser.openWindow(for: tabs, together: together, showing: lead, from: home,
                                   frame: TabBand.window(at: point, grab: CGPoint(x: strip + 10 + hold.width * width, y: grab.y), from: carriedFrom.size, screen: screen))
            } else if let carried {
                // Its title bar stays where you can take it again.
                let screen = Self.screen(at: point), top = min(max(carried.frame.maxY, screen.minY + 60), screen.maxY)
                carried.setFrameOrigin(CGPoint(x: carried.frame.minX, y: top - carried.frame.height))
            }
        } else {
            browser.tabDrag = nil
        }
        tidy()
        browser.tabsGone(from: home)
    }

    /// Esc: everything as it was.
    private func giveUp() {
        guard !finished else { return }
        finished = true
        if over !== browser { leave(over) }
        if let carried {
            carried.setFrame(carriedFrom, display: true)
        } else if browser.currentProfile === home, let local = browser.windowPoint(pointer), let row = browser.tabRows[kind] {
            if over == nil { // from where it's held back into its row
                let size = row.size(of: item.id)
                browser.tabPicture = CGRect(origin: CGPoint(x: local.x - hold.width * size.width, y: local.y - hold.height), size: size)
            }
            land(in: browser, .cancelled)
        }
        tidy()
    }

    /// The tab, or a window it needs, went while it was held: there's nothing left to drop.
    private func stop() {
        guard !finished else { return }
        finished = true
        stopped()
    }

    private func stopped() {
        leave(over)
        if browser.tabDrag?.item == item.id { browser.tabDrag = nil }
        tidy()
    }

    private func tidy() {
        TabPicturePanel.shared.hide()
        carried?.alphaValue = 1
        over = nil
    }

    /// The tab is where it goes; its picture glides there.
    private func land(in browser: Browser, _ phase: TabDrag.Phase) {
        guard let row = browser.tabRows[kind], let index = browser.index(of: item, in: kind) else { browser.tabDrag = nil; return }
        browser.tabPicture = CGRect(origin: row.origin(index, of: item.id), size: row.size(of: item.id))
        let landing = TabDrag(item: item.id, row: kind, to: nil, phase: phase)
        browser.tabDrag = landing
        // On a timer, not when the animation says it's done, which it doesn't always: a tab left hidden would be lost.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.glide + 0.01) { [weak browser] in
            if browser?.tabDrag == landing { browser?.tabDrag = nil }
        }
    }

    /// The button is up. The press's own last events find it still there, so they don't start it again.
    private func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        watch?.invalidate()
        watch = nil
        DispatchQueue.main.async { if Self.current === self { Self.current = nil } }
    }

    // MARK: What happens meanwhile

    /// The row it's held over was laid out anew (it made room, a tab opened, the window was resized): the tab in
    /// hand takes its size and place from it, though the mouse didn't move.
    static func rowsChanged(in browser: Browser) {
        guard let pull = current, !pull.finished, browser === pull.over else { return }
        DispatchQueue.main.async { if browser === pull.over { pull.move() } }
    }

    /// A window closed.
    static func windowClosed(_ browser: Browser) {
        guard let pull = current, !pull.finished else { return }
        if browser === pull.browser { pull.stop() }
        else if browser === pull.over { pull.over = nil; pull.move() }
    }

    static func screen(at point: CGPoint) -> CGRect {
        (NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
    }
}

// MARK: A press on a window behind

/// A press on a tab, or a group's label, of a window that wasn't in front. The Mac gives such a press to the window
/// alone, to bring it forward, and the tab never hears of it: the window passes it on, so one drag is enough, as in Chrome.
@MainActor
public struct TabPress {
    fileprivate let browser: Browser
    fileprivate let item: HeldItem
    fileprivate let start: CGPoint
    fileprivate let frame: CGRect

    /// The press turned into a drag.
    public func pull() { TabPull.pickUp(item, at: start, frame: frame, in: browser) }
    /// A click with the wheel, on a tab: it closes.
    public func close() { if case .tab(let tab) = item { browser.close(tab) } }
    public func isSame(as other: TabPress) -> Bool { item.id == other.item.id }
    /// It was a click.
    public func show() { if case .tab(let tab) = item { browser.select(tab) } }
}

extension Browser {
    /// What a press at `point` (from the window's top left) that landed on `view` is on.
    func press(at point: CGPoint, on view: NSView) -> TabPress? {
        guard let window, let content = window.contentView, let strip = tabStrip, strip.contains(point) else { return nil }
        for (kind, row) in tabRows {
            guard let (id, frame) = row.item(at: point) else { continue }
            // The row runs on past its room when it's longer; only what you see of it counts, and nothing over it.
            if kind == .tabs, let scroller = TabPull.scroller(of: row.frame, strip, in: content, height: window.frame.height),
               !view.isDescendant(of: scroller) { continue }
            let item: HeldItem? = id.hasPrefix("g-") ? .group(String(id.dropFirst(2))) : tab(id).map { .tab($0) }
            if let item { return TabPress(browser: self, item: item, start: point, frame: frame) }
        }
        return nil
    }

    /// Where a row is. Without pinned tabs there's no row of them, and one can still come: at the start of the others.
    func row(_ kind: TabRowPlace.Kind) -> TabRowPlace? {
        if let row = tabRows[kind] { return row }
        guard kind == .pins, let tabs = tabRows[.tabs] else { return nil }
        return TabRowPlace(frame: CGRect(x: tabs.frame.minX, y: tabs.frame.minY, width: 0, height: tabs.frame.height), ids: [], widths: [], gap: 2, visitor: TabLook.pin(tabs.frame.height))
    }
}

// MARK: The picture of a tab that's out

/// The window a tab or a group would get, small, at the pointer: its tab, and its page if it's on screen.
@MainActor
final class TabPicturePanel {
    static let shared = TabPicturePanel()
    fileprivate static let card = CGSize(width: 260, height: 196)
    fileprivate static let bar: CGFloat = 34
    private static let margin: CGFloat = 30 // for its shadow

    @Observable fileprivate final class Content {
        var title = ""
        var url: URL?
        var page: NSImage?
        var group: TabGroup?
        var count = 0
    }
    private let content = Content()
    private var panel: NSPanel?
    private var tab: BrowserTab.ID?
    var window: NSWindow? { panel?.isVisible == true ? panel : nil }

    func show(_ tab: BrowserTab, of group: (TabGroup, count: Int)?, at point: CGPoint, hold: CGFloat) {
        let panel = self.panel ?? make()
        if content.group != group?.0 { content.group = group?.0 }
        if content.count != group?.count ?? 0 { content.count = group?.count ?? 0 }
        if self.tab != tab.id {
            self.tab = tab.id
            content.title = tab.displayTitle
            content.url = tab.address
            content.page = nil
            if tab.webView.window != nil, tab.address != nil {
                let setup = WKSnapshotConfiguration()
                setup.snapshotWidth = NSNumber(value: Double(Self.card.width))
                setup.afterScreenUpdates = false
                tab.webView.takeSnapshot(with: setup) { [weak self] image, _ in
                    MainActor.assumeIsolated { if self?.tab == tab.id { self?.content.page = image } }
                }
            }
        }
        let x = min(max(hold * Self.card.width, 20), Self.card.width - 20)
        panel.setFrameOrigin(CGPoint(x: point.x - x - Self.margin, y: point.y + Self.bar / 2 - Self.card.height - Self.margin))
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        guard tab != nil else { return }
        tab = nil
        panel?.orderOut(nil)
        content.page = nil
    }

    private func make() -> NSPanel {
        let size = CGSize(width: Self.card.width + Self.margin * 2, height: Self.card.height + Self.margin * 2)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: TabPicture(content: content).padding(Self.margin))
        self.panel = panel
        return panel
    }
}

private struct TabPicture: View {
    let content: TabPicturePanel.Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                if let group = content.group { GroupChip(group: group, count: content.count, folded: true).fixedSize() }
                Favicon(url: content.url, title: content.title)
                Text(content.title).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: TabPicturePanel.bar)
            .background(.look(Look.raised))
            ZStack {
                Rectangle().fill(.look(Look.card))
                if let page = content.page {
                    Color.clear.overlay(alignment: .top) { Image(nsImage: page).resizable().scaledToFill() }.clipped()
                } else {
                    Favicon(url: content.url, title: content.title).scaleEffect(2)
                }
            }
        }
        .frame(width: TabPicturePanel.card.width, height: TabPicturePanel.card.height)
        .clipShape(.rect(cornerRadius: Look.medium, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Look.medium, style: .continuous).strokeBorder(.look(Look.fieldEdge)) }
        .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
    }
}
