import Foundation

/// What an AI's terminal shows, as far as Chat needs to know: its message field, or something in the field's
/// place, which Chat then shows itself. Nothing in the terminal may stay unseen there: what isn't recognised
/// as a question counts as `other` and is shown as it is.
public struct AIScreen: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// Nothing on it yet.
        case blank
        /// The message field is there: a message can go in.
        case field
        /// A question or a panel that says which keys answer it.
        case question
        /// Something else where the message field should be: an update running, a sign-in, an error.
        case other
        /// A panel of Claude Code's that you opened (/model, /config, /btw).
        case panel
    }

    public var state: State
    /// The rows of the question, or of whatever is there instead of the field.
    public var rows: Range<Int>
    /// The keys it names, to press by clicking: "enter continue · esc skip".
    public var keys: [KeyHint]

    public init(_ state: State, rows: Range<Int> = 0..<0, keys: [KeyHint] = []) {
        self.state = state; self.rows = rows; self.keys = keys
    }

    /// A row as text, from its cells. An AI moves the cursor over a gap instead of writing spaces: such a cell holds
    /// nothing, and read as it is the words stuck together and an answer's row wasn't one. The second half of a wide
    /// character (width 0) stays, so what's lined up stays so.
    public static func row(_ cells: some Sequence<(character: Character, width: Int)>) -> String {
        String(cells.map { $0.character == "\0" && $0.width > 0 ? " " : $0.character })
    }

    /// The most rows of a screen Chat shows.
    static let most = 30

    public static func read(_ screen: [String], by ai: AIProvider) -> AIScreen {
        guard let end = screen.lastIndex(where: { !$0.allSatisfy(\.isWhitespace) }) else { return AIScreen(.blank) }
        if ai == .claude { return claude(screen, end: end) }
        if ai == .antigravity { return antigravity(screen[...end].map { plain($0, by: ai) }) }
        let rows = screen[...end].map { plain($0, by: ai) }
        // Before Grok starts in a folder it doesn't know. Typed there, a message was lost and its Return said yes.
        if ai == .grok, let menu = DialogOption.keyed(rows) {
            // From the question's own lines: its logo is over them.
            let asks = rows[..<menu.lowerBound].lastIndex { $0.contains("?") } ?? menu.lowerBound
            return AIScreen(.question, rows: asks..<menu.upperBound)
        }
        // The last mark on screen: the message field's, or the picked row of a list.
        let mark = rows.lastIndex { isMark($0) }
        let numbered = rows.lastIndex { isPicked($0) }
        // The line that says how to answer, under the mark, else (a panel without one) among the last lines.
        let from = mark ?? max(0, end - 5)
        let hint = keysLine(rows, from: from, picked: numbered != nil && numbered == mark)
        if let numbered, numbered == mark, hint != nil || (ai == .google && options(rows, around: numbered) >= 2) {
            return AIScreen(.question, rows: top(rows, above: numbered)..<(end + 1), keys: hint.map { keys(rows, at: $0) } ?? [])
        }
        // (A mark with the conversation under it is a message of yours, over a question that has none.)
        if let hint { return AIScreen(.question, rows: top(rows, above: mark.map { m in rows[m..<max(m, hint)].contains { $0.first.map(history.contains) == true } ? hint : min(m, hint) } ?? hint)..<(end + 1), keys: keys(rows, at: hint)) }
        // A list with one picked and no word on how to answer. A numbered list you wrote in the field looks
        // the same but for the field's hints under it.
        if let numbered, numbered == mark, options(rows, around: numbered) >= 2, !rows[numbered...].contains(where: isFieldHint) {
            return AIScreen(.other, rows: top(rows, above: numbered)..<(end + 1))
        }
        if let mark, isField(rows, at: mark, end: end) { return AIScreen(.field) }
        if rows.contains(where: isWorking) { return AIScreen(.field) }
        return AIScreen(.other, rows: max(0, end + 1 - most)..<(end + 1))
    }

    /// Nothing is on it but the command that started the AI: it's still loading, and asks nothing. `arguments`: how
    /// the program was started, maybe by another (`node …/codex resume …`).
    public static func isOnlyStarted(_ screen: [String], arguments: [String]) -> Bool {
        func bare(_ text: String) -> String { text.filter { !$0.isWhitespace && !"'\"\\".contains($0) } }
        guard let end = screen.lastIndex(where: { !$0.allSatisfy(\.isWhitespace) }) else { return true }
        let typed = (0..<min(2, arguments.count)).map { at in
            bare((arguments[at] as NSString).lastPathComponent + arguments[(at + 1)...].joined())
        }
        // A long command goes on over several rows.
        let shown = bare(screen[max(0, end - 11)...end].joined())
        return typed.contains { !$0.isEmpty && shown.hasSuffix($0) }
    }

    // MARK: Claude Code

    /// Claude Code's own: its message box is the "❯" row under a rule, and its dialogs take the box's place.
    private static func claude(_ rows: [String], end: Int) -> AIScreen {
        if claudeField(rows) != nil { return AIScreen(.field) }
        if let edge = rows.lastIndex(where: { $0.drop { $0 == " " }.hasPrefix("▔▔▔") }) {
            return AIScreen(.panel, rows: from(edge + 1, to: end, of: rows))
        }
        // A question's box: from its top rule, else the last screenful. AskUserQuestion draws a second rule
        // over its last option ("4. Chat about this"): not the top.
        let top = (boxTop(rows) ?? rows.lastIndex(where: isRule)).map { $0 + 1 } ?? max(0, end - 23)
        let box = from(top, to: end, of: rows)
        if let picked = rows.lastIndex(where: isPicked), let hint = keysLine(Array(rows[...end]), from: picked, picked: true) {
            return AIScreen(.question, rows: box, keys: keys(Array(rows[...end]), at: hint))
        }
        return AIScreen(.other, rows: box)
    }

    private static func from(_ top: Int, to end: Int, of rows: [String]) -> Range<Int> {
        var top = top
        while top <= end, rows[top].allSatisfy(\.isWhitespace) { top += 1 }
        return top..<max(top, end + 1)
    }

    /// The row of Claude Code's message box, if it's up. "!" and "#" are its shell and memory modes.
    public static func claudeField(_ rows: [String]) -> Int? {
        // Counted from the last row with something on it: at the start of a session the box is near the top of a
        // tall terminal, with nothing under it.
        guard let end = rows.lastIndex(where: { !$0.allSatisfy(\.isWhitespace) }) else { return nil }
        for row in stride(from: end, through: max(1, end - 29), by: -1) {
            guard let first = rows[row].first(where: { $0 != " " }) else { continue }
            if first == "❯" ? rows[row - 1].contains("──") : ("!#".contains(first) && isRule(rows[row - 1])) { return row }
        }
        return nil
    }

    /// How many lines at the top of its question didn't fit in its terminal: "↑ 9 more lines", under the answers.
    public static func linesLeftOut(_ rows: [String]) -> Int? {
        guard claudeField(rows) == nil, let picked = rows.lastIndex(where: isPicked) else { return nil }
        return rows[picked...].lazy.compactMap { $0.wholeMatch(of: /\s*↑ (\d{1,4}) more lines?\s*/).flatMap { Int($0.1) } }.first
    }

    /// A row that is only a rule, as Claude draws over its boxes.
    static func isRule(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.count >= 20 && t.allSatisfy { $0 == "─" || $0 == "╌" }
    }

    /// The last rule that opens a box: one not followed by a numbered option.
    static func boxTop(_ text: [String]) -> Int? {
        // A box opens with a solid rule; the dashed ones inside it frame a command or a diff.
        let solid = text.contains { isRule($0) && $0.contains("─") }
        for i in text.indices.reversed() where isRule(text[i]) && (!solid || text[i].contains("─")) {
            guard let next = text[(i + 1)...].first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { continue }
            var t = next.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("❯") { t = t.dropFirst().trimmingCharacters(in: .whitespaces) }
            if !isNumbered(t) { return i }
        }
        return nil
    }

    // MARK: What it said

    /// What the terminal shows under the last message you sent, above the message field: for when the
    /// conversation has nothing to show for it. `sent`: that message; still in the field, nothing answered it.
    public static func said(_ screen: [String], by ai: AIProvider, sent: String? = nil) -> Range<Int>? {
        let rows = screen.map { plain($0, by: ai) }
        let field: Int
        if ai == .claude {
            guard let box = claudeField(rows) else { return nil }
            field = box - 1
        } else if ai == .antigravity {
            guard let mark = antigravityField(rows), !antigravityStopped(rows) else { return nil } // (its chat says you stopped it)
            field = mark - 1
        } else {
            guard read(screen, by: ai).state == .field, let mark = rows.lastIndex(where: isMark) else { return nil }
            // Scrolled up, what's over the field is from before: "New activity · ↓ Back to bottom · esc".
            if rows[max(0, mark - 3)..<mark].contains(where: { $0.contains("↓ Back to bottom") }) { return nil }
            field = mark
        }
        if let sent, holds(screen, by: ai, sent) { return nil }
        var top = rows[..<field].lastIndex(where: isMark).map { $0 + 1 } ?? max(0, field - most)
        // Over the rest of that message.
        if top > 0, isMark(rows[top - 1]) { while top < field, !rows[top].isEmpty { top += 1 } }
        var end = field
        if ai == .openai, let control = newChatRow(rows, over: field) {
            // Nothing sent yet: over it are only its welcome and, maybe, a warning.
            end = control
            guard let notice = rows[min(top, end)..<end].firstIndex(where: { $0.first.map("■⚠ⓘ".contains) == true }) else { return nil }
            top = notice
        }
        while top < end, rows[top].allSatisfy(\.isWhitespace) { top += 1 }
        while end > top, rows[end - 1].allSatisfy(\.isWhitespace) { end -= 1 }
        return top < end ? max(top, end - most)..<end : nil
    }

    /// Its chat hasn't had a message yet: Codex still offers to pick where the chat runs, Grok its start menu. A
    /// message sent to it that isn't in its field either was lost.
    public static func isNewChat(_ screen: [String], by ai: AIProvider) -> Bool {
        guard ai == .openai || ai == .grok, read(screen, by: ai).state == .field else { return false }
        let rows = screen.map { plain($0, by: ai) }
        if ai == .grok { return rows.contains { $0.contains(/New worktree\s{3,}ctrl\+w$/) } }
        return rows.lastIndex(where: isMark).flatMap { newChatRow(rows, over: $0) } != nil
    }

    /// ChatGPT has asked you something while it goes on working. Its field stays, and only a line over it says so:
    /// "? 2 questions · 15s", "⇧← to answer". `openQuestions` opens them.
    public static func foldsQuestions(_ screen: [String], by ai: AIProvider) -> Bool {
        guard ai == .openai, let end = screen.lastIndex(where: { !$0.allSatisfy(\.isWhitespace) }), end > 0 else { return false }
        return (max(0, end - 24)..<end).contains { i in
            screen[i].range(of: #"^  \? \d+ questions?( · \d+s)?\s*$"#, options: .regularExpression) != nil
                && screen[i + 1].trimmingCharacters(in: .whitespaces).hasSuffix(" to answer")
        }
    }

    /// Shift and the left arrow.
    public static let openQuestions = "\u{1B}[1;2D"

    /// Under a question it asks while working: "enter submit   ⌃] skip   ⇧→ main prompt".
    static func canSkip(_ row: String) -> Bool { KeyHint.parse(row).contains { $0.key == KeyHint.skip } }

    /// Where a question without answers to pick takes yours: "› Type your answer (optional)", with Return sending it.
    static func answerLine(_ rows: [String]) -> Int? {
        guard let line = rows.lastIndex(where: { $0.range(of: #"^\s*(❯ )?Type your answer( \(optional\))?$"#, options: .regularExpression) != nil }),
              rows[line...].contains(where: { KeyHint.parse($0).contains { $0.key == KeyHint.enter && $0.label.hasPrefix("Submit") } }) else { return nil }
        return line
    }

    /// Codex's own row over the field of a chat with nothing in it, gone with the first message:
    /// "  Local  ⌃x b cycle", "  Cloud  ⌃x b cycle - Default  ⌃x e change".
    private static func newChatRow(_ rows: [String], over field: Int) -> Int? {
        guard let row = rows[..<field].lastIndex(where: { !$0.allSatisfy(\.isWhitespace) }), field - row <= 3,
              rows[row].range(of: #"^  \S.*  (⌃|\^|⌥|ctrl|alt|f\d)\S*( ?[+-]? ?\S+){0,3} (cycle|change)$"#, options: [.regularExpression, .caseInsensitive]) != nil
        else { return nil }
        return row
    }

    /// Its message field still has what you sent: the Return was lost. A long one shows as "[Pasted Content 1204 chars]".
    public static func holds(_ screen: [String], by ai: AIProvider, _ sent: String) -> Bool {
        let rows = screen.map { plain($0, by: ai) }
        guard let start = start(of: sent), read(screen, by: ai).state == .field,
              let field = ai == .claude ? claudeField(rows) : rows.lastIndex(where: isMark) else { return false }
        let end = rows[(field + 1)...].firstIndex(where: isRule) ?? footer(rows, under: field)
        let there = words(rows[field..<end].joined(separator: " "))
        return there.contains(start) || (sent.count > 400 || sent.contains("\n")) && (there.contains("[Pasted Content") || there.contains("[Pasted text"))
    }

    /// Where the lines under its field begin, after the last gap. Codex names the conversation there, by the first
    /// words you sent: "gpt-6.3 high · ~/shop · make the best video…". Not what's in the field.
    private static func footer(_ rows: [String], under field: Int) -> Int {
        guard let last = rows.lastIndex(where: { !$0.allSatisfy(\.isWhitespace) }), last > field else { return rows.count }
        return rows[(field + 1)..<last].lastIndex { $0.allSatisfy(\.isWhitespace) } ?? rows.count
    }

    /// What you sent is above its field: taken, whatever became of it.
    public static func shows(_ screen: [String], by ai: AIProvider, _ sent: String) -> Bool {
        guard let start = start(of: sent) else { return true }
        return !holds(screen, by: ai, sent) && words(screen.map { plain($0, by: ai) }.joined(separator: " ")).contains("❯ " + start)
    }

    /// What's on screen is what the conversation has already: an earlier answer, not a word on your last message.
    public static func repeats(_ rows: [String], _ conversation: [String]) -> Bool {
        func bare(_ text: String) -> String { String(text.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)) }
        let lines = rows.map(bare).filter { $0.count >= 16 }, all = conversation.map(bare).joined(separator: " ")
        return !lines.isEmpty && lines.filter(all.contains).count * 2 > lines.count
    }

    /// A prompt in its file is this message (which may have more: what goes with files, say).
    public static func isSame(_ prompt: String, _ sent: String) -> Bool { start(of: sent).map { words(prompt).hasPrefix($0) } ?? false }

    private static func words(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private static func start(of sent: String) -> String? {
        let start = sent.split(whereSeparator: \.isWhitespace).prefix(4).joined(separator: " ")
        return start.isEmpty ? nil : start
    }

    /// A line the AI's app wrote itself, which its conversation file leaves out: an error ("■ You've hit your
    /// usage limit"), a warning ("⚠ MCP server failed to start").
    public struct Notice: Equatable, Sendable {
        public let text: String
        public let isError: Bool
        public init(_ text: String, isError: Bool) { self.text = text; self.isError = isError }
    }

    /// Those under the last message you sent. Codex's: the others keep theirs in their files.
    public static func notices(_ screen: [String], by ai: AIProvider) -> [Notice] {
        guard ai == .openai, let said = said(screen, by: ai) else { return [] }
        var out: [Notice] = [], current: (text: [String], isError: Bool)?
        func close() {
            guard let now = current else { return }
            current = nil
            let text = now.text.joined(separator: " ")
            // Shannon's own way of starting Codex, nothing to do about it.
            guard !text.hasPrefix("Running without the shared background server") else { return }
            out.append(Notice(text, isError: now.isError))
        }
        for row in screen[said] {
            let text = row.trimmingCharacters(in: .whitespaces)
            if let mark = row.first, "■⚠ⓘ".contains(mark) {
                close()
                current = ([text.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: "\u{FE0E}\u{FE0F} "))], mark == "■")
            } else if text.isEmpty || row.first.map(history.contains) == true {
                close()
            } else if current != nil {
                current?.text.append(text)
            }
        }
        close()
        return out
    }

    // MARK: Rows

    /// A row without what's drawn with characters: a logo in dots or blocks, a spinner, a bar. Chat and the sidebar
    /// show words: ChatGPT's logo was the title of its first question.
    static func undrawn(_ row: String) -> String {
        guard row.unicodeScalars.contains(where: isInk) else { return row }
        return String(String.UnicodeScalarView(row.unicodeScalars.map { isInk($0) ? " " : $0 })).trimmingCharacters(in: .whitespaces)
    }

    /// Only a drawing, or the edge of a box: nothing to read.
    public static func isDrawing(_ row: String) -> Bool {
        let marks = row.unicodeScalars.filter { $0 != " " }
        return marks.count >= 3 && marks.allSatisfy { isInk($0) || (0x2500...0x257F).contains($0.value) }
    }

    /// Braille dots, blocks and shades. Not the thin bars down the left of a command, nor the line over a panel.
    private static func isInk(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x258E, 0x258F, 0x2594: false
        case 0x2800...0x28FF, 0x2580...0x259F, 0x1FB00...0x1FBFF: true
        default: false
        }
    }

    /// A row without the box drawn around it, its picked option marked as Claude Code marks its own (❯).
    /// Every column stays where it was.
    static func plain(_ row: String, by ai: AIProvider) -> String {
        guard ai != .claude else { return row }
        var chars = Array(row)
        guard let first = chars.firstIndex(where: { $0 != " " }) else { return "" }
        if "│┃▌▏|".contains(chars[first]) {
            chars[first] = " "
            if let last = chars.lastIndex(where: { $0 != " " }), last > first, "│┃▐▕|".contains(chars[last]) { chars[last] = " " }
        }
        // "»": Codex's field at effort Ultra.
        if let mark = chars.firstIndex(where: { $0 != " " }), "›»>▶●".contains(chars[mark]) {
            // "●" is also a bullet in what they write: a mark only before a number.
            let rest = chars[(mark + 1)...].drop { $0 == " " }
            let number = rest.prefix { $0.isNumber }
            let picks = !number.isEmpty && rest.dropFirst(number.count).first == "."
            if picks || (chars[mark] != "●" && (mark + 1 == chars.count || chars[mark + 1] == " ")) { chars[mark] = "❯" }
        }
        while chars.last == " " { chars.removeLast() }
        return String(chars)
    }

    private static func trimmed(_ row: String) -> Substring { row.drop { $0 == " " } }

    /// "❯ …" or "❯" alone, near the left edge: the field, or a picked row.
    static func isMark(_ row: String) -> Bool {
        let t = trimmed(row)
        guard t.first == "❯", row.count - t.count <= 6 else { return false }
        return t.count == 1 || t.dropFirst().first == " "
    }

    /// "❯ 1. Yes"
    static func isPicked(_ row: String) -> Bool { isMark(row) && isNumbered(trimmed(row).dropFirst()) }

    /// "1. Yes"
    static func isNumbered(_ row: some StringProtocol) -> Bool {
        let t = row.drop { $0 == " " }
        let digits = t.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3 else { return false }
        let rest = t.dropFirst(digits.count)
        return rest.first == "." && rest.dropFirst().first == " "
    }

    /// How many options the list around a picked row has.
    private static func options(_ rows: [String], around picked: Int) -> Int {
        var count = 1
        for step in [-1, 1] {
            var i = picked + step, gap = 0
            while rows.indices.contains(i), gap <= 2 {
                if isNumbered(rows[i]) { count += 1; gap = 0 } else { gap += 1 }
                i += step
            }
        }
        return count
    }

    static func isWorking(_ row: String) -> Bool {
        let line = row.lowercased()
        return line.contains("esc to interrupt") || line.contains("esc to cancel,") || line.contains("esc to stop")
    }

    /// Under the message field: its shortcuts, the room left, the model and folder.
    private static func isFieldHint(_ row: String) -> Bool {
        let line = row.lowercased()
        return ["for shortcuts", "context left", "⏎", " send", "to queue", " · /", " · ~"].contains { line.contains($0) }
    }

    /// Codex's model, folder and the conversation's name, which can read like a key: "… · ~/shop · enter the new prices".
    private static func isStatusLine(_ row: String) -> Bool {
        let parts = row.trimmingCharacters(in: .whitespaces).components(separatedBy: " · ")
        return parts.count >= 2 && KeyHint.parse(parts[0]).isEmpty && parts.dropFirst().contains { $0 == "~" || $0.hasPrefix("~/") || $0.hasPrefix("/") }
    }

    /// Under Codex's field while its terminal is scrolled up, has text selected or a step opened: "New activity ·
    /// enter/esc latest", "⌃c copy · enter copy & follow · esc clear". They move about in what's there: it asks
    /// nothing, and takes a message as ever.
    static func isReadingLine(_ row: String) -> Bool {
        let line = row.trimmingCharacters(in: .whitespaces).lowercased()
        if line.hasPrefix("selecting text") || line.hasPrefix("new activity") || line == "esc clear" { return true }
        return KeyHint.parse(row).contains { ["latest", "copy & follow", "copy+↓", "expand", "collapse"].contains($0.label.lowercased()) }
    }

    /// What starts a line of the conversation, at its left edge: the AI's words, an error, a warning, a rule.
    static let history: Set<Character> = ["•", "◦", "■", "⚠", "✔", "✘", "ⓘ", "─", "✦", "✕", "ℹ", "└"]

    /// The mark is the message field's, not a message sent before: only its own lines and a line or two of
    /// hints come under it, nothing of the conversation.
    private static func isField(_ rows: [String], at mark: Int, end: Int) -> Bool {
        guard mark < end else { return true }
        let below = rows[(mark + 1)...end]
        if below.contains(where: { $0.first.map(Self.history.contains) == true && !$0.allSatisfy { "─━ ".contains($0) } }) { return false }
        // Its text can be long; what comes after the first gap is hints.
        guard let gap = below.firstIndex(where: { $0.isEmpty || $0.allSatisfy { "─━▀▄ ".contains($0) } }) else { return true }
        return rows[gap...end].filter { !$0.isEmpty }.count <= 6
    }

    /// Where the question begins: up to the end of the conversation above it.
    private static func top(_ rows: [String], above first: Int) -> Int {
        var top = first
        let limit = max(0, rows.count - most)
        while top > limit {
            let row = rows[top - 1]
            if let c = row.first, history.contains(c) || c == "❯" { break }
            top -= 1
        }
        // The lines that still belong to what's above end at the first empty one.
        if top > limit, top < first, !rows[top].isEmpty, let gap = rows[top..<first].firstIndex(where: \.isEmpty) { top = gap }
        while top < first, rows[top].isEmpty { top += 1 }
        return top
    }

    // MARK: Keys

    /// The line that names the keys to answer with. `picked`: under a numbered list with one picked, where any
    /// key counts; elsewhere the message field's own hints ("tab to queue message") must not.
    private static func keysLine(_ rows: [String], from: Int, picked: Bool) -> Int? {
        rows.indices.last { i in
            guard i > from || (i == from && !isMark(rows[i])), !isStatusLine(rows[i]), !isReadingLine(rows[i]) else { return false }
            return KeyHint.parse(rows[i]).contains { hint in picked ? hint.answersList : hint.answersAlone }
        }.map { last in
            // The first of its lines, when it's wrapped.
            last > from + 1 && !KeyHint.parse(rows[last - 1]).isEmpty && !isNumbered(rows[last - 1]) ? last - 1 : last
        }
    }

    private static func keys(_ rows: [String], at line: Int) -> [KeyHint] {
        var seen: Set<String> = []
        // A narrow window wraps it: "Press enter to confirm or esc to" / "cancel".
        var text = ""
        for row in rows[line...].prefix(3).prefix(while: { !$0.isEmpty }) {
            let more = row.trimmingCharacters(in: .whitespaces)
            text += text.isEmpty ? more : (KeyHint.parse(more).isEmpty ? " " : " · ") + more
        }
        // Two keys for one thing are one button.
        return KeyHint.parse(text).filter { $0.isPressable && seen.insert($0.label).inserted }
    }
}

/// Since when something has stood where an AI's message field should be. A start or a redraw is over in a
/// moment; what stays is there for you to see, and once it no longer changes, it waits for you.
public struct CoveredField: Equatable, Sendable {
    /// How long before it's shown, and how long without a change before it's taken for a question.
    public static let settles: TimeInterval = 2
    static let stands: TimeInterval = 4
    /// The same before its field has been up: it draws itself piece by piece, slowly when many chats open at once.
    static let standsAtStart: TimeInterval = 10

    /// The field has been seen since this AI started: how it looks is known.
    public private(set) var fieldSeen = false
    private var since: Date?
    private var changed: Date?
    private var rows: [String] = []

    public init() {}

    /// Its screen now. `rows`: what stands there instead of the field.
    public mutating func note(_ state: AIScreen.State, _ rows: some Collection<String>, at now: Date = Date()) {
        if state == .field { fieldSeen = true }
        guard state == .other || state == .question else { since = nil; changed = nil; self.rows = []; return }
        if since == nil { since = now }
        let new = Array(rows)
        if changed == nil || new != self.rows { changed = now; self.rows = new }
    }

    public func shows(for time: TimeInterval = settles, at now: Date = Date()) -> Bool { since.map { now.timeIntervalSince($0) >= time } ?? false }
    public func waits(at now: Date = Date()) -> Bool {
        shows(at: now) && (changed.map { now.timeIntervalSince($0) >= (fieldSeen ? Self.stands : Self.standsAtStart) } ?? false)
    }
}

/// A key an AI's screen says you can press, and what it does: "enter continue", "esc to go back", "t trust".
public struct KeyHint: Equatable, Sendable {
    /// As the terminal gets it.
    public let key: String
    /// "Continue".
    public let label: String

    public init(key: String, label: String) { self.key = key; self.label = label }

    /// `skip`: ⌃], as a terminal says it whole; its old code, 0x1D, reads as ⌃5.
    static let enter = "\r", escape = "\u{1B}", skip = "\u{1B}[93;5u"
    private static let names: [String: String] = ["enter": enter, "return": enter, "⏎": enter, "↵": enter, "esc": escape, "escape": escape, "space": " ",
                                                "⌃]": skip, "^]": skip, "ctrl-]": skip, "ctrl+]": skip]
    /// What the message field's own hints do, never an answer.
    private static let fieldWords = ["send", "queue", "newline", "interrupt", "stop", "edit previous", "insert", "esc", "shortcuts", "again", "browse", "main prompt"]

    private static let writingWords = ["send", "queue", "newline", "interrupt", "stop"]

    /// It leaves without answering: Esc, or ⌃] for a question asked while it works.
    public var leaves: Bool { key == Self.escape || key == Self.skip }
    /// It answers a list: Return or Esc.
    var answers: Bool { key == Self.enter || key == Self.escape }
    /// The same under a list with one picked: a list you're writing in the field has "⏎ send" under it.
    var answersList: Bool { answers && !Self.writingWords.contains { label.lowercased().hasPrefix($0) } }
    /// The same without a list to be sure by: not one of the message field's hints.
    var answersAlone: Bool {
        let l = label.lowercased()
        return answers && !Self.fieldWords.contains { l.hasPrefix($0) || l.contains(" " + $0) }
    }
    /// Worth a button: ticking a box or moving needs the list itself.
    var isPressable: Bool { key != " " && !["toggle", "select", "submit", "submit answer", "interrupt"].contains(label.lowercased()) }

    /// The keys a line names, in its order. Its parts are set apart by "·", "|", wide gaps, commas or "or".
    static func parse(_ line: String) -> [KeyHint] {
        var text = line.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.count < 200 else { return [] }
        for divider in [" · ", " | ", "   ", " • ", ", "] { text = text.replacingOccurrences(of: divider, with: "\u{1}") }
        text = text.replacingOccurrences(of: #" or (?=(esc|enter|[a-z]) )"#, with: "\u{1}", options: [.regularExpression, .caseInsensitive])
        return text.split(separator: "\u{1}").flatMap { part -> [KeyHint] in
            var words = part.split(separator: " ").map(String.init)
            if words.first?.lowercased() == "press" { words.removeFirst() }
            if words.count >= 2, words[0].lowercased() == "any", words[1].lowercased() == "key" { words = ["enter"] + words.dropFirst(2) }
            guard let first = words.first?.lowercased() else { return [] }
            var rest = words.dropFirst()
            if rest.first?.lowercased() == "to" { rest = rest.dropFirst() }
            guard !rest.isEmpty, rest.count <= 7 else { return [] }
            let label = rest.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ".)…"))
            guard label.first?.isLetter == true else { return [] }
            let shown = label.prefix(1).uppercased() + label.dropFirst()
            // "enter/esc confirm": either does.
            let keys = first.split(separator: "/").compactMap { names[String($0)] ?? ($0.count == 1 && $0.first!.isASCII && $0.first!.isLetter ? String($0) : nil) }
            guard keys.count == first.split(separator: "/").count else { return [] }
            // Its line wraps when it's narrow, and what follows would run into it: "skip ⇧→ main prompt".
            return keys.map { KeyHint(key: $0, label: $0 == skip ? "Skip" : shown) }
        }
    }
}
