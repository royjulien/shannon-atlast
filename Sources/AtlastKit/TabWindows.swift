import SwiftUI

// Tabs between windows, as in other browsers: drag a tab (or a sidebar group) out of its window and it
// opens in a window of its own; drag it onto another window of the same profile and it joins that
// window's tabs where it's dropped.
//
// A window of its own is a "space": a Profile with an owner. It shares the owner's sign-ins, history,
// bookmarks, name and colour; only its tabs, groups and selection are its own. Closing its window closes
// its tabs (⌘⇧T brings them back together); quitting keeps it, and it opens again at the next launch.

extension Browser {
    // MARK: Spaces

    private static let spacesKey = "spaces"

    func saveSpaces() {
        let records = app.spaces.compactMap { space in space.owner.map { ["id": space.id, "owner": $0.id] } }
        Atlast.defaults.set(records, forKey: Self.spacesKey)
    }

    /// At launch, after the profiles: the tabs of each window of its own are back with their profile's, as
    /// Shannon's windows come back on a profile.
    func restoreSpaces() {
        let records = Atlast.defaults.array(forKey: Self.spacesKey) as? [[String: String]] ?? []
        for record in records {
            guard let id = record["id"], let owner = profiles.first(where: { $0.id == record["owner"] }) else { continue }
            let space = Profile(space: id, of: owner)
            restore(space)
            app.spaces.append(space)
            mergeSpace(space)
        }
        saveSpaces()
    }

    /// At launch: every window that was open at quit, each on its profile and where it was, front one last
    /// so it ends up in front; then any window of its own (space) not among them.
    func restoreWindows() {
        let records = Atlast.defaults.array(forKey: AppState.openWindowsKey) as? [[String: String]] ?? []
        var opening = Set(app.openBrowsers.map(\.currentProfile.id))
        for record in records.reversed() {
            guard let id = record["id"], let frame = record["frame"].map(NSRectFromString), frame.width > 0 else { continue }
            if currentProfile.id == id {
                window?.setFrame(frame, display: true)
                continue
            }
            let known = profiles.contains { $0.id == id } || app.spaces.contains { $0.id == id }
            guard known, !opening.contains(id) else { continue }
            opening.insert(id)
            app.placements[id] = frame
            app.openWindow?(id)
        }
        for space in app.spaces where !opening.contains(space.id) {
            app.openWindow?(space.id)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            self.app.windowsRestored = true
            self.app.saveOpenWindows()
        }
        // The window that was in front stays in front.
        if let front = records.first?["id"], front == currentProfile.id {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.window?.makeKeyAndOrderFront(nil) }
        }
    }

    private func makeSpace(for profile: Profile) -> Profile {
        let space = Profile(space: "\(profile.home.id)~\(UUID().uuidString.prefix(8).lowercased())", of: profile.home)
        app.spaces.append(space)
        saveSpaces()
        return space
    }

    private func forget(_ space: Profile) {
        for key in ["tabs.v2.", "selected.", "groups."] { Atlast.defaults.removeObject(forKey: key + space.id) }
    }

    private func removeSpace(_ space: Profile) {
        app.spaces.removeAll { $0 === space }
        forget(space)
        saveSpaces()
        scheduleSessionBackup()
    }

    /// A space's last tab went: its window closes, and the space with it.
    func closeSpace(_ space: Profile) {
        if let browser = app.openBrowsers.first(where: { $0.currentProfile === space }), let window = browser.window {
            DispatchQueue.main.async { window.performClose(nil) }
        } else {
            removeSpace(space)
        }
    }

    /// A space's tabs back with its profile's own (after them), and the space gone.
    func mergeSpace(_ space: Profile) {
        guard let owner = space.owner else { return }
        let tabs = space.tabs
        let groups = space.groups
        space.tabs = []
        for group in groups where !owner.groups.contains(where: { $0.id == group.id }) { owner.groups.append(group) }
        for tab in tabs { tab.delegate?.profile = owner }
        owner.tabs += tabs
        keepPinsFirst(owner)
        save(owner)
        removeSpace(space)
    }

    /// This window is closing. A space's tabs close with it (remembered together for ⌘⇧T), unless the app
    /// is quitting, when they're kept for the next launch.
    func windowClosed() {
        window = nil
        if !app.terminating { DispatchQueue.main.async { self.app.saveOpenWindows() } }
        let space = currentProfile
        guard space.owner != nil, app.spaces.contains(where: { $0 === space }), !app.terminating else { return }
        closeTogether(space.tabs)
        removeSpace(space)
    }

    // MARK: Moving tabs between windows

    /// The tabs a drag carries: one tab, or a group's.
    fileprivate func carried(_ item: String, in profile: Profile) -> (tabs: [BrowserTab], group: TabGroup?) {
        if item.hasPrefix("g-") {
            let id = String(item.dropFirst(2))
            return (profile.tabs.filter { $0.groupID == id }, profile.groups.first { $0.id == id })
        }
        return (profile.tabs.filter { "t-\($0.id)" == item }, nil)
    }

    /// Takes tabs out of a list; the selection moves to a neighbour, as when closing.
    fileprivate func detach(_ tabs: [BrowserTab], from profile: Profile) {
        let ids = Set(tabs.map(\.id))
        let selected = profile.tabs.firstIndex { $0.id == profile.selectedTabID }
        profile.tabs.removeAll { ids.contains($0.id) }
        if let id = profile.selectedTabID, ids.contains(id) {
            let index = min(selected ?? 0, profile.tabs.count - 1)
            profile.selectedTabID = profile.tabs.indices.contains(index) ? profile.tabs[index].id : nil
        }
        save(profile)
    }

    /// Puts tabs at the end of a list (a group keeps its name and colour); the drop then places them.
    fileprivate func attach(_ tabs: [BrowserTab], group: TabGroup?, to profile: Profile, browser: Browser?) {
        if let group {
            if !profile.groups.contains(where: { $0.id == group.id }) { profile.groups.append(group) }
        }
        for tab in tabs {
            if group == nil { tab.groupID = nil }
            tab.pinned = false
            tab.delegate?.profile = profile
            if let browser { tab.delegate?.home = browser }
        }
        profile.tabs += tabs
    }

    /// The topmost Atlast window under a point on screen.
    fileprivate func browser(atScreen point: CGPoint) -> Browser? {
        let browsers = app.openBrowsers
        for window in NSApp.orderedWindows where window.isVisible && window.frame.contains(point) {
            if let browser = browsers.first(where: { $0.window === window }) { return browser }
        }
        return nil
    }

    fileprivate func screenPoint(_ point: CGPoint) -> CGPoint? {
        guard let window else { return nil }
        return CGPoint(x: window.frame.minX + point.x, y: window.frame.maxY - point.y)
    }

    fileprivate func windowPoint(_ point: CGPoint) -> CGPoint? {
        guard let window else { return nil }
        return CGPoint(x: point.x - window.frame.minX, y: window.frame.maxY - point.y)
    }

    /// While a tab is dragged: whether the pointer has left this window, for another one of the same
    /// profile (which then shows where it would land) or for no window at all (a window of its own).
    /// Returns true when the pointer is away from this window.
    func dragAcrossWindows(_ drag: inout TabDrag) -> Bool {
        guard let screen = screenPoint(drag.location) else { return false }
        let under = browser(atScreen: screen)
        let peer = under === self ? nil : under
        if dragPeer !== peer {
            dragPeer?.tabDrag = nil
            dragPeer = nil
        }
        drag.outside = false
        drag.away = under !== self
        if under === self {
            TearOffGhost.shared.hide()
            return false
        }
        drag.target = nil
        drag.intoGroup = nil
        if let peer {
            TearOffGhost.shared.hide()
            // Tabs only go to another window of their own profile, which has their sign-ins.
            guard peer.currentProfile.home === currentProfile.home, let local = peer.windowPoint(screen) else { return true }
            dragPeer = peer
            peer.foreignDragMoved(drag, location: local)
            return true
        }
        drag.outside = true
        if !drag.isGroup, let tab = tab(forItem: drag.item) {
            TearOffGhost.shared.show(title: tab.displayTitle, url: tab.address, at: screen, grab: drag.grab, size: drag.size)
        } else if drag.isGroup, let group = group(String(drag.item.dropFirst(2))) {
            TearOffGhost.shared.show(title: group.title(count: members(of: group.id).count), url: nil, at: screen,
                                     grab: drag.grab, size: drag.size, tint: group.tint)
        }
        return true
    }

    /// Another window's tab over this one: the lists here open a gap where it would land.
    private func foreignDragMoved(_ source: TabDrag, location: CGPoint) {
        var drag = tabDrag?.foreign == true && tabDrag?.item == source.item ? tabDrag! :
            TabDrag(item: source.item, source: "elsewhere", from: 0, target: nil, to: 0, location: location,
                    grab: source.grab, size: source.size, origin: source.origin, foreign: true)
        drag.location = location
        let (target, to, into) = dropTarget(for: drag)
        let moved = target != drag.target || to != drag.to || into != drag.intoGroup
        drag.target = target
        drag.to = to
        drag.intoGroup = into
        if moved { withAnimation(.snappy(duration: 0.2)) { tabDrag = drag } } else { tabDrag = drag }
    }

    /// Let go away from this window. Returns whether it went somewhere (otherwise it glides back).
    func finishDragAcrossWindows(_ drag: TabDrag) -> Bool {
        TearOffGhost.shared.hide()
        let peer = dragPeer
        dragPeer = nil
        if let peer, let foreign = peer.tabDrag, foreign.foreign {
            peer.tabDrag = nil
            moveAcross(drag.item, to: peer, drop: foreign)
            return true
        }
        if drag.outside, let screen = screenPoint(drag.location) {
            tearOff(drag, at: screen)
            return true
        }
        return false
    }

    /// Dropped on another window: the tabs join its list where they were dropped (or at the end, if
    /// dropped on its page), and that window comes forward showing them.
    private func moveAcross(_ item: String, to peer: Browser, drop: TabDrag) {
        let source = currentProfile, target = peer.currentProfile
        let (tabs, group) = carried(item, in: source)
        guard !tabs.isEmpty, source !== target else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            detach(tabs, from: source)
            peer.attach(tabs, group: group, to: target, browser: peer)
            if drop.target != nil || drop.intoGroup != nil { peer.drop(drop) }
            peer.keepPinsFirst(target)
            target.selectedTabID = tabs.first?.id
            peer.focusedClaudeTabID = nil
            peer.save(target)
        }
        NSApp.activate()
        peer.window?.makeKeyAndOrderFront(nil)
        if source.owner != nil, source.tabs.isEmpty { closeSpace(source) }
    }

    /// Dropped where there's no Atlast window: the tabs open in a window of their own, under the pointer.
    /// A window's only tabs can't leave it; the window moves there instead.
    private func tearOff(_ drag: TabDrag, at screen: CGPoint) {
        guard let window else { return }
        let source = currentProfile
        let (tabs, group) = carried(drag.item, in: source)
        guard !tabs.isEmpty else { return }
        // Keep the tab under the pointer where it was in its window.
        let grab = CGPoint(x: drag.origin.x + drag.grab.width, y: drag.origin.y + drag.grab.height)
        let frame = NSRect(x: screen.x - grab.x, y: screen.y + grab.y - window.frame.height,
                           width: window.frame.width, height: window.frame.height)
        if tabs.count == source.tabs.count {
            window.setFrame(frame, display: true, animate: false)
            return
        }
        // The window first: without one the tabs stay where they are.
        guard let other = app.openProfileWindow?(source.home.id) else { return }
        let space = makeSpace(for: source)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            detach(tabs, from: source)
            attach(tabs, group: group, to: space, browser: nil)
            space.selectedTabID = tabs.first?.id
            save(space)
        }
        other.switchProfile(space, remember: false)
        for tab in space.tabs { tab.delegate?.home = other }
        other.window?.setFrame(frame, display: true)
        other.window?.makeKeyAndOrderFront(nil)
    }

    /// A window that just opened: placed where its tab was dropped, and its tabs answer to it.
    func windowOpened(_ window: NSWindow) {
        for tab in currentProfile.tabs { tab.delegate?.home = self }
        if let frame = app.placements.removeValue(forKey: currentProfile.id) {
            window.setFrame(frame, display: true)
        }
        if !app.terminating { DispatchQueue.main.async { self.app.saveOpenWindows() } }
        // A second window on the same tabs (macOS bringing one back that was already reopened) would fight
        // over their pages: it goes.
        if app.openBrowsers.contains(where: { $0 !== self && $0.currentProfile === currentProfile }) {
            DispatchQueue.main.async { window.close() }
        } else {
            // Links handed over while Atlast was still opening.
            DispatchQueue.main.async { self.app.openLinks([]) }
        }
    }
}

extension AppState {
    static let openWindowsKey = "windows.open"

    /// Which windows are open, front first, with the profile each shows and its frame: quitting and
    /// opening Atlast again brings them all back (macOS doesn't when "Close windows when quitting an
    /// application" is on, its default).
    func saveOpenWindows() {
        // Not before last time's windows are back: the first window alone would overwrite the list.
        guard windowsRestored else { return }
        let order = NSApp.orderedWindows
        let browsers = openBrowsers.sorted { a, b in
            (a.window.flatMap { order.firstIndex(of: $0) } ?? .max) < (b.window.flatMap { order.firstIndex(of: $0) } ?? .max)
        }
        let records = browsers.compactMap { browser -> [String: String]? in
            guard let window = browser.window, window.isVisible || window.isMiniaturized else { return nil }
            return ["id": browser.currentProfile.id, "frame": NSStringFromRect(window.frame)]
        }
        Atlast.defaults.set(records, forKey: Self.openWindowsKey)
    }

    /// Links from other apps (Shannon, `open -a Atlast <url>`), each in a new tab of the front window.
    /// Before a window is up they wait for the first one.
    func openLinks(_ urls: [URL]) {
        pendingLinks += urls.filter { ["http", "https", "file"].contains($0.scheme?.lowercased() ?? "") }
        guard !pendingLinks.isEmpty,
              let browser = openBrowsers.first(where: { $0.window?.isKeyWindow == true })
                ?? openBrowsers.first(where: { $0.window?.isMainWindow == true }) ?? openBrowsers.first
        else {
            if !pendingLinks.isEmpty { openWindowForLinks() }
            return
        }
        let links = pendingLinks
        pendingLinks = []
        for url in links {
            if url.isFileURL {
                let tab = browser.newTab(select: true)
                tab.webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            } else {
                browser.newTab(url: url)
            }
        }
        browser.window?.makeKeyAndOrderFront(nil)
        if let page = browser.currentTab?.webView { browser.window?.makeFirstResponder(page) }
        NSApp.activate()
    }
}

extension AppState {
    /// Links waiting and no window: launched by a link, macOS doesn't have SwiftUI open its first window
    /// (or every window was closed). One opens, and takes the links when it's up (Browser.windowOpened).
    fileprivate func openWindowForLinks() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
            guard !pendingLinks.isEmpty, openBrowsers.isEmpty else { return }
            if let openWindow {
                openWindow(Atlast.defaults.string(forKey: "currentProfile") ?? "personal")
            } else {
                // No window has ever been up: ask the app to reopen, which has SwiftUI open its window.
                let me = NSAppleEventDescriptor(processIdentifier: ProcessInfo.processInfo.processIdentifier)
                let reopen = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
                                                    targetDescriptor: me, returnID: AEReturnID(kAutoGenerateReturnID),
                                                    transactionID: AETransactionID(kAnyTransactionID))
                _ = try? reopen.sendEvent(options: [.noReply], timeout: 2)
            }
        }
    }
}

/// The dragged tab, shown on its own while it's outside every Atlast window: let go and it opens there.
@MainActor
final class TearOffGhost {
    static let shared = TearOffGhost()
    private var panel: NSPanel?

    func show(title: String, url: URL?, at screen: CGPoint, grab: CGSize, size: CGSize, tint: Color? = nil) {
        let width = max(size.width, 220), height = max(size.height, 36)
        let panel = self.panel ?? {
            let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            self.panel = panel
            return panel
        }()
        let grabX = min(grab.width, width - 12)
        panel.contentView = NSHostingView(rootView: TearOffCard(title: title, url: url, tint: tint)
            .frame(width: width, height: height)
            .padding(20))
        panel.setFrame(NSRect(x: screen.x - grabX - 20, y: screen.y - (height - grab.height) - 20,
                              width: width + 40, height: height + 40), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        panel?.orderOut(nil)
    }
}

private struct TearOffCard: View {
    let title: String
    let url: URL?
    let tint: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            if let tint {
                RoundedRectangle(cornerRadius: 4.5).fill(tint).frame(width: 16, height: 16)
            } else {
                Favicon(url: url, title: title)
            }
            Text(title).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "macwindow.badge.plus")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(scheme == .dark ? Color(white: 0.24) : Color.white)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
        )
    }
}
