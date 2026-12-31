import Foundation

/// The chats of a window, as the runs they're drawn in: a group with its chats, or one chat by itself.
///
/// Since a group *is* its run, its chats can't be apart from each other, nor can it be empty or hold chats of two
/// projects. `tabs` is the same thing laid flat, for reading; each chat in it says which group and project it's in.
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
        runs = made
        tabs = made.flatMap(\.tabs) // `didSet` doesn't run in an initializer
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

    // MARK: Changing

    mutating func edit(tab id: UUID, _ change: (inout TerminalTab) -> Void) {
        guard let run = run(ofTab: id), let i = runs[run].tabs.firstIndex(where: { $0.id == id }) else { return }
        var tab = runs[run].tabs[i]
        change(&tab)
        // What it's in changes by moving it.
        tab.groupID = runs[run].group?.id
        tab.projectID = runs[run].tabs[i].projectID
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
    }

    mutating func remove(tabs gone: Set<UUID>) {
        runs = runs.compactMap { run in
            var run = run
            run.tabs.removeAll { gone.contains($0.id) }
            return run.tabs.isEmpty ? nil : run
        }
    }

    /// One place over, among the chats it's with. False at the edge of its group, or beside one.
    mutating func nudge(tab id: UUID, by step: Int) -> Bool {
        guard abs(step) == 1, let run = run(ofTab: id) else { return false }
        if runs[run].group != nil {
            guard let from = runs[run].tabs.firstIndex(where: { $0.id == id }), runs[run].tabs.indices.contains(from + step) else { return false }
            runs[run].tabs.swapAt(from, from + step)
        } else {
            guard runs.indices.contains(run + step), runs[run + step].group == nil else { return false }
            runs.swapAt(run, run + step)
        }
        return true
    }

    /// Puts a chat in a new group, where it stands; out of another group, right after that one.
    mutating func wrap(tab id: UUID, in group: TabGroup) {
        guard let from = run(ofTab: id), var tab = runs[from].tabs.first(where: { $0.id == id }) else { return }
        tab.groupID = group.id
        runs.insert(Run(group: group, tabs: [tab]), at: from + 1)
        runs[from].tabs.removeAll { $0.id == id }
        if runs[from].tabs.isEmpty { runs.remove(at: from) }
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

    /// Puts a chat somewhere; one that's in the strip already moves there. A spot that names something gone is the end.
    mutating func put(_ tab: TerminalTab, at spot: DropSpot) {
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
        runs = next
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
