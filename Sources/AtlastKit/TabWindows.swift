import SwiftUI

// Tabs and windows, as in other browsers: each window has tabs of its own, and a tab can go to a window of its
// own or to another window of its profile (dragged: TabPull; or from its menu).
//
// A profile's first window shows the profile's own tabs. Any other window on that profile has a "space": a
// Profile with an owner. It shares the owner's sign-ins, history, bookmarks, name and colour; only its tabs,
// groups and selection are its own. No two windows ever show the same tabs. Closing a space's window closes its
// tabs (⌘⇧T brings them back together); quitting keeps them, and its window opens on them again.

extension AppState {
    /// The window on a set of tabs.
    func window(on tabs: Profile) -> Browser? { windows.lazy.compactMap(\.browser).first { $0.claimed && $0.currentProfile === tabs } }

    /// Shannon's windows are back, each on its tabs. The spaces whose window isn't go back to their profile, and
    /// a profile no window is on takes the place of a space of its own that one is: nothing stays out of reach.
    func windowsAreBack() {
        for space in spaces where window(on: space) == nil { space.owner.map { _ in anyBrowser?.mergeSpace(space) } }
        for browser in windows.compactMap(\.browser) where browser.claimed {
            guard let owner = browser.currentProfile.owner, window(on: owner) == nil else { continue }
            browser.switchProfile(owner, remember: false)
        }
    }

    private var anyBrowser: Browser? { windows.lazy.compactMap(\.browser).first }
}

extension Browser {
    // MARK: Spaces

    private static let spacesKey = "spaces"

    private func saveSpaces() {
        let records = app.spaces.filter { !$0.isPrivate }.compactMap { space in space.owner.map { ["id": space.id, "owner": $0.id] } }
        Atlast.defaults.set(records, forKey: Self.spacesKey)
    }

    /// At launch, after the profiles. Each waits for its window (AppState.windowsAreBack).
    func restoreSpaces() {
        let records = Atlast.defaults.array(forKey: Self.spacesKey) as? [[String: String]] ?? []
        for record in records {
            guard let id = record["id"], !app.spaces.contains(where: { $0.id == id }),
                  let owner = profiles.first(where: { $0.id == record["owner"] }) else { continue }
            let space = Profile(space: id, of: owner)
            restore(space)
            app.spaces.append(space)
        }
    }

    func makeSpace(for profile: Profile) -> Profile {
        let space = Profile(space: profile.home.id + Profile.spaceMark + UUID().uuidString.prefix(8).lowercased(), of: profile.home)
        app.spaces.append(space)
        saveSpaces()
        return space
    }

    func removeSpace(_ space: Profile) {
        guard app.spaces.contains(where: { $0 === space }) else { return }
        app.spaces.removeAll { $0 === space }
        for key in ["tabs.v2.", "selected.", "groups."] { Atlast.defaults.removeObject(forKey: key + space.id) }
        saveSpaces()
        scheduleSessionBackup()
        if space.isPrivate { endPrivateBrowsing() }
    }

    /// A space's tabs back with its profile's own (after them), and the space gone.
    func mergeSpace(_ space: Profile) {
        guard let owner = space.owner else { return }
        move(space.tabs, from: space, to: owner)
        if owner.selectedTab == nil { owner.selectedTabID = owner.tabs.first?.id }
        save(owner)
        removeSpace(space)
    }

    /// What this window shows when it goes to a profile: the tabs it left there, else the profile's own, else,
    /// when another window is on those, a new set.
    func tabs(for profile: Profile) -> Profile {
        guard profile.owner == nil else { return taken(profile) ? makeSpace(for: profile) : profile }
        if let kept = parked.removeValue(forKey: profile.id), app.spaces.contains(where: { $0 === kept }) { return kept }
        if !taken(profile) { return profile }
        return currentProfile !== profile && currentProfile.home === profile ? currentProfile : makeSpace(for: profile)
    }

    private func taken(_ tabs: Profile) -> Bool {
        app.windows.contains { $0.browser !== self && $0.browser?.claimed == true && $0.browser?.currentProfile === tabs }
    }

    /// Leaving a space for `next`: empty, it goes; for its own profile, it takes its tabs there; else it waits here
    /// for this window to come back to that profile.
    func leaveSpace(_ space: Profile, for next: Profile) {
        guard let owner = space.owner, app.spaces.contains(where: { $0 === space }) else { return }
        if space.tabs.isEmpty { removeSpace(space) }
        else if next === owner {
            let selected = space.selectedTabID
            mergeSpace(space)
            owner.selectedTabID = selected
            save(owner)
        } else { parked[owner.id] = space }
    }

    /// The last tab of a set left it. A window with nothing else in it goes too, as in Chrome; Shannon says.
    func tabsGone(from tabs: Profile) {
        guard tabs.tabs.isEmpty, closingBatch == nil else { return }
        let shown = app.window(on: tabs)
        if shown?.onTabsGone?() == true { return }
        if tabs.isPrivate { endPrivateBrowsing() } else if shown == nil, tabs.owner != nil { removeSpace(tabs) }
    }

    /// This window closed. A space's tabs close with it (remembered together for ⌘⇧T), unless the app is
    /// quitting, when they're kept for the next launch. The profile's own always stay with the profile.
    func windowClosed() {
        window = nil
        claimed = false
        TabPull.windowClosed(self)
        guard !app.terminating else { return }
        for space in parked.values where app.spaces.contains(where: { $0 === space }) { mergeSpace(space) }
        parked = [:]
        let space = currentProfile
        guard space.owner != nil else {
            if space.isPrivate, space.tabs.isEmpty { endPrivateBrowsing() }
            return
        }
        closeTogether(space.tabs, window: true)
        removeSpace(space)
    }

    // MARK: Moving tabs between windows

    /// Tabs from one set to the end of another, with the groups that come along whole. Nothing is saved.
    private func move(_ tabs: [BrowserTab], from source: Profile, to target: Profile) {
        let ids = Set(tabs.map(\.id))
        let selected = source.tabs.firstIndex { $0.id == source.selectedTabID } ?? 0
        source.tabs.removeAll { ids.contains($0.id) }
        if let id = source.selectedTabID, ids.contains(id) {
            source.selectedTabID = source.tabs.isEmpty ? nil : source.tabs[min(selected, source.tabs.count - 1)].id
        }
        let left = Set(source.tabs.compactMap(\.groupID))
        for group in source.groups where !left.contains(group.id) && tabs.contains(where: { $0.groupID == group.id })
            && !target.groups.contains(where: { $0.id == group.id }) { target.groups.append(group) }
        let window = app.window(on: target)
        for tab in tabs {
            if left.contains(tab.groupID ?? "") || !target.groups.contains(where: { $0.id == tab.groupID }) { tab.groupID = nil }
            tab.delegate?.profile = target
            if let window { tab.delegate?.home = window }
        }
        target.tabs += tabs
        keepPinsFirst(target)
    }

    /// Tabs from another window's set into this one's.
    func takeIn(_ tabs: [BrowserTab], from source: Profile) {
        move(tabs, from: source, to: currentProfile)
        // Where they went first: cut short, they'd be saved twice rather than not at all.
        save(currentProfile)
        save(source)
    }

    /// A tab, or a whole group's (`together`), in a window of their own, `frame` on the screen. They only move once
    /// there's a window for them.
    func openWindow(for tabs: [BrowserTab], together: Bool, showing lead: BrowserTab, from source: Profile, frame: CGRect) {
        app.openPageWindow?(frame) { [self] other in
            other.switchProfile(makeSpace(for: source), remember: false)
            if !together { tabs.forEach { $0.groupID = nil } }
            other.takeIn(tabs, from: source)
            // Open: folded, the tab you're on wouldn't be in its row.
            for i in other.currentProfile.groups.indices { other.currentProfile.groups[i].collapsed = false }
            other.currentProfile.selectedTabID = lead.id
            other.save(other.currentProfile)
        }
    }

    /// "Move Tab to New Window": beside this one.
    func moveToNewWindow(_ tab: BrowserTab) { moveToNewWindow([tab], together: false, showing: tab) }
    func moveToNewWindow(_ group: TabGroup) {
        let tabs = members(of: group.id)
        if let lead = lead(of: tabs, in: currentProfile) { moveToNewWindow(tabs, together: true, showing: lead) }
    }

    private func moveToNewWindow(_ tabs: [BrowserTab], together: Bool, showing lead: BrowserTab) {
        guard let window, let set = profile(holding: lead.id) else { return }
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        openWindow(for: tabs, together: together, showing: lead, from: set,
                   frame: TabBand.window(at: CGPoint(x: window.frame.minX + 40, y: window.frame.maxY - 40), grab: .zero,
                                         from: window.frame.size, screen: screen))
        tabsGone(from: set)
    }

    var windowID: ObjectIdentifier { ObjectIdentifier(self) }

    /// The profile's other windows, which its tabs can go to.
    var otherWindows: [Browser] {
        app.openBrowsers.filter { $0 !== self && $0.claimed && $0.currentProfile !== currentProfile && $0.currentProfile.home === currentProfile.home }
    }

    /// From the menu: to the end of another window's tabs, and shown there.
    func moveToWindow(_ tab: BrowserTab, _ other: Browser) { moveToWindow([tab], showing: tab, other) }
    func moveToWindow(_ group: TabGroup, _ other: Browser) {
        let tabs = members(of: group.id)
        if let lead = lead(of: tabs, in: currentProfile) { moveToWindow(tabs, showing: lead, other) }
    }

    private func moveToWindow(_ tabs: [BrowserTab], showing lead: BrowserTab, _ other: Browser) {
        // The menu can stay open while a window closes or goes to another profile.
        guard let set = profile(holding: lead.id), otherWindows.contains(where: { $0 === other }) else { return }
        other.takeIn(tabs, from: set)
        other.window?.makeKeyAndOrderFront(nil)
        other.select(lead)
        tabsGone(from: set)
    }

    /// Whether a tab has a window to leave: a window's only tab, with nothing else in it, is there already.
    var canMoveToNewWindow: Bool { app.openPageWindow != nil && !(currentProfile.tabs.count == 1 && holdsOnlyTabs?() == true) }

    func canMoveToNewWindow(_ group: TabGroup) -> Bool {
        app.openPageWindow != nil && !(members(of: group.id).count == currentProfile.tabs.count && holdsOnlyTabs?() == true)
    }

    /// The one of these tabs to show: the one you're on, or the first.
    func lead(of tabs: [BrowserTab], in set: Profile) -> BrowserTab? { tabs.first { $0.id == set.selectedTabID } ?? tabs.first }

    // MARK: For what's being dragged (TabPull)

    /// By its TopItem.id.
    func tab(_ item: String) -> BrowserTab? { tabLists.lazy.flatMap(\.tabs).first { "t-\($0.id)" == item } }
    /// A group's tabs, whichever window they're in.
    func held(_ group: TabGroup) -> [BrowserTab] { tabLists.flatMap(\.tabs).filter { $0.groupID == group.id } }

    func index(of item: HeldItem, in row: TabRowPlace.Kind) -> Int? {
        if row == .pins { return currentProfile.tabs.filter(\.pinned).firstIndex { "t-\($0.id)" == item.id } }
        return topItems(currentProfile).firstIndex { $0.id == item.id }
    }

    func place(_ item: HeldItem, at index: Int) {
        guard case .tab(let tab) = item else { if case .group(let id) = item { placeGroup(id, at: index) }; return }
        guard self.index(of: item, in: tab.pinned ? .pins : .tabs) != index else { return }
        if tab.pinned { placePinned(tab, at: index) } else { placeTop(tab, at: index) }
    }

    /// The band the tabs' row takes on the screen: the window's whole width.
    var tabBand: CGRect? {
        guard let window, let strip = tabStrip, strip.height > 0 else { return nil }
        return CGRect(x: window.frame.minX, y: window.frame.maxY - strip.maxY, width: window.frame.width, height: strip.height)
    }

    /// A point on the screen, from the window's top left.
    func windowPoint(_ point: CGPoint) -> CGPoint? {
        window.map { CGPoint(x: point.x - $0.frame.minX, y: $0.frame.maxY - point.y) }
    }
}
