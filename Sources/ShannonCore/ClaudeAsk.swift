import Foundation

/// What Claude's open dialog asks, in a line: to allow something, or to pick an answer. Read off its
/// screen, so the page's own line can show it without the rest of the box.
public struct ClaudeAsk: Equatable, Sendable {
    /// "Claude wants to run", "Which color do you prefer?".
    public let title: String
    /// The command or file it's about, shown as code after the title.
    public let subject: String?
    /// A yes or no. Otherwise a choice between `options`.
    public let allow: DialogOption?
    public let refuse: DialogOption?
    public let options: [DialogOption]
    /// What an option means, under it, by its number.
    public let details: [Int: String]
    /// What Claude says it's for ("Install the dependencies").
    public let reason: String?
    /// The option Claude's cursor is on, where the arrows start from.
    public let current: Int

    public var isPermission: Bool { allow != nil && refuse != nil }
    /// The other ways to say yes: not asking again, another mode.
    public var alsoAllow: [DialogOption] { options.filter { $0.submits && $0.number != allow?.number && $0.number != refuse?.number } }
    /// The one that takes your own words.
    public var ownWords: DialogOption? { options.first { !$0.submits } }
    /// Typing answers it: with the option for your own words, or by not allowing it and saying what to do instead.
    public var takesWords: Bool { ownWords != nil || isPermission }
    /// The same question, wherever Claude's cursor is in it.
    public func isSame(as other: ClaudeAsk) -> Bool {
        title == other.title && subject == other.subject && options.map(\.label) == other.options.map(\.label)
    }
    /// Simple enough to show as the app's own question: a command to allow, or one answer to pick. A diff, a
    /// list to tick or a panel shows as Claude draws it.
    public var isSimple: Bool {
        isPermission ? subject != nil && title == "Claude wants to run" : !options.contains { $0.label.hasPrefix("[") || $0.label.hasPrefix("☐") || $0.label.hasPrefix("☑") } && options.count <= 8
    }

    /// Nil when the box has no numbered options to pick.
    public init?(rows: [String]) {
        let parsed = DialogOption.parse(rows)
        var options: [DialogOption] = []
        for option in parsed.compactMap({ $0 }) where !options.contains(where: { $0.number == option.number }) { options.append(option) }
        guard let first = parsed.firstIndex(where: { $0 != nil }), let on = options.first(where: \.selected) else { return nil }
        current = on.number
        self.options = options
        var details: [Int: String] = [:]
        for (row, option) in zip(rows, parsed) {
            guard let option, row.firstMatch(of: /^\s*(❯\s*)?\d+\.\s/) == nil else { continue }
            let text = row.trimmingCharacters(in: .whitespaces)
            details[option.number] = details[option.number].map { $0 + " " + text } ?? text
        }
        self.details = details
        // A row can keep the end of an older one after a gap (the terminal was just resized).
        let clean = rows[..<first].map { row in
            let text = row.trimmingCharacters(in: .whitespaces)
            return text.range(of: "     ").map { String(text[..<$0.lowerBound]) } ?? text
        }
        let above = clean.filter { !$0.isEmpty && !Self.isRule($0) }
        let question = above.last ?? "Claude is asking you something"

        let yes = options.first { Self.word($0.label) == "yes" }, no = options.last { Self.word($0.label) == "no" }
        guard let yes, let no else {
            (allow, refuse, title, subject, reason) = (nil, nil, question, nil, nil)
            return
        }
        (allow, refuse) = (yes, no)
        if let i = clean.firstIndex(where: { $0.lowercased().hasPrefix("bash command") }), let command = Self.command(in: rows[(i + 1)..<first]) {
            (title, subject) = ("Claude wants to run", command)
            let next = clean[(i + 1)...].first { !$0.isEmpty && !Self.isRule($0) }
            reason = next.flatMap { $0 == command || command.hasPrefix($0) ? nil : $0 }
        } else if let m = question.firstMatch(of: /^Do you want to (make this edit to|edit|create|overwrite|write to|read|delete|allow reading from) (.+?)\?$/) {
            let verb = String(m.1)
            (title, subject) = ("Claude wants to " + (verb == "make this edit to" ? "edit" : verb == "allow reading from" ? "read" : verb), String(m.2))
            reason = nil
        } else {
            (title, subject, reason) = (question, nil, nil)
        }
    }

    /// The command in its box: between two dashed rules with a bar at their left, or (older boxes) the first line.
    private static func command(in rows: ArraySlice<String>) -> String? {
        let lines = rows.map { $0.trimmingCharacters(in: .whitespaces) }
        if let top = lines.firstIndex(where: isRule), let bottom = lines[(top + 1)...].firstIndex(where: isRule) {
            let inside = lines[(top + 1)..<bottom].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "│┃▏▎|").union(.whitespaces)) }
            let text = inside.filter { !$0.isEmpty }.joined(separator: " ")
            if !text.isEmpty { return text }
        }
        // The last one above the options is the question itself.
        let words = lines.filter { !$0.isEmpty && !isRule($0) }
        return words.count > 1 ? words[0] : nil
    }

    private static func word(_ label: String) -> String { label.lowercased().prefix { $0.isLetter }.description }
    private static func isRule(_ line: String) -> Bool { line.count > 3 && line.allSatisfy { "─╌▔━-".contains($0) } }
}
