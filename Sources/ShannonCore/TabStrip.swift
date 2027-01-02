import Foundation

/// The chats of a window, as the runs they're drawn in: a group with its chats, or one chat by itself.
///
/// Since a group *is* its run, its chats can't be apart from each other, nor can it be empty or hold chats of two
/// projects. `tabs` is the same thing laid flat, for reading; each chat in it says which group and project it's in.
///
/// Linked chats stand together too: one that helps another (`helps`) comes right after it and its other helpers, in the
/// same group and project, and has no helpers of its own. Every change ends with `gather`, which sees to that.
struct TabStrip: Hashable, Sendable {
    struct Run: Hashable, Sendable {
        /// Nil for a chat by itself, and then `tabs` has that one.
        var group: TabGroup?
        var tabs: [TerminalTab]

        var project: UUID? { tabs.first?.projectID }
        var isFolded: Bool { group?.isCollapsed == true }
    }

    private(set) var runs: [Run] = [] {
        didSet { tabs = runs.flatMap(\.tabs) }
    }
    private(set) var tabs: [TerminalTab] = []

    /// From a saved list, in which a group's chats may be apart, name a group that's gone, or come twice.
    init(_ saved: [TerminalTab] = [], groups: [TabGroup] = []) {
        var made: [Run] = [], runOfGroup: [UUID: Int] = [:], known = Set<UUID>()
        for var tab in saved where known.insert(tab.id).inserted {
            let group = groups.first { $0.id == tab.groupID }
            if let group, let run = runOfGroup[group.id] {
                tab.projectID = made[run].project
                made[run].tabs.append(tab)
                continue
            }
            if let group { runOfGroup[group.id] = made.count }
            tab.groupID = group?.id
            made.append(Run(group: group, tabs: [tab]))
        }
        runs = Self.gathered(made)
        tabs = runs.flatMap(\.tabs) // `didSet` doesn't run in an initializer
    }

    // MARK: Finding

    func run(ofTab id: UUID) -> Int? { runs.firstIndex { $0.tabs.contains { $0.id == id } } }
    func run(ofGroup id: UUID) -> Int? { runs.firstIndex { $0.group?.id == id } }

    /// The chats that show, with their place among all of them: not those of a folded group.
    var showing: [(at: Int, id: UUID)] {
        var at = 0, out: [(at: Int, id: UUID)] = []
        for run in runs {
            if !run.isFolded { out += run.tabs.enumerated().map { (at + $0.offset, $0.element.id) } }
            at += run.tabs.count
        }
        return out
    }

    func tab(_ id: UUID) -> TerminalTab? { tabs.first { $0.id == id } }

    func helpers(of id: UUID) -> [TerminalTab] { tabs.filter { $0.helps == id } }

    /// A chat and those it's linked with, the one they help first; only itself when it's on its own.
    func thread(of id: UUID) -> [TerminalTab] {
        guard let one = tab(id) else { return [] }
        let lead = one.helps.flatMap(tab) ?? one
        return [lead] + helpers(of: lead.id)
    }

    // MARK: Linked chats

    /// Not a routine's run, which is listed under Scheduled, nor a chat in the cloud, which can't be reached from here.
    static func canLink(_ tab: TerminalTab) -> Bool { tab.routineID == nil && !tab.panes.contains { $0.cloud != nil } }

    /// Each helper after the chat it helps, in its group and project; one whose chat is gone is on its own.
    private static func gathered(_ runs: [Run]) -> [Run] {
        let all = runs.flatMap(\.tabs)
        guard all.contains(where: { $0.helps != nil || $0.foldsHelpers != nil }) else { return runs }
        let leads = Set(all.filter { $0.helps == nil && canLink($0) }.map(\.id))
        func lead(of tab: TerminalTab) -> UUID? { tab.helps.flatMap { leads.contains($0) && canLink(tab) ? $0 : nil } }
        let helping = Dictionary(grouping: all.filter { lead(of: $0) != nil }) { $0.helps! }

        /// A chat on its own or a lead, with what's under it.
        func thread(from tab: TerminalTab) -> [TerminalTab] {
            var first = tab
            first.helps = nil
            guard let under = helping[tab.id] else { first.foldsHelpers = nil; return [first] }
            return [first] + under.map { helper in
                var helper = helper
                (helper.groupID, helper.projectID, helper.foldsHelpers) = (tab.groupID, tab.projectID, nil)
                return helper
            }
        }
        return runs.flatMap { run -> [Run] in
            let chats = run.tabs.filter { lead(of: $0) == nil }.flatMap(thread)
            if chats.isEmpty { return [] }
            return run.group == nil ? chats.map { Run(group: nil, tabs: [$0]) } : [Run(group: run.group, tabs: chats)]
        }
    }

    private mutating func gather() { runs = Self.gathered(runs) }

    /// Puts a chat under another one, with those that helped it. Under a helper: under the chat that one helps.
    mutating func link(_ id: UUID, to other: UUID) -> Bool {
        let there = thread(of: other), coming = tab(id).map { [$0] + helpers(of: id) } ?? []
        guard let lead = there.first, let last = there.last, let one = coming.first, !there.contains(where: { $0.id == id }),
              Self.canLink(one), Self.canLink(lead) else { return false }
        for helper in coming.reversed() {
            var helper = helper
            helper.helps = lead.id
            place(helper, at: .beside(last.id, .after))
        }
        gather()
        return true
    }

    /// Takes a chat out of its thread; the one the others help leaves them all on their own.
    mutating func unlink(_ id: UUID) {
        editEach { if $0.id == id || $0.helps == id { $0.helps = nil } }
        gather()
    }

    /// Folds the chats that help one away under it.
    mutating func fold(helpersOf id: UUID, _ folded: Bool) {
        editEach { if $0.id == id { $0.foldsHelpers = folded ? true : nil } }
        gather()
    }

    private mutating func editEach(_ change: (inout TerminalTab) -> Void) {
        var next = runs
        for run in next.indices { for i in next[run].tabs.indices { change(&next[run].tabs[i]) } }
        runs = next
    }

    // MARK: Changing

    mutating func edit(tab id: UUID, _ change: (inout TerminalTab) -> Void) {
        guard let run = run(ofTab: id), let i = runs[run].tabs.firstIndex(where: { $0.id == id }) else { return }
        var tab = runs[run].tabs[i]
        change(&tab)
        // What it's in changes by moving it.
        tab.groupID = runs[run].group?.id
        (tab.projectID, tab.helps) = (runs[run].tabs[i].projectID, runs[run].tabs[i].helps)
        runs[run].tabs[i] = tab
    }

    mutating func edit(group id: UUID, _ change: (inout TabGroup) -> Void) {
        guard let run = run(ofGroup: id) else { return }
        runs[run].group.mutate(change)
    }

    /// A run at a time, whole: `project` is the one its chats go to.
    mutating func reassign(_ project: (Run) -> UUID?) {
        runs = runs.map { run in
            var run = run
            let into = project(run)
            for i in run.tabs.indices { run.tabs[i].projectID = into }
            return run
        }
        gather()
    }

    mutating func remove(tabs gone: Set<UUID>) {
        runs = runs.compactMap { run in
            var run = run
            run.tabs.removeAll { gone.contains($0.id) }
            return run.tabs.isEmpty ? nil : run
        }
        gather()
    }

    /// One place over, among the chats it's with. False at the edge of its group, or beside one. Linked chats go
    /// together, past others that do; a helper stays among its lead's. Past a chat of another project, it stays in its own.
    mutating func nudge(tab id: UUID, by step: Int) -> Bool {
        guard abs(step) == 1, let tab = tab(id) else { return false }
        let moving = tab.helps == nil ? thread(of: id) : [tab]
        guard let edge = (step > 0 ? moving.last : moving.first)?.id, let at = tabs.firstIndex(where: { $0.id == edge }),
              tabs.indices.contains(at + step) else { return false }
        let next = tabs[at + step]
        guard next.groupID == tab.groupID, next.id != tab.helps, tab.helps == nil || next.helps == tab.helps else { return false }
        // The first of the thread there, or its last: this one goes on the far side of it.
        let there = tab.helps == nil ? thread(of: next.id) : [next]
        guard let far = (step > 0 ? there.last : there.first)?.id else { return false }
        for one in step > 0 ? moving.reversed() : moving { place(one, at: .beside(far, step > 0 ? .after : .before)) }
        editEach { one in if let was = moving.first(where: { $0.id == one.id }) { one.projectID = was.projectID } }
        gather()
        return true
    }

    /// Puts a chat in a new group, where it stands; out of another group, right after that one. Linked chats all go.
    mutating func wrap(tab id: UUID, in group: TabGroup) {
        let members = thread(of: id).map { tab in
            var tab = tab
            tab.groupID = group.id
            return tab
        }
        guard let first = members.first, let from = run(ofTab: first.id) else { return }
        var next = runs
        next.insert(Run(group: group, tabs: members), at: from + 1)
        let gone = Set(members.map(\.id))
        for i in next.indices where i != from + 1 { next[i].tabs.removeAll { gone.contains($0.id) } }
        runs = next.filter { !$0.tabs.isEmpty }
    }

    /// Lets a group's chats go, each where it stands.
    mutating func unwrap(group id: UUID) {
        guard let run = run(ofGroup: id) else { return }
        let freed = runs[run].tabs.map { tab in
            var tab = tab
            tab.groupID = nil
            return Run(group: nil, tabs: [tab])
        }
        runs.replaceSubrange(run...run, with: freed)
    }

    /// Puts a chat somewhere, with those that help it; one that's in the strip already moves there. A helper stays linked
    /// only among its lead's others: anywhere else, it's a chat on its own again. In a spot that names one of its own
    /// helpers it stays.
    mutating func move(_ id: UUID, to spot: DropSpot) {
        guard var tab = tab(id) else { return }
        let with = helpers(of: id)
        var beside: UUID?, isAfter = false
        if case .beside(let other, let side) = spot { (beside, isAfter) = (other, side == .after) }
        guard !with.contains(where: { $0.id == beside }) else { return }
        if let lead = tab.helps {
            let isAmongThem = (beside == lead && isAfter) || beside.flatMap { self.tab($0) }?.helps == lead
            if !isAmongThem { tab.helps = nil }
        }
        put(tab, with: with, at: spot)
    }

    /// The same for one that comes from elsewhere.
    mutating func put(_ tab: TerminalTab, with helpers: [TerminalTab] = [], at spot: DropSpot) {
        place(tab, at: spot)
        for helper in helpers.reversed() { place(helper, at: .beside(tab.id, .after)) }
        gather()
    }

    /// Only this chat, and nothing said of who it's linked with. A spot that names something gone is the end.
    private mutating func place(_ tab: TerminalTab, at spot: DropSpot) {
        var next = runs, tab = tab
        // Its old run stays until the end, even empty, so a spot beside it still means something.
        for i in next.indices { next[i].tabs.removeAll { $0.id == tab.id } }
        defer { runs = next.filter { !$0.tabs.isEmpty } }

        func alone(at index: Int, project: UUID?) {
            tab.groupID = nil
            tab.projectID = project
            next.insert(Run(group: nil, tabs: [tab]), at: index)
        }
        func join(_ run: Int, at index: Int) {
            tab.groupID = next[run].group?.id
            tab.projectID = next[run].tabs.isEmpty ? tab.projectID : next[run].project
            next[run].tabs.insert(tab, at: index)
        }

        switch spot {
        case .beside(let other, let side):
            guard let run = next.firstIndex(where: { $0.tabs.contains { $0.id == other } }),
                  let i = next[run].tabs.firstIndex(where: { $0.id == other }) else { break }
            if next[run].group == nil { alone(at: run + side.offset, project: next[run].project) } else { join(run, at: i + side.offset) }
            return
        case .inGroup(let id):
            guard let run = next.firstIndex(where: { $0.group?.id == id }) else { break }
            return join(run, at: next[run].tabs.count)
        case .besideGroup(let id, let side):
            guard let run = next.firstIndex(where: { $0.group?.id == id }) else { break }
            return alone(at: run + side.offset, project: next[run].tabs.isEmpty ? tab.projectID : next[run].project)
        case .inProject(let id):
            return alone(at: Self.end(ofProject: id, in: next), project: id)
        case .atEnd:
            break
        }
        alone(at: next.count, project: tab.projectID)
    }

    /// Puts a whole group somewhere, or moves it there. Never inside another group: before that one instead, or
    /// after it when the spot is its very end.
    mutating func put(_ group: TabGroup, with members: [TerminalTab], at spot: DropSpot) {
        guard !members.isEmpty else { return }
        var next = runs.filter { $0.group?.id != group.id }
        var index = next.count, project = members[0].projectID
        switch spot {
        case .beside(let other, let side):
            guard let run = next.firstIndex(where: { $0.tabs.contains { $0.id == other } }) else { break }
            let pastIt = side == .after && next[run].tabs.last?.id == other
            (index, project) = (pastIt ? run + 1 : run, next[run].project)
        case .inGroup(let id), .besideGroup(let id, .before):
            guard let run = next.firstIndex(where: { $0.group?.id == id }) else { break }
            (index, project) = (run, next[run].project)
        case .besideGroup(let id, .after):
            guard let run = next.firstIndex(where: { $0.group?.id == id }) else { break }
            (index, project) = (run + 1, next[run].project)
        case .inProject(let id):
            (index, project) = (Self.end(ofProject: id, in: next), id)
        case .atEnd:
            break
        }
        let placed = members.map { tab in
            var tab = tab
            tab.groupID = group.id
            tab.projectID = project
            return tab
        }
        next.insert(Run(group: group, tabs: placed), at: index)
        runs = Self.gathered(next)
    }

    /// Right after a project's last chat; the end when it has none.
    private static func end(ofProject id: UUID?, in runs: [Run]) -> Int {
        (runs.lastIndex { !$0.tabs.isEmpty && $0.project == id } ?? runs.count - 1) + 1
    }

    static func == (a: Self, b: Self) -> Bool { a.runs == b.runs }
    func hash(into hasher: inout Hasher) { hasher.combine(runs) }
}

private extension Optional {
    mutating func mutate(_ change: (inout Wrapped) -> Void) {
        guard var value = self else { return }
        change(&value)
        self = value
    }
}
