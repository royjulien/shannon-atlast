import Foundation

/// A numbered option in one of Claude Code's dialogs, read off its screen: a question's
/// answers ("❯ 1. Red"), a permission prompt's "1. Yes", a picker's rows.
public struct DialogOption: Equatable, Sendable {
    public let number: Int
    public let label: String
    /// Claude's ❯ is on it.
    public let selected: Bool

    public init(number: Int, label: String, selected: Bool) {
        self.number = number
        self.label = label
        self.selected = selected
    }

    /// ⏎ once there. Not for the free-text answer, which wants your words first.
    public var submits: Bool {
        !label.lowercased().hasPrefix("type something")
    }

    /// The option each row belongs to: its own row, and the indented lines under it (an
    /// option's description). Only the options lined up with the selected one count, so a
    /// numbered list in Claude's text above the box never does.
    public static func parse(_ rows: [String]) -> [DialogOption?] {
        let found: [(option: DialogOption, column: Int)?] = rows.map { row in
            guard let m = row.firstMatch(of: /^(\s*)(❯\s*)?(\d+)\.\s+(.*)$/), let number = Int(m.3) else { return nil }
            let column = m.1.count + (m.2?.count ?? 0)
            return (DialogOption(number: number, label: m.4.trimmingCharacters(in: .whitespaces), selected: m.2 != nil), column)
        }
        guard let column = found.compactMap({ $0 }).first(where: { $0.option.selected })?.column else {
            return rows.map { _ in nil }
        }
        var out: [DialogOption?] = []
        var last: DialogOption?
        for (row, hit) in zip(rows, found) {
            if let hit, hit.column == column {
                last = hit.option
                out.append(hit.option)
            } else if let option = last, hit == nil,
                      row.prefix(while: { $0 == " " }).count > column, !row.trimmingCharacters(in: .whitespaces).isEmpty {
                out.append(option) // its description
            } else {
                last = nil
                out.append(nil)
            }
        }
        return out
    }
}
