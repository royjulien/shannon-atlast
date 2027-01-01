import Foundation

/// One window's tabs and groups.
///
/// Tabs are a flat ordered list; a tab belongs to a group via `groupID`.
/// Invariants (checked by `violations()`):
/// - the tabs of one group are contiguous
/// - every referenced group exists, and every group has at least one tab
/// - a chat that helps another (`helps`) comes right after it and its other helpers, in the same group and project;
///   a helper has no helpers of its own
/// - `activeTabID` is nil iff there are no tabs, else points at an existing tab
public struct WindowLayout: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public private(set) var tabs: [TerminalTab]
    public private(set) var groups: [UUID: TabGroup]
    public private(set) var activeTabID: UUID? {
        didSet {
            guard let id = activeTabID, id != oldValue else { return }
            recent = [id] + ((oldValue.map { [$0] } ?? []) + recent.filter { $0 != oldValue }).filter { $0 != id && tab($0) != nil }
        }
    }
    /// The chats you were on, the last one first.
    private var recent: [UUID] = []
    public var frame: WindowFrame?
    /// The browser profile the window was in, which of its tabs if they're not the profile's own (another window
    /// has those), and its view (chat, both, web): it opens the same way.
    public var browserProfile: String?
    public var browserTabs: String?
    public var view: String?

    public init(id: UUID = UUID(), tabs: [TerminalTab] = [], groups: [TabGroup] = [],
                activeTabID: UUID? = nil, frame: WindowFrame? = nil) {
        self.id = id
        self.tabs = tabs
        self.groups = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        self.activeTabID = activeTabID ?? tabs.first?.id
        self.frame = frame
        normalize()
    }

    // Groups are stored as an array in JSON; a UUID-keyed dictionary encodes as a flat key/value list.
    private enum CodingKeys: String, CodingKey { case id, tabs, groups, activeTabID, frame, browserProfile, browserTabs, view, recent }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id),
                  tabs: try c.decode([TerminalTab].self, forKey: .tabs),
                  groups: try c.decode([TabGroup].self, forKey: .groups),
                  activeTabID: try c.decodeIfPresent(UUID.self, forKey: .activeTabID),
                  frame: try c.decodeIfPresent(WindowFrame.self, forKey: .frame))
        browserProfile = try c.decodeIfPresent(String.self, forKey: .browserProfile)
        browserTabs = try c.decodeIfPresent(String.self, forKey: .browserTabs)
        view = try c.decodeIfPresent(String.self, forKey: .view)
        recent = try c.decodeIfPresent([UUID].self, forKey: .recent) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(tabs, forKey: .tabs)
        try c.encode(orderedGroups, forKey: .groups)
        try c.encodeIfPresent(activeTabID, forKey: .activeTabID)
        try c.encodeIfPresent(frame, forKey: .frame)
        try c.encodeIfPresent(browserProfile, forKey: .browserProfile)
        try c.encodeIfPresent(browserTabs, forKey: .browserTabs)
        try c.encodeIfPresent(view, forKey: .view)
        if !recent.isEmpty { try c.encode(recent, forKey: .recent) }
    }

    // MARK: - Queries

    public var isEmpty: Bool { tabs.isEmpty }
    public var activeTab: TerminalTab? { activeTabID.flatMap { tab($0) } }

    public func tab(_ id: UUID) -> TerminalTab? { tabs.first { $0.id == id } }
    /// The one of these you were on last, else the first.
    public func lastUsed(of some: [TerminalTab]) -> TerminalTab? {
        ([activeTabID].compactMap { $0 } + recent).lazy.compactMap { id in some.first { $0.id == id } }.first ?? some.first
    }
    public func tab(containingPane paneID: UUID) -> TerminalTab? { tabs.first { $0.paneIDs.contains(paneID) } }
    public func index(of id: UUID) -> Int? { tabs.firstIndex { $0.id == id } }
    public func group(_ id: UUID) -> TabGroup? { groups[id] }
    public func tabs(in groupID: UUID) -> [TerminalTab] { tabs.filter { $0.groupID == groupID } }

    /// Groups in strip order.
    public var orderedGroups: [TabGroup] {
        var seen = Set<UUID>()
        return tabs.compactMap { t in
            guard let g = t.groupID, seen.insert(g).inserted else { return nil }
            return groups[g]
        }
    }

    /// Tabs not hidden inside a collapsed group.
    public var visibleTabs: [TerminalTab] {
        tabs.filter { t in t.groupID.flatMap { groups[$0]?.isCollapsed } != true }
    }

    /// Chips and tabs in render order. Collapsed groups contribute only their chip.
    public var stripItems: [StripItem] {
        var items: [StripItem] = []
        var current: UUID?
        for t in tabs {
            if let g = t.groupID, g != current, let group = groups[g] {
                items.append(.chip(group, tabCount: tabs(in: g).count))
            }
            current = t.groupID
            if let g = t.groupID, groups[g]?.isCollapsed == true { continue }
            items.append(.tab(t))
        }
        return items
    }

    // MARK: - Tabs

    /// Adds a tab. By default it goes right after the active tab and joins the
    /// active tab's group (Terminal.app/Chrome "new tab next to me" behavior).
    @discardableResult
    public mutating func addTab(_ tab: TerminalTab = TerminalTab(), nextToActive: Bool = true, select: Bool = true) -> TerminalTab {
        var tab = tab
        if nextToActive, let active = activeTabID, let i = index(of: active) {
            tab.groupID = tabs[i].groupID
            tab.projectID = tabs[i].projectID
            tabs.insert(tab, at: i + 1)
        } else {
            tab.groupID = nil
            tabs.append(tab)
        }
        if select { self.select(tab.id) } else if activeTabID == nil { activeTabID = tab.id }
        normalize()
        return tab
    }

    /// Selecting a tab inside a collapsed group expands that group.
    public mutating func select(_ id: UUID) {
        guard let t = tab(id) else { return }
        activeTabID = id
        if let g = t.groupID, groups[g]?.isCollapsed == true { groups[g]?.isCollapsed = false }
        if let lead = t.helps.flatMap({ index(of: $0) }) { tabs[lead].foldsHelpers = nil }
    }

    /// ⌘1…⌘8 pick the nth visible tab; ⌘9 always picks the last.
    public mutating func selectNumber(_ number: Int) {
        let visible = visibleTabs
        guard !visible.isEmpty, number >= 1 else { return }
        let i = number == 9 ? visible.count - 1 : number - 1
        guard i < visible.count else { return }
        select(visible[i].id)
    }

    public mutating func updateTab(_ id: UUID, _ change: (inout TerminalTab) -> Void) {
        guard let i = index(of: id) else { return }
        let group = tabs[i].groupID, project = tabs[i].projectID, helps = tabs[i].helps
        change(&tabs[i])
        tabs[i].groupID = group // membership only changes through move operations
        tabs[i].helps = helps // and links through link and unlink
        tabs[i].projectID = project
    }

    public mutating func rename(tab id: UUID, to title: String?) {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        updateTab(id) { $0.customTitle = (trimmed?.isEmpty ?? true) ? nil : trimmed }
    }

    /// Removes a tab and returns it. Picks the right neighbour (else left) as new active.
    @discardableResult
    public mutating func removeTab(_ id: UUID) -> TerminalTab? {
        guard let i = index(of: id) else { return nil }
        let removed = tabs.remove(at: i)
        if activeTabID == id {
            activeTabID = nil
            let candidates = tabs.indices.filter { !isHidden(tabs[$0]) }
            if let lead = removed.helps, tab(lead) != nil {
                activeTabID = lead // back to the chat it helped
            } else if let right = candidates.first(where: { $0 >= i }) {
                activeTabID = tabs[right].id
            } else if let left = candidates.last {
                activeTabID = tabs[left].id
            } else if !tabs.isEmpty {
                select(tabs[min(i, tabs.count - 1)].id)
            }
        }
        normalize()
        return removed
    }

    // MARK: - Moving

    /// Moves a tab within this window, with the chats that help it. No-op for targets referencing one of them.
    /// A helper stays linked only among its lead's others: put anywhere else, it's a chat on its own again.
    public mutating func move(tab id: UUID, to target: DropTarget) {
        let beside: UUID? = switch target {
        case .beforeTab(let t), .afterTab(let t): t
        default: nil
        }
        let with = helpers(of: id)
        guard beside != id, !with.contains(where: { $0.id == beside }), let i = index(of: id) else { return }
        var tab = tabs.remove(at: i)
        if let lead = tab.helps, target != .afterTab(lead), beside.flatMap({ self.tab($0) })?.helps != lead { tab.helps = nil }
        tabs.removeAll { $0.helps == id }
        insertRaw(tab, at: target)
        tabs.insert(contentsOf: with, at: index(of: id)! + 1)
        normalize()
    }

    /// Inserts a tab arriving from elsewhere (another window), and those that help it. Keeps it selected if asked.
    public mutating func insert(_ tab: TerminalTab, with helpers: [TerminalTab] = [], at target: DropTarget, select: Bool = true) {
        insertRaw(tab, at: target)
        tabs.insert(contentsOf: helpers, at: index(of: tab.id)! + 1)
        if select { self.select(tab.id) } else if activeTabID == nil { activeTabID = tab.id }
        normalize()
    }

    /// Takes a tab out with the chats that help it, for another window.
    public mutating func extractThread(_ id: UUID) -> (TerminalTab, [TerminalTab])? {
        guard let tab = tab(id) else { return nil }
        let with = helpers(of: id)
        for one in with + [tab] { removeTab(one.id) }
        return (tab, with)
    }

    /// Inserts without normalizing; resolves the target against the current list.
    private mutating func insertRaw(_ tab: TerminalTab, at target: DropTarget) {
        var tab = tab
        switch target {
        case .beforeTab(let ref):
            guard let j = index(of: ref) else { return insertRaw(tab, at: .end) }
            tab.groupID = tabs[j].groupID
            tab.projectID = tabs[j].projectID
            tabs.insert(tab, at: j)
        case .afterTab(let ref):
            guard let j = index(of: ref) else { return insertRaw(tab, at: .end) }
            tab.groupID = tabs[j].groupID
            tab.projectID = tabs[j].projectID
            tabs.insert(tab, at: j + 1)
        case .intoGroup(let g):
            guard groups[g] != nil else { return insertRaw(tab, at: .end) }
            tab.groupID = g
            tab.projectID = project(ofGroup: g) ?? tab.projectID
            if let last = tabs.lastIndex(where: { $0.groupID == g }) {
                tabs.insert(tab, at: last + 1)
            } else {
                tabs.append(tab) // group emptied by the remove half of a move
            }
        case .beforeGroup(let g):
            tab.groupID = nil
            if let first = tabs.first(where: { $0.groupID == g }) { tab.projectID = first.projectID }
            tabs.insert(tab, at: tabs.firstIndex { $0.groupID == g } ?? tabs.endIndex)
        case .afterGroup(let g):
            tab.groupID = nil
            if let first = tabs.first(where: { $0.groupID == g }) { tab.projectID = first.projectID }
            let last = tabs.lastIndex { $0.groupID == g }
            tabs.insert(tab, at: last.map { $0 + 1 } ?? tabs.endIndex)
        case .end:
            tab.groupID = nil
            tabs.append(tab)
        case .intoProject(let p):
            tab.groupID = nil
            tab.projectID = p
            let last = tabs.lastIndex { $0.projectID == p }
            tabs.insert(tab, at: last.map { $0 + 1 } ?? tabs.endIndex)
        }
    }

    /// Swaps a tab with its left (-1) or right (+1) neighbour, but only if that
    /// neighbour is in the same group (or both are ungrouped). Never changes
    /// membership. Returns whether it moved. Linked chats go together; a helper stays among its lead's.
    @discardableResult
    public mutating func shift(tab id: UUID, by direction: Int) -> Bool {
        guard direction == 1 || direction == -1, let tab = tab(id) else { return false }
        let own = tab.helps == nil ? thread(of: id) : [tab]
        guard let edge = index(of: (direction == 1 ? own.last : own.first)!.id), tabs.indices.contains(edge + direction) else { return false }
        let next = tabs[edge + direction]
        guard next.groupID == tab.groupID, tab.helps == nil || next.helps == tab.helps else { return false }
        let past = tab.helps == nil ? thread(of: next.id) : [next]
        let start = min(index(of: own[0].id)!, index(of: past[0].id)!)
        tabs.replaceSubrange(start..<start + own.count + past.count, with: direction == 1 ? past + own : own + past)
        return true
    }

    // MARK: - Linked chats

    public func helpers(of id: UUID) -> [TerminalTab] { tabs.filter { $0.helps == id } }

    /// A chat and those it's linked with, the one they help first; only itself when it's on its own.
    public func thread(of id: UUID) -> [TerminalTab] {
        guard let one = tab(id) else { return [] }
        let lead = one.helps.flatMap { tab($0) } ?? one
        return [lead] + helpers(of: lead.id)
    }

    public func isLinked(_ id: UUID) -> Bool { thread(of: id).count > 1 }

    /// Links two chats: the first goes under the second (or under the one that helps), with those that helped it.
    @discardableResult
    public mutating func link(_ id: UUID, to other: UUID) -> Bool {
        let there = thread(of: other)
        guard let lead = there.first, let last = there.last, !there.contains(where: { $0.id == id }),
              let one = tab(id), Self.canLink(one), Self.canLink(lead) else { return false }
        let moving = [one] + helpers(of: id)
        tabs.removeAll { tab in moving.contains { $0.id == tab.id } }
        let under = moving.map { var t = $0; t.helps = lead.id; return t }
        tabs.insert(contentsOf: under, at: index(of: last.id)! + 1)
        normalize()
        return true
    }

    /// Not a routine's run, which is listed under Scheduled, nor a chat in the cloud, which can't be reached from here.
    public static func canLink(_ tab: TerminalTab) -> Bool { tab.routineID == nil && !tab.panes.contains { $0.cloud != nil } }

    /// Takes a chat out of its thread; the one the others help leaves them all on their own.
    public mutating func unlink(_ id: UUID) {
        for i in tabs.indices where tabs[i].id == id || tabs[i].helps == id { tabs[i].helps = nil }
        normalize()
    }

    /// Folding the chats under another while you're on one of them takes you to the one that stays.
    public mutating func setHelpersFolded(_ id: UUID, _ folded: Bool) {
        guard let i = index(of: id) else { return }
        tabs[i].foldsHelpers = folded && !helpers(of: id).isEmpty ? true : nil
        if folded, activeTab?.helps == id { activeTabID = id }
    }

    /// Folded away under the chat it helps.
    public func isFolded(_ tab: TerminalTab) -> Bool { tab.helps.flatMap { self.tab($0) }?.foldsHelpers == true }

    // MARK: - Groups

    /// Puts a tab into a brand-new group. A tab leaving another group is first
    /// moved to just after that group so groups stay contiguous.
    @discardableResult
    public mutating func createGroup(with tabID: UUID, name: String = "", color: GroupColor? = nil) -> TabGroup? {
        // A helper goes where the chat it helps goes.
        guard let t = thread(of: tabID).first else { return nil }
        let tabID = t.id
        if let old = t.groupID {
            move(tab: tabID, to: .afterGroup(old))
        }
        // Registered only after the move: normalize() would drop it while still empty.
        let group = TabGroup(name: name, color: color ?? nextColor())
        groups[group.id] = group
        if let i = index(of: tabID) { tabs[i].groupID = group.id }
        normalize()
        return group
    }

    public mutating func updateGroup(_ id: UUID, _ change: (inout TabGroup) -> Void) {
        guard var g = groups[id] else { return }
        change(&g)
        groups[id] = g
        if g.isCollapsed { moveSelectionOutOfCollapsed() }
    }

    public mutating func setCollapsed(_ id: UUID, _ collapsed: Bool) {
        updateGroup(id) { $0.isCollapsed = collapsed }
    }

    public mutating func toggleCollapsed(_ id: UUID) {
        guard let g = groups[id] else { return }
        setCollapsed(id, !g.isCollapsed)
    }

    /// Dissolves a group; its tabs stay where they are, ungrouped.
    public mutating func ungroup(_ id: UUID) {
        for i in tabs.indices where tabs[i].groupID == id { tabs[i].groupID = nil }
        groups[id] = nil
    }

    /// Moves a tab out of its group to just after the group.
    public mutating func removeFromGroup(tab id: UUID) {
        guard let g = tab(id)?.groupID else { return }
        move(tab: id, to: .afterGroup(g))
    }

    /// Closes every tab in the group; returns the closed tabs.
    public mutating func closeGroup(_ id: UUID) -> [TerminalTab] {
        let members = tabs(in: id)
        members.forEach { removeTab($0.id) }
        groups[id] = nil
        return members
    }

    /// Removes a whole group (for moving it to another window).
    public mutating func extractGroup(_ id: UUID) -> (TabGroup, [TerminalTab])? {
        guard let g = groups[id] else { return nil }
        let members = tabs(in: id)
        let wasActive = members.contains { $0.id == activeTabID }
        tabs.removeAll { $0.groupID == id }
        groups[id] = nil
        if wasActive { activeTabID = visibleTabs.first?.id ?? tabs.first?.id }
        normalize()
        return (g, members)
    }

    /// Inserts a whole group. A target inside another group snaps to that group's start.
    public mutating func insertGroup(_ group: TabGroup, tabs members: [TerminalTab], at target: DropTarget, select: Bool = false) {
        guard !members.isEmpty else { return }
        groups[group.id] = group
        let index = groupInsertionIndex(for: target)
        let project = projectAt(target) ?? members[0].projectID
        let placed = members.map { var t = $0; t.groupID = group.id; t.projectID = project; return t }
        tabs.insert(contentsOf: placed, at: index)
        if select || activeTabID == nil { self.select(placed[0].id) }
        normalize()
    }

    /// Moves a whole group within this window.
    public mutating func moveGroup(_ id: UUID, to target: DropTarget) {
        switch target {
        case .intoGroup(id), .beforeGroup(id), .afterGroup(id): return
        case .beforeTab(let t), .afterTab(let t):
            if tab(t)?.groupID == id { return }
        default: break
        }
        let active = activeTabID
        guard let (g, members) = extractGroup(id) else { return }
        insertGroup(g, tabs: members, at: target)
        if let active, tab(active) != nil { activeTabID = active }
        normalize()
    }

    private func groupInsertionIndex(for target: DropTarget) -> Int {
        var raw: Int
        switch target {
        case .beforeTab(let t): raw = index(of: t) ?? tabs.endIndex
        case .afterTab(let t): raw = index(of: t).map { $0 + 1 } ?? tabs.endIndex
        case .beforeGroup(let g), .intoGroup(let g):
            raw = tabs.firstIndex { $0.groupID == g } ?? tabs.endIndex
        case .afterGroup(let g):
            raw = tabs.lastIndex { $0.groupID == g }.map { $0 + 1 } ?? tabs.endIndex
        case .end: raw = tabs.endIndex
        case .intoProject(let p): raw = tabs.lastIndex { $0.projectID == p }.map { $0 + 1 } ?? tabs.endIndex
        }
        // Never split another group: snap back to its first tab.
        if raw > 0, raw < tabs.endIndex, let g = tabs[raw].groupID, tabs[raw - 1].groupID == g {
            raw = tabs.firstIndex { $0.groupID == g }!
        }
        return raw
    }

    // MARK: - Projects

    /// The project a group's tabs belong to.
    public func project(ofGroup id: UUID) -> UUID? { tabs.first { $0.groupID == id }?.projectID }

    /// The project a drop target puts things in; nil for `.end` (they keep theirs) or
    /// when the target is gone. `.intoProject(nil)` gives `.some(nil)`.
    private func projectAt(_ target: DropTarget) -> UUID?? {
        switch target {
        case .beforeTab(let t), .afterTab(let t): return tab(t).map { $0.projectID }
        case .intoGroup(let g), .beforeGroup(let g), .afterGroup(let g):
            return tabs.first { $0.groupID == g }.map { $0.projectID }
        case .intoProject(let p): return .some(p)
        case .end: return nil
        }
    }

    /// Tabs (in strip order) of a project; nil: those in no project.
    public func tabs(inProject id: UUID?) -> [TerminalTab] { tabs.filter { $0.projectID == id } }

    /// Strip items (chips and tabs) of one project, in order.
    public func stripItems(inProject id: UUID?) -> [StripItem] {
        stripItems.filter { item in
            switch item {
            case .chip(let g, _): project(ofGroup: g.id) == id
            case .tab(let t): t.projectID == id && (t.routineID == nil || t.groupID != nil)
            }
        }
    }

    /// The runs of routines in a project (nil: in none), as they came: listed under its Scheduled, not
    /// with your sessions. One you put in a group stays in the group.
    public func routineRuns(inProject id: UUID?) -> [TerminalTab] {
        tabs.filter { $0.routineID != nil && $0.groupID == nil && $0.projectID == id }
    }

    /// Takes tabs out of a project that's gone (they stay where they are, in no project).
    public mutating func removeProject(_ id: UUID) {
        for i in tabs.indices where tabs[i].projectID == id { tabs[i].projectID = nil }
    }

    /// Assigns projects wholesale (migration): `pick` gives each tab's project; a group
    /// goes to the project most of its tabs got.
    public mutating func assignProjects(_ pick: (TerminalTab) -> UUID?) {
        for i in tabs.indices { tabs[i].projectID = pick(tabs[i]) }
        for g in groups.keys {
            let votes = tabs.filter { $0.groupID == g }.compactMap(\.projectID)
            let winner = Dictionary(grouping: votes, by: { $0 }).max { $0.value.count < $1.value.count }?.key
            for i in tabs.indices where tabs[i].groupID == g { tabs[i].projectID = winner }
        }
    }

    /// First unused color in this window, else cycles.
    public func nextColor() -> GroupColor {
        let used = Set(groups.values.map(\.color))
        let palette: [GroupColor] = [.blue, .red, .yellow, .green, .pink, .purple, .cyan, .orange, .grey] + GroupColor.deep
        return palette.first { !used.contains($0) } ?? palette[groups.count % palette.count]
    }

    // MARK: - Invariants

    private func isHidden(_ t: TerminalTab) -> Bool {
        t.groupID.flatMap { groups[$0]?.isCollapsed } == true || isFolded(t)
    }

    private mutating func moveSelectionOutOfCollapsed() {
        guard let active = activeTab, isHidden(active), let i = index(of: active.id) else { return }
        let visible = tabs.indices.filter { !isHidden(tabs[$0]) }
        if let right = visible.first(where: { $0 > i }) { activeTabID = tabs[right].id }
        else if let left = visible.last { activeTabID = tabs[left].id }
        // No visible tab at all: keep the hidden one active so content stays on screen.
    }

    /// Repairs anything a raw edit may have broken. Cheap; called after every mutation.
    private mutating func normalize() {
        // Drop references to missing groups.
        for i in tabs.indices where tabs[i].groupID.map({ groups[$0] == nil }) == true {
            tabs[i].groupID = nil
        }
        putLinkedTogether()
        // Enforce contiguity by pulling stragglers up to their group's first run.
        var result: [TerminalTab] = []
        var placed = Set<UUID>()
        for t in tabs where !placed.contains(t.id) {
            if let g = t.groupID {
                if result.contains(where: { $0.groupID == g }) { continue } // handled with first run
                for m in tabs where m.groupID == g { result.append(m); placed.insert(m.id) }
            } else {
                result.append(t); placed.insert(t.id)
            }
        }
        tabs = result
        // A group's tabs share its first tab's project.
        var groupProject: [UUID: UUID?] = [:]
        for i in tabs.indices {
            guard let g = tabs[i].groupID else { continue }
            if let p = groupProject[g] { tabs[i].projectID = p } else { groupProject[g] = tabs[i].projectID }
        }
        // Drop empty groups.
        let used = Set(tabs.compactMap(\.groupID))
        groups = groups.filter { used.contains($0.key) }
        // Active tab must exist.
        if activeTabID.map({ tab($0) == nil }) ?? true { activeTabID = visibleTabs.first?.id ?? tabs.first?.id }
    }

    /// Puts each helper after the chat it helps, in its group and project; one whose chat is gone is on its own.
    private mutating func putLinkedTogether() {
        guard tabs.contains(where: { $0.helps != nil || $0.foldsHelpers != nil }) else { return }
        let leads = Set(tabs.filter { $0.helps == nil && Self.canLink($0) }.map(\.id))
        for i in tabs.indices where tabs[i].helps.map({ !leads.contains($0) || !Self.canLink(tabs[i]) }) == true { tabs[i].helps = nil }
        let helping = Dictionary(grouping: tabs.filter { $0.helps != nil }) { $0.helps! }
        tabs = tabs.filter { $0.helps == nil }.flatMap { lead -> [TerminalTab] in
            var lead = lead
            guard let under = helping[lead.id] else { lead.foldsHelpers = nil; return [lead] }
            return [lead] + under.map { var t = $0; t.groupID = lead.groupID; t.projectID = lead.projectID; t.foldsHelpers = nil; return t }
        }
    }

    /// Human-readable invariant violations; empty when healthy. Used by tests.
    public func violations() -> [String] {
        var out: [String] = []
        var closed = Set<UUID>()
        var current: UUID?
        for t in tabs {
            if t.groupID != current {
                if let c = current { closed.insert(c) }
                if let g = t.groupID, closed.contains(g) { out.append("group \(g) not contiguous") }
                current = t.groupID
            }
            if let g = t.groupID, groups[g] == nil { out.append("tab \(t.id) references missing group") }
        }
        for g in groups.keys where Set(tabs.filter { $0.groupID == g }.map(\.projectID)).count > 1 {
            out.append("group \(g) spans projects")
        }
        for g in groups.keys where !tabs.contains(where: { $0.groupID == g }) {
            out.append("group \(g) is empty")
        }
        for (i, t) in tabs.enumerated() {
            guard let id = t.helps else { continue }
            guard let lead = tab(id) else { out.append("tab \(t.id) helps a missing one"); continue }
            if lead.helps != nil { out.append("tab \(t.id) helps a helper") }
            if lead.groupID != t.groupID || lead.projectID != t.projectID { out.append("tab \(t.id) is apart from the one it helps") }
            if i == 0 || (tabs[i - 1].id != id && tabs[i - 1].helps != id) { out.append("tab \(t.id) isn't under the one it helps") }
        }
        if tabs.isEmpty != (activeTabID == nil) { out.append("activeTabID inconsistent with emptiness") }
        if let a = activeTabID, tab(a) == nil { out.append("activeTabID points at missing tab") }
        if Set(tabs.map(\.id)).count != tabs.count { out.append("duplicate tab ids") }
        out += tabs.flatMap { $0.paneViolations() }
        return out
    }
}
