import Foundation
@testable import ShannonCore

/// A window drawn in a line, to say what a test starts from and what it should end with: `a G(b c) d` is a chat, a
/// group G of two, and a chat. A folded group is `G-(b c)`.
struct Drawing {
    var window: WindowLayout
    private var ids: [String: UUID] = [:]

    init(_ drawing: String) {
        var tabs: [TerminalTab] = [], groups: [TabGroup] = []
        for piece in drawing.matches(of: /(?:(\w)(-?)\(([^)]*)\))|(\w)/) {
            var group: TabGroup?
            if let name = piece.1 {
                var made = TabGroup(name: String(name), color: .blue)
                made.isCollapsed = piece.2 == "-"
                groups.append(made)
                ids[made.name] = made.id
                group = made
            }
            for name in (piece.3 ?? piece.4 ?? "").split(separator: " ") {
                var tab = TerminalTab(autoTitle: String(name))
                tab.groupID = group?.id
                ids[tab.autoTitle] = tab.id
                tabs.append(tab)
            }
        }
        window = WindowLayout(tabs: tabs, groups: groups)
    }

    /// A chat's id, or a group's: they're told apart by their letter, small or capital.
    subscript(name: String) -> UUID { ids[name]! }
    func thing(_ name: String) -> Movable { name == name.uppercased() ? .group(self[name]) : .tab(self[name]) }

    /// "after b", "before G", "in G", "end".
    func spot(_ words: String) -> DropSpot {
        let words = words.split(separator: " ").map(String.init)
        guard words.count == 2 else { return .atEnd }
        if words[0] == "in" { return .inGroup(self[words[1]]) }
        let side: DropSpot.Side = words[0] == "after" ? .after : .before
        switch thing(words[1]) {
        case .tab(let id): return .beside(id, side)
        case .group(let id): return .besideGroup(id, side)
        }
    }
}

extension WindowLayout {
    var drawing: String {
        var pieces: [String] = [], drawn = Set<UUID>()
        for tab in tabs {
            guard let group = tab.groupID.flatMap(group) else { pieces.append(tab.displayTitle); continue }
            guard drawn.insert(group.id).inserted else { continue }
            pieces.append(group.name + (group.isCollapsed ? "-" : "") + "(" + tabs(in: group.id).map(\.displayTitle).joined(separator: " ") + ")")
        }
        return pieces.joined(separator: " ")
    }

    var front: String? { activeTab?.displayTitle }

    /// What's wrong with it; nothing, whatever was done to it.
    var faults: [String] {
        var faults: [String] = []
        func must(_ holds: Bool, _ what: String) { if !holds { faults.append(what) } }
        must(Set(tabs.map(\.id)).count == tabs.count, "a chat is there twice")
        must(activeTab != nil || tabs.isEmpty, "on no chat")
        must(activeTab?.groupID.flatMap(group)?.isCollapsed != true || tabs.allSatisfy { $0.groupID.flatMap(group)?.isCollapsed == true },
             "on a chat that's folded away, with others showing")
        must(Set(tabs.compactMap(\.groupID)) == Set(groups.map(\.id)), "a group without chats, or a chat of no known group")
        for group in groups {
            let places = tabs.indices.filter { tabs[$0].groupID == group.id }
            must(places.last.map { $0 - places[0] + 1 } == places.count, "\(group.name) is in pieces")
            must(Set(places.map { tabs[$0].projectID }).count == 1, "\(group.name) is in two projects")
        }
        for (place, tab) in tabs.enumerated() {
            guard let id = tab.helps else { continue }
            guard let lead = self.tab(id) else { must(false, "\(tab.displayTitle) helps no one"); continue }
            must(lead.helps == nil, "\(tab.displayTitle) helps a helper")
            must(lead.groupID == tab.groupID && lead.projectID == tab.projectID, "\(tab.displayTitle) is apart from the one it helps")
            must(place > 0 && (tabs[place - 1].id == id || tabs[place - 1].helps == id), "\(tab.displayTitle) isn't under the one it helps")
        }
        return faults + tabs.flatMap { $0.paneViolations() }
    }
}
