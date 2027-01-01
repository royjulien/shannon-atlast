import Foundation

// Antigravity CLI's screen, as 1.6.4 draws it. Its field is the ">" row between two rules; a question takes their place,
// under one rule with its kind over it ("Command", "Question"). What you said before is a ">" row too.
extension AIScreen {
    /// A rule from the left edge. (Its model list has a short one further in.)
    private static func isEdge(_ row: String) -> Bool { row.first == "─" && isRule(row) }

    /// The row of its message field, if it's up.
    public static func antigravityField(_ rows: [String]) -> Int? {
        guard let bottom = rows.lastIndex(where: isEdge), let top = rows[..<bottom].lastIndex(where: isEdge), top + 1 < bottom,
              let first = rows[top + 1].first, ">❯!".contains(first) else { return nil }
        // Under it: its hints, or what completes the command you type. A list you opened (/model) takes the keys.
        let under = rows[(bottom + 1)...]
        return under.contains(where: isNavigation) && !under.contains(where: { $0.contains("tab Complete") }) ? nil : top + 1
    }

    /// "↑/↓ Navigate · enter Select · esc Skip"
    private static func isNavigation(_ row: String) -> Bool { row.contains("↑/↓ Navigate") }
    /// The last row: "esc to cancel      Gemini 4 Neon · high · ⚑ 1 needs you · alt+[ agents".
    private static func isFooter(_ row: String) -> Bool { row.hasPrefix("esc to cancel") || (row.contains(#/ {12,}\S.*$/#) && !isNavigation(row)) }

    /// `rows`: as `plain` gives them.
    static func antigravity(_ rows: [String]) -> AIScreen {
        if antigravityField(rows) != nil { return AIScreen(.field) }
        var end = rows.count
        if let last = rows.last, isFooter(last) { end -= 1 }
        while end > 0, rows[end - 1].allSatisfy(\.isWhitespace) { end -= 1 }
        // (Before its first question there's no rule: its logo, or the command that started it.)
        let logo = rows[..<end].lastIndex(where: isDrawing)
        var top = max(rows[..<end].lastIndex(where: isEdge) ?? -1, logo ?? -1) + 1
        if let asks = rows[top..<end].firstIndex(where: { $0.hasPrefix("Accessing workspace") }) { top = asks }
        top = max(top, end - most)
        while top < end, rows[top].allSatisfy(\.isWhitespace) { top += 1 }
        guard let line = rows[top..<end].lastIndex(where: { isNavigation($0) || $0.contains("enter Submit · esc") || $0.contains("enter Sign in") }) else {
            return AIScreen(.other, rows: top..<max(top, end))
        }
        var keys = KeyHint.parse(rows[line]).filter(\.isPressable)
        if !keys.contains(where: \.leaves), rows.last?.contains("esc to cancel") == true { keys.append(KeyHint(key: KeyHint.escape, label: "Cancel")) }
        return AIScreen(.question, rows: top..<end, keys: keys)
    }

    /// It works: its last row says how to stop it, or the one over its field turns ("⣯ Generating...").
    public static func antigravityWorks(_ rows: [String]) -> Bool {
        guard let field = antigravityField(rows) else { return false }
        if rows.last(where: { !$0.allSatisfy(\.isWhitespace) })?.hasPrefix("esc to cancel") == true { return true }
        guard field >= 2, let first = rows[field - 2].unicodeScalars.first else { return false }
        return (0x2801...0x28FF).contains(first.value)
    }

    /// Its question takes an answer you write, and the field for it is open.
    public static func antigravityWrites(_ rows: [String]) -> Bool { rows.contains { $0.trimmingCharacters(in: .whitespaces) == "Your answer:" } }
}

/// What Antigravity asks the first time it's started, before a folder's own question: how its terminal should look, and
/// whether Google may use what you write with it. Nothing is chosen for you there.
public enum AntigravityStart: Equatable, Sendable {
    /// The colors of a terminal Chat doesn't show. The one picked is the terminal's own.
    case colors
    case terms(Terms)

    public struct Terms: Equatable, Sendable {
        /// Google's words on what such an app can do to you.
        public let warning: String
        /// What you'd agree to, whole, and whether its box is ticked; nil where your account leaves no choice.
        public let statement: String?
        public let shares: Bool
        /// The same screen, whatever is ticked on it.
        public func isSame(as other: Terms) -> Bool { warning == other.warning && statement == other.statement }
    }

    /// The second, in the sidebar, in a notification and on the phone.
    public static let asks = "Can Google use your chats to improve Antigravity?"

    public init?(onScreen screen: [String]) {
        guard screen.contains(where: { $0.contains("↑/↓ Navigate") }) else { return nil }
        // A terminal keeps what was there before: the last one counts.
        if let title = screen.lastIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "Terms of Service & Data Use" }) {
            let rows = screen[(title + 1)...].map { $0.trimmingCharacters(in: .whitespaces) }
            guard let end = rows.firstIndex(where: { $0.contains("Previous") && $0.contains("Done") }) else { return nil }
            func words(_ rows: ArraySlice<String>) -> String { rows.filter { !$0.isEmpty && !$0.allSatisfy { "-─".contains($0) } }.joined(separator: " ") }
            guard let box = rows.firstIndex(where: { $0.contains(#/^([>❯]\s+)?\[.\]\s/#) }), box < end else {
                // Something to tick that isn't read: shown as it is, never passed by.
                guard !rows[..<end].contains(where: { $0.contains("[ ]") || $0.contains("[x]") }) else { return nil }
                self = .terms(Terms(warning: words(rows[..<end].prefix { $0 != "Links:" }), statement: nil, shares: false))
                return
            }
            let said = words(rows[box..<end].prefix { $0 != "Links:" })
            guard let mark = said.firstMatch(of: #/^(?:[>❯]\s+)?\[(.)\]\s+(.*)$/#), mark.2.hasSuffix(".") else { return nil }
            self = .terms(Terms(warning: words(rows[..<box]), statement: String(mark.2), shares: mark.1 != " "))
        } else if screen.contains(where: { $0.contains("Choose your color scheme:") }), screen.contains(where: { $0.contains("enter Confirm") }) {
            self = .colors
        } else { return nil }
    }

    /// Where its mark is on the second: the box, "Previous" or "Done".
    private enum Spot { case box, previous, done }
    private static func spot(_ rows: [String]) -> Spot? {
        for row in rows.reversed() {
            if row.contains(#/[>❯]\s+\[.\]\s/#) { return .box }
            if row.contains(#/[>❯]\s+Previous/#) { return .previous }
            if row.contains(#/[>❯]\s+Done/#) { return .done }
        }
        return nil
    }

    /// The next key towards an answer, by what its screen shows now: one at a time, looked at again after each. The last
    /// is Return on "Done", only ever with the box as you want it.
    public static func key(onScreen rows: [String], sharing: Bool) -> (key: String, isLast: Bool)? {
        guard case .terms(let terms)? = AntigravityStart(onScreen: rows), let spot = spot(rows) else { return nil }
        if terms.statement != nil, terms.shares != sharing { return (spot == .box ? "\r" : "\u{1B}[A", false) }
        return switch spot { case .box: ("\u{1B}[B", false); case .previous: ("\u{1B}[C", false); case .done: ("\r", true) }
    }
}
