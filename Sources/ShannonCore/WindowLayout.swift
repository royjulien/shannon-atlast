import Foundation

/// A window: its chats and their groups, the chat you're on, and how it was left. Saved, and opened again the same way.
public struct WindowLayout: Identifiable, Hashable, Sendable {
    public let id: UUID
    private var strip: TabStrip
    /// The chat you're on; nil only in a window without chats.
    public private(set) var activeTabID: UUID?
    /// The chats you were on, the last one first.
    private var visited: [UUID] = []
    public var frame: WindowFrame?
    /// The browser profile the window was in, which of its tabs if they're not the profile's own (another window
    /// has those), and its view (chat, both, web): it opens the same way.
    public var browserProfile: String?
    public var browserTabs: String?
    public var view: String?

    public init(id: UUID = UUID(), tabs: [TerminalTab] = [], groups: [TabGroup] = [], on active: UUID? = nil, frame: WindowFrame? = nil) {
        self.id = id
        self.frame = frame
        strip = TabStrip(tabs, groups: groups)
        activeTabID = strip.tabs.first { $0.id == active }?.id ?? (active == nil ? strip.tabs.first?.id : fallback)
    }

    // MARK: - Reading

    public var tabs: [TerminalTab] { strip.tabs }
    public var groups: [TabGroup] { strip.runs.compactMap(\.group) }
    public var isEmpty: Bool { strip.runs.isEmpty }
    public var activeTab: TerminalTab? { activeTabID.flatMap { tab($0) } }

    public func tab(_ id: UUID) -> TerminalTab? {
        for run in strip.runs { if let found = run.tabs.first(where: { $0.id == id }) { return found } }
        return nil
    }

    public func tab(containingPane pane: UUID) -> TerminalTab? { tabs.first { $0.paneIDs.contains(pane) } }
    public func group(_ id: UUID) -> TabGroup? { strip.run(ofGroup: id).flatMap { strip.runs[$0].group } }
    public func tabs(in group: UUID) -> [TerminalTab] { strip.run(ofGroup: group).map { strip.runs[$0].tabs } ?? [] }

    /// The one of these you were on last, else the first.
    public func lastUsed(of some: [TerminalTab]) -> TerminalTab? {
        for id in [activeTabID].compactMap({ $0 }) + visited {
            if let one = some.first(where: { $0.id == id }) { return one }
        }
        return some.first
    }

    /// What the sidebar and the strip draw, in order: each group's name, then its chats unless it's folded.
    public var items: [SidebarItem] { strip.runs.flatMap(Self.items) }

    private static func items(of run: TabStrip.Run) -> [SidebarItem] {
        let chats = run.isFolded ? [] : run.tabs.map(SidebarItem.tab)
        return (run.group.map { [.header($0, count: run.tabs.count)] } ?? []) + chats
    }

    // MARK: - The chat you're on

    /// Goes to a chat, and unfolds what it's in: its group, the chats linked with it.
    public mutating func select(_ id: UUID) {
        guard let run = strip.run(ofTab: id) else { return }
        if strip.runs[run].isFolded, let group = strip.runs[run].group { strip.edit(group: group.id) { $0.isCollapsed = false } }
        if let lead = tab(id)?.helps { strip.fold(helpersOf: lead, false) }
        goTo(id)
    }

    /// By ⌘ and a digit: the first eight that show, and 9 for the last one.
    public mutating func select(digit: Int) {
        let showing = strip.showing
        if digit == 9, let last = showing.last { return select(last.id) }
        if showing.indices.contains(digit - 1) { select(showing[digit - 1].id) }
    }

    private mutating func goTo(_ id: UUID?) {
        guard id != activeTabID else { return }
        if let id {
            let latest = [id, activeTabID].compactMap { $0 }
            visited = (latest + visited.filter { !latest.contains($0) }).filter { tab($0) != nil }
        }
        activeTabID = id
    }

    /// The chat that shows from this place on, else the last one before it.
    private func nearest(to place: Int) -> UUID? {
        let showing = strip.showing.filter { tab($0.id).map(isFolded) == false }
        return (showing.first { $0.at >= place } ?? showing.last)?.id
    }

    /// The chat to be on when there's nothing better to go by.
    private var fallback: UUID? { strip.showing.first?.id ?? strip.tabs.first?.id }

    // MARK: - Chats

    /// Adds a chat right after the one you're on, in its group and its project, or at the end in no group.
    @discardableResult
    public mutating func add(_ tab: TerminalTab = TerminalTab(), besideActive: Bool = true, select: Bool = true) -> TerminalTab {
        let spot = besideActive ? activeTabID.map { DropSpot.beside($0, .after) } : nil
        insert(tab, at: spot ?? .atEnd, select: select)
        return self.tab(tab.id) ?? tab
    }

    /// One from elsewhere, and those that help it.
    public mutating func insert(_ tab: TerminalTab, with helpers: [TerminalTab] = [], at spot: DropSpot, select: Bool = true) {
        strip.put(tab, with: helpers, at: spot)
        if select { self.select(tab.id) } else if activeTabID == nil { goTo(tab.id) }
    }

    /// With the chats that help it. A helper put anywhere but among its lead's others is on its own again.
    public mutating func move(tab id: UUID, to spot: DropSpot) {
        if case .beside(id, _) = spot { return }
        strip.move(id, to: spot)
    }

    /// One place left (-1) or right (1), without leaving its group or going into one. Whether it could.
    public mutating func nudge(tab id: UUID, by step: Int) -> Bool { strip.nudge(tab: id, by: step) }

    /// Changes what a chat says of itself. Its group, its project and who it's linked with stay: those change by moving
    /// and linking it.
    public mutating func updateTab(_ id: UUID, _ change: (inout TerminalTab) -> Void) { strip.edit(tab: id, change) }

    /// Your own name for a chat; nothing in it gives the automatic one back.
    public mutating func rename(tab id: UUID, to name: String?) {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        updateTab(id) { $0.customTitle = name.isEmpty ? nil : name }
    }

    /// From a chat that helped another, you go back to that one.
    public mutating func removeTab(_ id: UUID) {
        if activeTabID == id, let lead = tab(id)?.helps { goTo(lead) }
        remove([id])
    }

    /// Takes a chat out with those that help it, to put in another window. From one that helped another, you go back to that.
    public mutating func takeOut(thread id: UUID) -> (tab: TerminalTab, helpers: [TerminalTab])? {
        guard let tab = tab(id) else { return nil }
        if activeTabID == id, let lead = tab.helps { goTo(lead) }
        let helpers = helpers(of: id)
        if helpers.contains(where: { $0.id == activeTabID }) || activeTabID == id { remove(Set(helpers.map(\.id) + [id])) }
        else { strip.remove(tabs: Set(helpers.map(\.id) + [id])) }
        return (tab, helpers)
    }

    /// Closes chats. If you were on one of them, you're then on the one that comes after, or before when none does.
    private mutating func remove(_ ids: Set<UUID>) {
        let place = strip.tabs.firstIndex { ids.contains($0.id) }
        strip.remove(tabs: ids)
        guard let place, let active = activeTabID, ids.contains(active) else { return }
        activeTabID = nil
        if let next = nearest(to: place) { goTo(next) }
        // Only folded groups are left: the one there opens.
        else if !isEmpty { select(tabs[min(place, tabs.count - 1)].id) }
    }

    // MARK: - Linked chats

    public func helpers(of id: UUID) -> [TerminalTab] { strip.helpers(of: id) }

    /// A chat and those it's linked with, the one they help first; only itself when it's on its own.
    public func thread(of id: UUID) -> [TerminalTab] { strip.thread(of: id) }
    public func isLinked(_ id: UUID) -> Bool { thread(of: id).count > 1 }

    /// Folded away under the chat it helps.
    public func isFolded(_ tab: TerminalTab) -> Bool { tab.helps.flatMap { self.tab($0) }?.foldsHelpers == true }

    public static func canLink(_ tab: TerminalTab) -> Bool { TabStrip.canLink(tab) }

    /// Puts the first chat under the second (or under the one that helps), with those that helped it. Whether it could.
    @discardableResult
    public mutating func link(_ id: UUID, to other: UUID) -> Bool { strip.link(id, to: other) }

    public mutating func unlink(_ id: UUID) { strip.unlink(id) }

    /// Folding the chats under another while you're on one of them takes you to the one that stays.
    public mutating func setHelpersFolded(_ id: UUID, _ folded: Bool) {
        let isOnOne = activeTab?.helps == id
        strip.fold(helpersOf: id, folded)
        if folded, isOnOne { goTo(id) }
    }

    // MARK: - Groups

    /// Puts a chat in a new group of its own, in a color the window doesn't use yet. Those it's linked with come too.
    @discardableResult
    public mutating func createGroup(with tab: UUID, name: String = "", color: GroupColor? = nil) -> TabGroup? {
        guard let old = self.tab(tab) else { return nil }
        let left = groups.filter { $0.id != old.groupID || tabs(in: $0.id).count > thread(of: tab).count }
        let group = TabGroup(name: name, color: color ?? GroupColor.unused(by: left))
        strip.wrap(tab: tab, in: group)
        return group
    }

    public mutating func updateGroup(_ id: UUID, _ change: (inout TabGroup) -> Void) {
        strip.edit(group: id, change)
        // Folded over the chat you're on: you go to one that shows, if any does.
        guard group(id)?.isCollapsed == true, let place = tabs.firstIndex(where: { $0.id == activeTabID }),
              tabs[place].groupID.flatMap(group)?.isCollapsed == true, let next = nearest(to: place) else { return }
        goTo(next)
    }

    public mutating func toggleCollapsed(_ id: UUID) { updateGroup(id) { $0.isCollapsed.toggle() } }

    /// Its chats stay where they are, in no group.
    public mutating func ungroup(_ id: UUID) { strip.unwrap(group: id) }

    /// Takes a chat out of its group, to right after it.
    public mutating func removeFromGroup(tab id: UUID) {
        if let group = tab(id)?.groupID { move(tab: id, to: .besideGroup(group, .after)) }
    }

    public mutating func insert(_ group: TabGroup, with members: [TerminalTab], at spot: DropSpot) {
        strip.put(group, with: members, at: spot)
        if let first = members.first { select(first.id) }
    }

    public mutating func moveGroup(_ id: UUID, to spot: DropSpot) {
        switch spot {
        case .inGroup(id), .besideGroup(id, _): return
        case .beside(let tab, _) where self.tab(tab)?.groupID == id: return
        default: break
        }
        if let group = group(id) { strip.put(group, with: tabs(in: id), at: spot) }
    }

    /// Takes a group out, chats and all, to put in another window.
    public mutating func takeOut(group id: UUID) -> (group: TabGroup, tabs: [TerminalTab])? {
        guard let group = group(id) else { return nil }
        let members = tabs(in: id)
        strip.remove(tabs: Set(members.map(\.id)))
        if members.contains(where: { $0.id == activeTabID }) {
            activeTabID = nil
            goTo(fallback)
        }
        return (group, members)
    }

    /// Adds groups of chats at the end, each into the group of that name if there is one.
    public mutating func add(groups new: [(name: String, tabs: [TerminalTab])]) {
        for (name, tabs) in new {
            var home = groups.first { $0.name == name }?.id
            for tab in tabs {
                insert(tab, at: home.map(DropSpot.inGroup) ?? .atEnd, select: false)
                if home == nil { home = createGroup(with: tab.id, name: name)?.id }
            }
        }
    }

    // MARK: - Projects

    public func project(ofGroup id: UUID) -> UUID? { strip.run(ofGroup: id).flatMap { strip.runs[$0].project } }

    /// A project's chats, in order; nil: those in none.
    public func tabs(inProject id: UUID?) -> [TerminalTab] { tabs.filter { $0.projectID == id } }

    /// What a project lists in the sidebar. The runs of its routines are apart (`routineRuns`), except one you put in
    /// a group.
    public func items(inProject id: UUID?) -> [SidebarItem] {
        strip.runs.filter { $0.project == id && ($0.group != nil || $0.tabs[0].routineID == nil) }.flatMap(Self.items)
    }

    /// The runs of routines in a project (nil: in none), as they came: listed under its Scheduled.
    public func routineRuns(inProject id: UUID?) -> [TerminalTab] {
        strip.runs.filter { $0.group == nil && $0.project == id }.flatMap(\.tabs).filter { $0.routineID != nil }
    }

    /// The project is gone; its chats stay, in none.
    public mutating func removeProject(_ id: UUID) { strip.reassign { $0.project == id ? nil : $0.project } }

    /// Gives every chat the project `pick` says. A group goes whole, where most of its chats would.
    public mutating func assignProjects(_ pick: (TerminalTab) -> UUID?) {
        strip.reassign { run in
            var votes: [(project: UUID, count: Int)] = []
            for project in run.tabs.compactMap(pick) {
                if let i = votes.firstIndex(where: { $0.project == project }) { votes[i].count += 1 } else { votes.append((project, 1)) }
            }
            let most = votes.map(\.count).max()
            return votes.first { $0.count == most }?.project
        }
    }
}

// MARK: - Saving

extension WindowLayout: Codable {
    private enum Key: String, CodingKey {
        case id, tabs, groups, active = "activeTabID", visited = "recent", frame, browserProfile, browserTabs, view
    }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: Key.self)
        self.init(id: try saved.decode(UUID.self, forKey: .id), tabs: try saved.decode([TerminalTab].self, forKey: .tabs),
                  groups: try saved.decode([TabGroup].self, forKey: .groups), on: try saved.decodeIfPresent(UUID.self, forKey: .active),
                  frame: try saved.decodeIfPresent(WindowFrame.self, forKey: .frame))
        visited = try saved.decodeIfPresent([UUID].self, forKey: .visited) ?? []
        browserProfile = try saved.decodeIfPresent(String.self, forKey: .browserProfile)
        browserTabs = try saved.decodeIfPresent(String.self, forKey: .browserTabs)
        view = try saved.decodeIfPresent(String.self, forKey: .view)
    }

    public func encode(to encoder: Encoder) throws {
        var out = encoder.container(keyedBy: Key.self)
        try out.encode(id, forKey: .id)
        try out.encode(tabs, forKey: .tabs)
        try out.encode(groups, forKey: .groups)
        try out.encodeIfPresent(activeTabID, forKey: .active)
        if !visited.isEmpty { try out.encode(visited, forKey: .visited) }
        try out.encodeIfPresent(frame, forKey: .frame)
        try out.encodeIfPresent(browserProfile, forKey: .browserProfile)
        try out.encodeIfPresent(browserTabs, forKey: .browserTabs)
        try out.encodeIfPresent(view, forKey: .view)
    }
}
