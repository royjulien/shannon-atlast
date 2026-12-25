import Foundation

/// How the chat holds what you asked and what came of it, without what an AI's app does for itself. Claude Code sums
/// up a long conversation again and again, and tells Claude of each command and agent that ends: in the terminal
/// that's a line each, and a night's work made a page of them.
public enum QuietChat {
    /// A turn as the chat shows it. It may stand for several in the file.
    public struct Row: Identifiable, Equatable, Sendable {
        public var turn: Conversation.Turn
        /// The last of the file's turns it stands for.
        public var last: Int
        /// What woke Claude, when nobody wrote: each thing that ended. Empty when the row before says it.
        public var news: [String] = []
        public var id: Int { turn.id }

        init(_ turn: Conversation.Turn) { self.turn = turn; last = turn.id }

        var ended: Bool { turn.duration != nil || turn.endedAt != nil }
        /// Claude is still at it, if it's at work at all: a turn that ended isn't what it works on now, though
        /// something without a row of its own came after.
        public func isCurrent(_ latest: Int?) -> Bool { last == latest && (last == turn.id || !ended) }
    }

    /// How far you've read: up to this turn's answer that starts at this step (-1: none yet).
    public struct Mark: Equatable, Sendable {
        let turn: Int, step: Int
    }

    /// Everything there is now.
    public static func mark(_ rows: [Row]) -> Mark? {
        rows.last.map { Mark(turn: $0.id, step: $0.turn.answer.isEmpty ? -1 : $0.turn.answerStart) }
    }

    /// The first answer to your last message that came after `read`: the chat stops at its first line, however long
    /// it gets and whatever comes after it, until you scroll on.
    public static func unread(_ rows: [Row], after read: Mark?) -> Row? {
        let section = rows.lastIndex { if case .prompt = $0.turn.kind { true } else { false } } ?? 0
        return rows[section...].first { row in
            guard !row.turn.answer.isEmpty else { return false }
            guard let read else { return true }
            return row.id > read.turn || row.id == read.turn && row.turn.answerStart > read.step
        }
    }

    public static func rows(_ turns: [Conversation.Turn]) -> [Row] {
        var rows: [Row] = []
        for turn in turns {
            switch turn.kind {
            case .compacted where turn.byItself: madeRoom(turn, in: &rows)
            case .notice(Conversation.earlier): rows.append(Row(turn))
            case .notice(let line):
                // Several that ended one after the other are one line, over what Claude did with the first.
                if let last = rows.indices.last, case .notice = rows[last].turn.kind,
                   let head = rows.lastIndex(where: { !$0.news.isEmpty }), rows[head...].allSatisfy({ if case .notice = $0.turn.kind { true } else { false } }) {
                    rows[head].news.append(line)
                    if turn.steps.isEmpty { rows[last].last = turn.id } else { rows.append(Row(turn)) }
                } else {
                    var row = Row(turn)
                    row.news = [line]
                    rows.append(row)
                }
            default: rows.append(Row(turn))
            }
        }
        foldErrors(&rows)
        return rows
    }

    /// How many of these have something to see of their own.
    static func shown(_ turns: some Collection<Conversation.Turn>) -> Int {
        var count = 0, afterNews = false
        for turn in turns {
            let isBare = turn.steps.isEmpty && turn.duration == nil
            if turn.kind == .compacted, turn.byItself, isBare { continue }
            let isNews = if case .notice = turn.kind { true } else { false }
            if isNews, afterNews, isBare { continue }
            afterNews = isNews
            count += 1
        }
        return count
    }

    /// Claude Code summed up what came before by itself. In the middle of the work, the work goes on: one turn, with
    /// one answer at its end. Between two of your messages there's nothing to say.
    private static func madeRoom(_ turn: Conversation.Turn, in rows: inout [Row]) {
        guard let before = rows.indices.last else {
            // Its beginning isn't read yet.
            if !turn.steps.isEmpty || turn.duration != nil { rows.append(Row(turn)) }
            return
        }
        guard !turn.steps.isEmpty else {
            rows[before].last = turn.id
            if !rows[before].ended { rows[before].turn.duration = turn.duration; rows[before].turn.endedAt = turn.endedAt }
            return
        }
        guard !rows[before].ended else { rows.append(Row(turn)); return }
        rows[before].turn.steps += [.notice(madeRoom)] + turn.steps
        rows[before].turn.duration = turn.duration
        rows[before].turn.endedAt = turn.endedAt
        rows[before].last = turn.id
    }

    /// A connection lost, then found again: what Claude did since says so, and the error is one of the steps. The one
    /// it stopped at stays.
    private static func foldErrors(_ rows: inout [Row]) {
        var wentOn = false
        for r in rows.indices.reversed() {
            // Your message that got nothing else: that's what came of it.
            if case .prompt = rows[r].turn.kind, !rows[r].turn.steps.contains(where: { switch $0 { case .text, .tool: true; default: false } }) { continue }
            for s in rows[r].turn.steps.indices.reversed() {
                switch rows[r].turn.steps[s] {
                case .text, .tool: wentOn = true
                case .note(let text, true) where text.hasPrefix(error):
                    let said = text.dropFirst(error.count).trimmingCharacters(in: .whitespaces)
                    guard wentOn else {
                        // In words, when there are any.
                        if said.first?.isUppercase == true { rows[r].turn.steps[s] = .note(said, isError: true) }
                        continue
                    }
                    // Before the answer, which it would otherwise cut in two.
                    let answer = rows[r].turn.answerStart
                    rows[r].turn.steps.remove(at: s)
                    rows[r].turn.steps.insert(.notice(text), at: min(s, answer))
                default: break
                }
            }
        }
    }

    private static let error = "API Error:"
    static let madeRoom = "Summed up what came before, to make room"

    // MARK: What ended in the background

    /// Claude Code's line about it in a few plain words: `Command "Build the app" finished`. `about` is what Claude
    /// said the command was for; without it, its name is the command itself, which says nothing to most.
    static func words(for summary: String, about: String? = nil) -> String {
        let name = quoted(summary)
        func named(_ kind: String, _ other: String) -> String {
            guard let said = about ?? name.flatMap({ isCommand($0) ? nil : $0 }), !said.isEmpty else { return other }
            return "\(kind) \"\(short(said, 60))\""
        }
        if summary.hasPrefix("Background command") || summary.hasPrefix("Background shell command") {
            let what = named("Command", "A command")
            if summary.contains("didn't finish before") { return what + " was cut off when the chat was closed" }
            if summary.contains("time limit") { return what + " ran too long and was stopped" }
            if summary.contains("\" was stopped") || summary.contains("\" was killed") { return what + " was stopped" }
            return what + (summary.contains("\" failed") ? " failed" : " finished")
        }
        if let count = summary.wholeMatch(of: /(\d+) background shell command task.*/.dotMatchesNewlines())?.1 {
            return "\(count) commands were cut off when the chat was closed"
        }
        if summary.hasPrefix("Dynamic workflow"), summary.hasSuffix("completed") { return named("Workflow", "A workflow") + " finished" }
        if summary.hasPrefix("Monitor event"), let name { return "News from \"\(short(name, 60))\"" }
        if summary.hasPrefix("Monitor \""), summary.hasSuffix("stream ended"), let name { return "Stopped watching \"\(short(name, 60))\"" }
        // A step of a connected app that went on by itself: "MCP task k3f (atlast/run) completed."
        if let step = summary.wholeMatch(of: /MCP task \S+ \(([^\/]+)\/([^)]+)\) (.+?)\.?/.dotMatchesNewlines()) {
            if step.1 == "atlast", step.2 == "request_user" { return "Your answer came in" }
            let place = step.1 == "atlast" ? "the browser" : StepWords.app(of: "mcp__\(step.1)__\(step.2)") ?? "an app"
            return "A step in \(place) " + (step.3 == "completed" ? "finished" : step.3.hasPrefix("failed") ? "failed" : "was stopped")
        }
        let line = summary.split(separator: "\n").first.map(String.init) ?? ""
        return line.isEmpty ? "Something in the background finished" : short(line, 100)
    }

    /// Several that ended one after the other, in one line.
    public static func oneLine(_ lines: [String]) -> String {
        guard lines.count > 1 else { return lines.first ?? "" }
        for kind in ["agent", "command"] where lines.allSatisfy({ isAbout(kind, $0) }) {
            let trouble = lines.filter(isTrouble).count
            return "\(lines.count) \(kind)s " + (trouble == 0 ? "finished" : trouble == lines.count ? "failed" : "ended, \(trouble) failed")
        }
        var each: [String] = []
        for line in lines where !each.contains(line) { each.append(line) }
        // What went wrong first.
        let first = each.first(where: isTrouble) ?? each[0]
        return each.count == 1 ? first : "\(first), and \(each.count - 1) more"
    }

    /// `Command "Build it" failed` and `A command finished` are both about a command.
    private static func isAbout(_ kind: String, _ line: String) -> Bool {
        let line = line.lowercased(), ended = line.hasSuffix(" finished") || line.hasSuffix(" failed")
        return ended && (line.hasPrefix(kind + " \"") || line.hasPrefix("a \(kind) ") || line.hasPrefix("an \(kind) "))
    }

    /// Something in it went wrong.
    public static func isTrouble(_ line: String) -> Bool {
        [" failed", " was stopped", " were cut off when the chat was closed", " was cut off when the chat was closed"].contains { line.hasSuffix($0) }
    }

    private static func quoted(_ text: String) -> String? {
        guard let open = text.firstIndex(of: "\""), let close = text.lastIndex(of: "\""), open < close else { return nil }
        return String(text[text.index(after: open)..<close])
    }

    /// `cd /a && npm test`, and not "Build the app".
    private static func isCommand(_ name: String) -> Bool {
        name.contains { "/|;$`\\=<>{}".contains($0) } || name.contains("&&") || name.contains(" -") || !name.contains(" ")
            || name.first?.isLowercase == true
    }

    private static func short(_ text: String, _ most: Int) -> String {
        let one = text.replacingOccurrences(of: "\n", with: " ")
        return one.count > most ? one.prefix(most - 1).trimmingCharacters(in: .whitespaces) + "…" : one
    }
}
