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
    /// One of several you can tick, and whether it is; nil where you pick one.
    public var ticked: Bool?
    /// The letter that picks it, in a menu with no mark to move ("Yes, proceed      y").
    public var key: String?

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
        if ai == .grok, let menu = keyed(rows) { return rows.indices.map { menu.contains($0) ? keyed(rows[$0], number: $0 - menu.lowerBound + 1)?.option : nil } }
        if ai == .antigravity, let plain = unnumbered(rows) { return plain }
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
        if ai == .antigravity {
            joinWrappedLabels(rows, &found, column)
            for i in found.indices where found[i]?.column == column { found[i]?.option.readAntigravity() }
        }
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

    /// "[x] Large", "Write-in...", "Yes, and always allow … (Persist to settings.json)", in plain words.
    private mutating func readAntigravity() {
        var label = label
        if let box = label.firstMatch(of: /^\[([ xX✓✔])\]\s+/) {
            ticked = box.1 != " "
            label = String(label[box.range.upperBound...])
        }
        if label.hasPrefix("Write-in") { takesWords = true }
        label = label.replacing(/\btool '[^'\s]+'/, with: "this tool")
        let lasting = " (Persist to settings.json)"
        if label.hasSuffix(lasting) { label = label.dropLast(lasting.count) + ", from now on" }
        let marked = selected, number = number, words = takesWords, ticked = ticked, detail = detail
        self = DialogOption(number: number, label: label, selected: marked, detail: detail)
        (takesWords, self.ticked) = (words, ticked)
    }

    /// A list without numbers: "> Yes, I trust this folder" over "  No, exit". Counted from its first.
    private static func unnumbered(_ rows: [String]) -> [DialogOption?]? {
        guard let on = rows.lastIndex(where: AIScreen.isMark), !AIScreen.isPicked(rows[on]), rows[on].contains(where: \.isLetter) else { return nil }
        let column = rows[on].prefix { $0 == " " }.count + 2
        func isOne(_ i: Int) -> Bool {
            i == on || (rows.indices.contains(i) && rows[i].prefix { $0 == " " }.count == column && rows[i].count > column && !rows[i].contains("Navigate"))
        }
        var first = on, last = on
        while isOne(first - 1) { first -= 1 }
        while isOne(last + 1) { last += 1 }
        guard last > first else { return nil }
        return rows.indices.map { i in
            (first...last).contains(i) ? DialogOption(number: i - first + 1, label: rows[i].dropFirst(column).trimmingCharacters(in: .whitespaces), selected: i == on) : nil
        }
    }

    /// A question answered by letters, as Grok asks its first one: "Do you trust the contents of this directory?", and
    /// in the middle under it two rows or more, each an answer and, further right, its letter. Nothing is picked
    /// there, and Return says yes. Which rows; nil without one, or with anything but the program's name under it.
    static func keyed(_ rows: [String]) -> Range<Int>? {
        guard let last = rows.lastIndex(where: { keyed($0, number: 0) != nil }), let end = keyed(rows[last], number: 0) else { return nil }
        var first = last, letters = [end.option.key]
        while first > 0, let one = keyed(rows[first - 1], number: 0), one.columns == end.columns, !letters.contains(one.option.key) {
            first -= 1
            letters.append(one.option.key)
        }
        let under = rows[(last + 1)...].filter { !$0.allSatisfy(\.isWhitespace) }
        guard letters.count >= 2, under.count <= 1, !under.contains(where: { $0.contains("❯") }),
              rows[max(0, first - 8)..<first].contains(where: { $0.contains("?") }) else { return nil }
        return first..<(last + 1)
    }

    private static func keyed(_ row: String, number: Int) -> (option: DialogOption, columns: [Int])? {
        guard let m = row.firstMatch(of: /^(\s+)(\p{L}.*?\S)(\s{3,})([a-z])$/), !m.2.contains("   ") else { return nil }
        var option = DialogOption(number: number, label: String(m.2), selected: false)
        option.key = String(m.4)
        return (option, [m.1.count, m.1.count + m.2.count + m.3.count])
    }

    /// Codex wraps a long label under itself, where another AI puts a description: it's one label.
    private static func joinWrappedLabels(_ rows: [String], _ found: inout [(option: DialogOption, column: Int, label: Int)?], _ column: Int) {
        // A line goes on under itself only when its next word had no room: ChatGPT's sign-in puts what an answer means
        // there too ("Sign in with ChatGPT", "Usage included with Plus…").
        let width = rows.map(\.count).max() ?? 0
        func goesOn(_ i: Int) -> Bool {
            guard rows.indices.contains(i + 1), let word = rows[i + 1].split(separator: " ").first else { return false }
            return rows[i].count + 1 + word.count > width - 4 // its list can be a little narrower than the rest
        }
        for i in rows.indices {
            guard let hit = found[i], hit.column == column else { continue }
            if let detail = hit.option.detail {
                joinColumns(rows, &found, i, detail: detail)
                continue
            }
            var label = hit.option.label, next = i + 1
            while next < rows.count, found[next] == nil, rows[next].prefix(while: { $0 == " " }).count == hit.label, !rows[next].isEmpty, goesOn(next - 1) {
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
