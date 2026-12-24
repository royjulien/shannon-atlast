import SwiftUI

/// A closed tab, kept so ⌘⇧T can bring it back where it was.
struct ClosedTab: Codable {
    var url: String
    var title: String
    var index: Int
    var pinned: Bool
    /// The group it was in, kept whole so a closed group comes back with its name and colour.
    var group: TabGroup?
    /// The set of tabs whose window closed with it: they come back in a window of their own.
    var window: String?
}

extension Browser {
    // MARK: Reopening closed tabs

    func remember(_ tab: BrowserTab, at index: Int, in profile: Profile) {
        guard let url = tab.address else { return }
        let closed = ClosedTab(url: url.absoluteString, title: tab.displayTitle, index: index, pinned: tab.pinned,
                               group: group(tab.groupID, in: profile))
        if closingBatch != nil {
            closingBatch?.append(closed)
        } else {
            pushClosed([closed], in: profile)
        }
    }

    /// Closes several tabs as one: ⌘⇧T brings them all back. `window`: theirs closes, and they're all it had.
    func closeTogether(_ tabs: [BrowserTab], window: Bool = false) {
        guard !tabs.isEmpty else { return }
        let profile = currentProfile
        closingBatch = []
        for tab in tabs { close(tab, in: profile) }
        if var batch = closingBatch, !batch.isEmpty {
            if window { for i in batch.indices { batch[i].window = profile.id } }
            pushClosed(batch, in: profile)
        }
        closingBatch = nil
        tabsGone(from: profile)
    }

    private func pushClosed(_ batch: [ClosedTab], in profile: Profile) {
        var stack = closedStack(profile)
        stack.append(batch)
        if stack.count > 30 { stack.removeFirst(stack.count - 30) }
        keep(stack, for: profile)
    }

    /// Private tabs can be reopened while private browsing lasts; they're never written down.
    private func keep(_ stack: [[ClosedTab]], for profile: Profile) {
        app.closedTabs[profile.home.id] = stack
        if !profile.isPrivate { Atlast.defaults.set(try? JSONEncoder().encode(stack), forKey: "closed.\(profile.home.id)") }
    }

    private func closedStack(_ profile: Profile) -> [[ClosedTab]] {
        if let stack = app.closedTabs[profile.home.id] { return stack }
        if profile.isPrivate { return [] }
        let stack = Atlast.defaults.data(forKey: "closed.\(profile.home.id)")
            .flatMap { try? JSONDecoder().decode([[ClosedTab]].self, from: $0) } ?? []
        app.closedTabs[profile.home.id] = stack
        return stack
    }

    var canReopenClosedTab: Bool { !closedStack(currentProfile).isEmpty }

    /// ⌘⇧T: the last closed tab (or tabs closed together) back in place, loaded; a closed window's in a window again.
    func reopenClosedTab() {
        let stack = closedStack(currentProfile), last = stack.count - 1
        guard stack.last?.first?.window != nil, let window, let open = app.openPageWindow else { return reopen(batch: last) }
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame, from = currentProfile
        open(TabBand.window(at: CGPoint(x: window.frame.minX + 40, y: window.frame.maxY - 40), grab: .zero, from: window.frame.size, screen: screen)) { [self] other in
            other.switchProfile(makeSpace(for: from), remember: false)
            other.reopen(batch: last)
        }
    }

    /// "Reopen Closed Window": the tabs that closed with it, by the set it had.
    func reopenTabs(ofWindow id: String) {
        guard let batch = closedStack(currentProfile).lastIndex(where: { $0.first?.window == id }) else { return }
        reopen(batch: batch)
    }

    /// The last pages you closed in a profile, newest first.
    func closedRecently(in profile: Profile, limit: Int = 3) -> [ClosedPage] {
        var out: [ClosedPage] = []
        for (i, batch) in closedStack(profile).enumerated().reversed() {
            guard let first = batch.first, !out.contains(where: { $0.url == first.url }) else { continue }
            let title = batch.count > 1 ? "\(first.title) and \(batch.count - 1) more" : first.title
            out.append(ClosedPage(id: "\(i)-\(first.url)", batch: i, title: title, url: first.url))
            if out.count == limit { break }
        }
        return out
    }

    /// One of those, in place of the empty tab you picked it on.
    func reopen(_ page: ClosedPage) {
        let blank = currentProfile.selectedTab.flatMap { $0.address == nil ? $0 : nil }
        reopen(batch: page.batch)
        if let blank { close(blank, in: currentProfile, keep: false) }
    }

    private func reopen(batch index: Int) {
        let profile = currentProfile
        var stack = closedStack(profile)
        guard stack.indices.contains(index) else { return }
        let batch = stack.remove(at: index)
        keep(stack, for: profile)
        focusedClaudeTabID = nil
        seen = nil
        var last: BrowserTab?
        // Closing went from the first tab on, so each index was counted after the earlier ones left;
        // putting them back in reverse order restores every place.
        for closed in batch.reversed() {
            guard let url = URL(string: closed.url) else { continue }
            let tab = makeTab(in: profile)
            tab.pendingTitle = closed.title
            tab.pinned = closed.pinned
            if let group = closed.group {
                if !profile.groups.contains(where: { $0.id == group.id }) { profile.groups.append(group) }
                tab.groupID = group.id
            }
            profile.tabs.insert(tab, at: min(closed.index, profile.tabs.count))
            tab.webView.load(URLRequest(url: url))
            last = last ?? tab
        }
        keepPinsFirst(profile)
        keepGroupsTogether(profile)
        if let last { profile.selectedTabID = last.id }
        save(profile)
    }

    /// A group's tabs side by side, in the place of its first tab.
    func keepGroupsTogether(_ profile: Profile) {
        var placed = Set<String>()
        var tabs: [BrowserTab] = []
        for tab in profile.tabs {
            guard let id = tab.groupID else { tabs.append(tab); continue }
            if placed.insert(id).inserted { tabs += profile.tabs.filter { $0.groupID == id } }
        }
        if tabs.map(\.id) != profile.tabs.map(\.id) { profile.tabs = tabs }
    }

    // MARK: Session backup

    private static var backupFile: URL { Atlast.support.appending(path: "session.json") }

    private struct Backup: Codable {
        var tabs: [String: [[String: String]]]
        var groups: [String: [TabGroup]]
        var selected: [String: Int]
    }

    /// Every profile's tabs, also kept in a file of their own, written a moment after each change.
    func scheduleSessionBackup() {
        app.sessionBackup?.cancel()
        app.sessionBackup = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.backUpSession() }
        }
    }

    /// Now: before quitting, too, so what the last second changed isn't brought back from an older copy.
    func backUpSession() {
        var backup = Backup(tabs: [:], groups: [:], selected: [:])
        for profile in tabLists where !profile.isPrivate {
            backup.tabs[profile.id] = records(profile)
            backup.groups[profile.id] = profile.groups
            backup.selected[profile.id] = Atlast.defaults.integer(forKey: "selected.\(profile.id)")
        }
        guard let data = try? JSONEncoder().encode(backup) else { return }
        try? FileManager.default.createDirectory(at: Atlast.support, withIntermediateDirectories: true)
        try? data.write(to: Self.backupFile, options: .atomic)
    }

    /// If the saved tabs are gone (settings lost, a crash mid-write) but the backup still has them, every
    /// one of them comes back. Closing all your tabs empties both, so that never brings anything back.
    func recoverLostTabs() {
        guard let data = try? Data(contentsOf: Self.backupFile),
              let backup = try? JSONDecoder().decode(Backup.self, from: data) else { return }
        for profile in profiles where profile.tabs.isEmpty {
            // Those its other windows had, too, unless they're back already.
            let sets = [profile.id] + backup.tabs.keys.filter { id in
                id.hasPrefix(profile.id + Profile.spaceMark) && !app.spaces.contains { $0.id == id }
            }.sorted()
            for id in sets {
                guard let records = backup.tabs[id], !records.isEmpty else { continue }
                restore(profile, records: records, groups: profile.groups + (backup.groups[id] ?? []), selected: id == profile.id ? backup.selected[id] ?? 0 : -1)
            }
            if !profile.tabs.isEmpty { save(profile) }
        }
    }

    // MARK: Loading tabs at launch

    /// Loads a profile's tabs the first time it's shown. The tab you see loads alone: every other tab
    /// starting with it (58 of them at once, a tab a few milliseconds apart) left it waiting its turn for the
    /// network and the processor, and it took twice as long. Once it's in, the tabs nearest it load, two at a
    /// time, so going to a neighbour is instant; the rest load when you go to them (their icons and titles are
    /// kept, so the row looks the same), and don't take memory until then.
    func preload(_ profile: Profile) {
        guard app.preloaded.insert(profile.id).inserted else { return }
        let tabs = profile.tabs
        let selected = tabs.firstIndex { $0.id == profile.selectedTabID } ?? 0
        let nearest = tabs.indices.filter { $0 != selected }
            .sorted { (tabs[$0].pinned ? -1 : abs($0 - selected)) < (tabs[$1].pinned ? -1 : abs($1 - selected)) }
            .prefix(Self.preloadedNeighbours).map { tabs[$0] }
        #if DEBUG
        if tabs.indices.contains(selected) { Self.timeFirstPage(tabs[selected], of: tabs.count) }
        #endif
        Task { [weak self] in
            if tabs.indices.contains(selected) {
                tabs[selected].activate()
                await Self.loaded(tabs[selected], within: 6)
            }
            guard self != nil else { return }
            // Two lanes, each a page at a time.
            for lane in 0..<2 {
                let mine = nearest.enumerated().filter { $0.offset % 2 == lane }.map(\.element)
                Task { @MainActor in
                    for tab in mine where tab.pendingURL != nil {
                        tab.activate()
                        await Self.loaded(tab, within: 6)
                    }
                }
            }
        }
    }

    /// Tabs loaded at launch besides the one you see.
    static let preloadedNeighbours = 6

    /// Waits for a tab's page to be in (or for `seconds`, for a page that never quite finishes).
    static func loaded(_ tab: BrowserTab, within seconds: Double) async {
        let start = Date()
        while tab.pendingURL != nil || tab.isLoading || tab.url == nil, Date().timeIntervalSince(start) < seconds {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    #if DEBUG
    /// How long the tab you see at launch takes to finish loading, appended to launch-timing.txt.
    static func timeFirstPage(_ tab: BrowserTab, of count: Int) {
        let start = Date()
        Task { @MainActor in
            while tab.isLoading || tab.url == nil || tab.pendingURL != nil {
                try? await Task.sleep(for: .milliseconds(50))
                if Date().timeIntervalSince(start) > 60 { break }
            }
            let line = String(format: "first page ready in %.0f ms (%d tabs)\n", Date().timeIntervalSince(start) * 1000, count)
            let file = Atlast.support.appending(path: "launch-timing.txt")
            if let handle = try? FileHandle(forWritingTo: file) {
                handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
            } else {
                try? line.write(to: file, atomically: true, encoding: .utf8)
            }
        }
    }
    #endif
}
