import Foundation

/// A numbered option in an AI's dialog, read off its screen: a question's answers ("❯ 1. Red"), a permission
/// prompt's "1. Yes", a picker's rows.
public struct DialogOption: Equatable, Sendable {
    public let number: Int
    public let label: String
    /// The AI's mark (Claude's ❯) is on it.
    public let selected: Bool
    /// What it means, where the row says so beside it ("1. Allow      Run the tool and continue").
    public var detail: String?
    /// It takes your own words: the last answer to a question ChatGPT asks while it works ("Other").
    public var takesWords = false

    public init(number: Int, label: String, selected: Bool, detail: String? = nil) {
        self.number = number
        self.label = label
        self.selected = selected
        self.detail = detail
    }

    /// ⏎ once there. Not for the free-text answer, which wants your words first.
    public var submits: Bool {
        let l = label.lowercased()
        return !takesWords && !l.hasPrefix("type something") && !l.hasPrefix("type another") && !l.hasPrefix("enter a custom value")
    }

    /// The option each row belongs to: its own row, and the indented lines under it (an
    /// option's description). Only the options lined up with the selected one count, so a
    /// numbered list in Claude's text above the box never does.
    ///
    /// Another AI's rows are read as `AIScreen.plain` gives them, its mark as Claude's. Its descriptions sit
    /// beside the option, and its labels end in the key that picks it ("Yes, proceed (y)"), left out here.
    public static func parse(_ rows: [String], by ai: AIProvider = .claude) -> [DialogOption?] {
        let rows = ai == .claude ? rows : rows.map { AIScreen.plain($0, by: ai) }
        var found: [(option: DialogOption, column: Int, label: Int)?] = rows.map { row in
            guard let m = row.firstMatch(of: /^(\s*)(❯\s*)?(\d+)\.(\s+)(.*)$/), let number = Int(m.3) else { return nil }
            let column = m.1.count + (m.2?.count ?? 0)
            var label = m.5.trimmingCharacters(in: .whitespaces), detail: String?
            if ai != .claude {
                if let gap = label.range(of: "  ") {
                    detail = label[gap.upperBound...].trimmingCharacters(in: .whitespaces)
                    label = String(label[..<gap.lowerBound])
                }
                label = unkeyed(label)
            }
            return (DialogOption(number: number, label: label, selected: m.2 != nil, detail: detail), column, column + m.3.count + 1 + m.4.count)
        }
        guard let on = found.firstIndex(where: { $0?.option.selected == true }), let column = found[on]?.column else {
            return rows.map { _ in nil }
        }
        // A list over them that happens to line up (a plan's own steps) isn't one of theirs: they start at the last 1.
        if let one = found[...on].lastIndex(where: { $0?.option.number == 1 && $0?.column == column }) { for i in 0..<one { found[i] = nil } }
        if ai == .openai {
            joinWrappedLabels(rows, &found, column)
            if rows.contains(where: AIScreen.canSkip), let last = found.lastIndex(where: { $0?.column == column }) {
                // Too many to show at once: "option 2/3" says how many there are.
                let all = rows.lazy.compactMap { $0.firstMatch(of: /option \d+\/(\d+)/).flatMap { Int($0.1) } }.first
                if all == nil || all == found[last]?.option.number { found[last]?.option.takesWords = true }
            }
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

    /// Codex wraps a long label under itself, where another AI puts a description: it's one label.
    private static func joinWrappedLabels(_ rows: [String], _ found: inout [(option: DialogOption, column: Int, label: Int)?], _ column: Int) {
        for i in rows.indices {
            guard let hit = found[i], hit.column == column else { continue }
            if let detail = hit.option.detail {
                joinColumns(rows, &found, i, detail: detail)
                continue
            }
            var label = hit.option.label, next = i + 1
            while next < rows.count, found[next] == nil, rows[next].prefix(while: { $0 == " " }).count == hit.label, !rows[next].isEmpty {
                label += " " + rows[next].trimmingCharacters(in: .whitespaces)
                next += 1
            }
            if next > i + 1 {
                found[i]?.option = DialogOption(number: hit.option.number, label: unkeyed(label), selected: hit.option.selected)
            }
        }
    }

    /// With what it means beside it, both wrap, each in its own column.
    private static func joinColumns(_ rows: [String], _ found: inout [(option: DialogOption, column: Int, label: Int)?], _ i: Int, detail: String) {
        guard let hit = found[i], let at = rows[i].range(of: "  " + detail).map({ rows[i].distance(from: rows[i].startIndex, to: $0.lowerBound) + 2 }) else { return }
        var label = [hit.option.label], means = [detail], next = i + 1
        while next < rows.count, found[next] == nil, !rows[next].isEmpty, rows[next].prefix(while: { $0 == " " }).count >= hit.label {
            let left = rows[next].prefix(at).trimmingCharacters(in: .whitespaces), right = rows[next].dropFirst(at).trimmingCharacters(in: .whitespaces)
            if !left.isEmpty { label.append(left) }
            if !right.isEmpty { means.append(right) }
            next += 1
        }
        found[i]?.option = DialogOption(number: hit.option.number, label: unkeyed(label.joined(separator: " ")), selected: hit.option.selected,
                                        detail: means.joined(separator: " "))
    }

    /// "Yes, proceed (y)" → "Yes, proceed". What it runs for it ("Update now (runs `npm …`)") goes too.
    private static func unkeyed(_ label: String) -> String {
        label.replacing(/\s+\((?:[a-z]|esc|enter|runs `[^`]*`)\)$/, with: "")
    }
}
