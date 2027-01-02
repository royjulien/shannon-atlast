import Foundation

/// What an AI's open dialog asks, in a line: to allow something, or to pick an answer. Read off its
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
    /// What else the box says above its answers, so none of it goes unseen.
    public let note: String?
    /// It asks to run a command, `subject`.
    public let runs: Bool
    /// The option Claude's cursor is on, where the arrows start from. 0: none, each has its own letter.
    public let current: Int

    public var isPermission: Bool { allow != nil && refuse != nil }
    /// Another AI asks to use a tool (Shannon's browser, another app), `subject`.
    public var usesTool: Bool { fromAnother && isPermission && !runs && subject != nil }
    /// A yes or no said in full here: a command, or a tool.
    public var isPlain: Bool { isPermission && (runs || usesTool) }
    /// Several can be ticked, then sent together.
    public var picksSeveral: Bool { options.contains { $0.ticked != nil } }
    /// The other ways to say yes: not asking again, another mode.
    public var alsoAllow: [DialogOption] { options.filter { $0.submits && Self.word($0.label) != "no" && $0.number != allow?.number && $0.number != refuse?.number } }
    /// Only a letter answers it: the arrows find nothing to move, and Return would say yes by itself.
    public var isKeyed: Bool { options.contains { $0.key != nil } }
    /// The one that takes your own words.
    public var ownWords: DialogOption? { options.first { !$0.submits } }
    /// Nothing to pick: only your own words answer it.
    public var wordsOnly: Bool { options.isEmpty }
    /// Typing answers it: with the option for your own words, or by not allowing it and saying what to do instead.
    public var takesWords: Bool { ownWords != nil || isPermission || wordsOnly }
    /// The same question, wherever Claude's cursor is in it.
    public func isSame(as other: ClaudeAsk) -> Bool {
        title == other.title && subject == other.subject && options.map(\.label) == other.options.map(\.label)
    }
    /// What it asks, in plain words: what the command is for when that's said ("Put the winter sale live?"),
    /// else what it wants to do ("Edit total.ts?").
    public var question: String {
        guard isPermission else { return title }
        if let purpose { return purpose + "?" }
        guard let subject, let wants = title.range(of: " wants to ") else { return title }
        if usesTool { return title }
        // A command nobody explained: its own first word says little, so it's shown under the question instead.
        if runs { return title[..<wants.lowerBound] + " wants to run a command" }
        let verb = title[wants.upperBound...]
        return "\(verb.prefix(1).uppercased())\(verb.dropFirst()) \((subject as NSString).lastPathComponent)?"
    }
    /// What it means, under the question, when that isn't the question itself.
    public var meaning: String? { purpose == nil ? reason : nil }
    /// All there is to say under the question: what it means, then what else its box says.
    public var about: String? { [meaning, note].compactMap { $0 }.joined(separator: "\n\n").nonEmpty }
    /// What the yes says: the question again when it's short, so the button repeats it.
    public var yes: String {
        if let purpose, purpose.count <= 26 { return purpose }
        guard purpose == nil, !isPlain, let wants = title.range(of: " wants to "), subject != nil else { return "Yes, do it" }
        let verb = title[wants.upperBound...]
        return verb.count > 12 ? "Yes, do it" : "\(verb.prefix(1).uppercased())\(verb.dropFirst()) it"
    }
    /// The reason, when it reads as one: a line, without the period.
    private var purpose: String? {
        guard let reason, !reason.contains("\n"), reason.count <= 90 else { return nil }
        let words = reason.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        return words.isEmpty ? nil : words.prefix(1).uppercased() + words.dropFirst()
    }

    /// Simple enough to show as the app's own question: a command to allow, or one answer to pick. A diff, a
    /// list to tick or a panel shows as Claude draws it.
    public var isSimple: Bool {
        if isPermission, !runs, !fromAnother { return false }
        return options.count <= 8 && (note?.count ?? 0) <= 600
            && !options.contains { o in ["[", "☐", "☑", "✔", "◯", "◉"].contains { o.label.hasPrefix($0) } }
    }
    /// Another AI's, not Claude Code's.
    private let fromAnother: Bool

    /// Nil when the box has no numbered options to pick, and no line to write an answer on.
    public init?(rows drawn: [String], by ai: AIProvider = .claude) {
        // Not answers to pick from: a box to tick about your chats, and where its keys are.
        if ai == .antigravity, AntigravityStart(onScreen: drawn) != nil { return nil }
        let rows = ai == .claude ? drawn : drawn.map { AIScreen.plain($0, by: ai) }
        let parsed = DialogOption.parse(drawn, by: ai)
        fromAnother = ai != .claude
        var options: [DialogOption] = []
        for option in parsed.compactMap({ $0 }) where !options.contains(where: { $0.number == option.number }) { options.append(option) }
        guard let first = parsed.firstIndex(where: { $0 != nil }) ?? (ai == .openai ? AIScreen.answerLine(rows) : nil) else { return nil }
        guard options.isEmpty || options.contains(where: { $0.selected || $0.key != nil }) else { return nil }
        current = options.first(where: \.selected)?.number ?? 0
        self.options = options
        var details: [Int: String] = [:]
        for (row, option) in zip(rows, parsed) {
            guard let option, option.key == nil else { continue }
            if row.firstMatch(of: /^\s*(❯\s*)?\d+\.\s/) != nil { details[option.number] = option.detail; continue }
            let text = row.trimmingCharacters(in: .whitespaces)
            // A list without numbers: the row is its answer.
            if ai == .antigravity, option.label.contains(text.replacing(/^[❯>]\s*/, with: "")) { continue }
            // The rest of a label over several lines, or of what it means: already in it.
            if ai == .openai, option.detail != nil || option.label.contains(text.replacing(/\s*\((?:[a-z]|esc|enter)\)$/, with: "")) { continue }
            details[option.number] = details[option.number].map { $0 + " " + text } ?? text
        }
        self.details = details
        // A row can keep the end of an older one after a gap (the terminal was just resized).
        let clean = rows[..<first].map { row in
            let text = row.trimmingCharacters(in: .whitespaces)
            return text.range(of: "     ").map { String(text[..<$0.lowerBound]) } ?? text
        }
        if ai == .antigravity, let trust = AntigravityTrust(rows: drawn) {
            (allow, refuse, title, subject, reason, note, runs) = (nil, nil, AntigravityTrust.asks, nil, nil, AntigravityTrust.means + "\n\n" + trust.folder, false)
            return
        }
        if ai != .claude {
            let last = parsed.lastIndex { $0 != nil } ?? rows.count - 1
            (allow, refuse, title, subject, reason, note, runs) = Self.another(ai, clean, options, under: Self.under(rows[(last + 1)...]))
            return
        }
        // A long question goes over several lines: all of them, up to the empty one above.
        let paragraphs = Self.paragraphs(clean.map { AIScreen.undrawn(Self.unbarred($0)) })
        let question = paragraphs.last?.joined(separator: " ") ?? "Claude is asking you something"
        // Its tabs ("← ☐ Color ✔ Submit →") and its box's name aren't words to read.
        let others = paragraphs.dropLast().filter { p in !(p.count == 1 && (p[0].count < 30 || p[0].contains("☐") || p[0].contains("☒"))) }

        // With a place for your own words it's a question of Claude's, also when its answers start with yes and no:
        // taken for a permission, only its last line was shown.
        let yes = options.first { Self.word($0.label) == "yes" }, no = options.last { Self.word($0.label) == "no" }
        guard let yes, let no, options.allSatisfy(\.submits) else {
            (allow, refuse, title, subject, reason, runs) = (nil, nil, question, nil, nil, false)
            note = others.isEmpty ? nil : others.map { $0.joined(separator: " ") }.joined(separator: "\n\n")
            return
        }
        (allow, refuse) = (yes, no)
        let last = clean.last { !$0.isEmpty && !Self.isRule($0) } ?? question
        if let i = clean.firstIndex(where: { $0.lowercased().hasPrefix("bash command") }), let command = Self.command(in: rows[(i + 1)..<first]) {
            (title, subject, runs) = ("Claude wants to run", command, true)
            note = Self.warnings(under: clean[(i + 1)...])
            // What it's for is over the command's box; a command nobody explained has only the box.
            let over = clean[(i + 1)...].drop { $0.isEmpty }.prefix { !$0.isEmpty && !Self.isRule($0) && !(Self.bars + "|").contains($0.prefix(1)) }.joined(separator: " ")
            reason = over.isEmpty || command.hasPrefix(over) || over.hasPrefix(command) ? nil : over
        } else if let m = last.firstMatch(of: /^Do you want to (make this edit to|edit|create|overwrite|write to|read|delete|allow reading from) (.+?)\?$/) {
            let verb = String(m.1)
            // The question has the file's name, the box's second line where it is.
            let name = String(m.2), path = clean.first { $0.contains("/") && ($0 as NSString).lastPathComponent == (name as NSString).lastPathComponent }
            (title, subject) = ("Claude wants to " + (verb == "make this edit to" ? "edit" : verb == "allow reading from" ? "read" : verb), path ?? name)
            (reason, runs, note) = (nil, false, nil)
        } else if clean.contains("Tool use"), let m = clean.compactMap({ $0.firstMatch(of: /^(.+?) - [\w-]+\s*\(/) }).first {
            // "shop - publish_page(…) (MCP)": which app it is. What it does there is in the box.
            (title, subject, reason, runs, note) = ("Claude wants to use \(m.1)", nil, nil, false, nil)
        } else {
            (title, subject, reason, runs, note) = (last, nil, nil, false, nil)
        }
    }

    /// Another AI's question: "Would you like to run the following command?" over the command after a "$", a
    /// question with its answers, or a notice with what to do about it ("Update available · 0.179.0 → 0.180.0").
    private static func another(_ ai: AIProvider, _ lines: [String], _ options: [DialogOption], under: [String])
        -> (DialogOption?, DialogOption?, String, String?, String?, String?, Bool) {
        // How far through its questions it is, and where a command runs when that's here, say nothing.
        if ai == .antigravity { return antigravity(ai, lines, options) }
        let clutter = /^(Field \d+\/\d+.*|Question \d+\/\d+.*|Environment: local|\d+ of \d+)$/
        var blocks = paragraphs(lines.map { $0.firstMatch(of: clutter) != nil ? "" : $0 })
        // (By letters, "No" is "No, quit": not a place for words on what to do instead.)
        let yes = options.first { word($0.label) == "yes" && $0.key == nil }, no = options.last { word($0.label) == "no" && $0.key == nil }
        let permission = yes != nil && no != nil
        var command: String?, reason: String?
        if let i = blocks.firstIndex(where: { $0[0].hasPrefix("$ ") }) {
            command = blocks.remove(at: i).joined(separator: "\n").dropFirst(2).trimmingCharacters(in: .whitespaces)
        }
        blocks = blocks.map { $0.map(AIScreen.undrawn).filter { !$0.isEmpty } }.filter { !$0.isEmpty }
        if let i = blocks.firstIndex(where: { $0[0].hasPrefix("Reason: ") }) {
            reason = String(blocks.remove(at: i).joined(separator: " ").dropFirst("Reason: ".count))
        }
        if permission, let command, let i = blocks.firstIndex(where: { $0.joined(separator: " ").localizedCaseInsensitiveContains("run the following command") }) {
            blocks.remove(at: i)
            var about = reason.map { [$0] } ?? []
            about += blocks.map { $0.joined(separator: " ") }
            return (yes, no, "\(ai.name) wants to run", command, about.joined(separator: "\n").nonEmpty, nil, true)
        }
        // The line that asks, else the first: a notice's own title.
        var title = "\(ai.name) is asking you something"
        // (What it's about can end in a "?" too: "Description: command failed; retry without sandbox?")
        let asks = blocks.firstIndex { ai.knownWords($0) != nil } ?? blocks.lastIndex { $0.contains { $0.contains("?") && !$0.contains("://") } }
        // A welcome over it isn't what it asks.
        let first = blocks.count > 1 && blocks[0][0].hasPrefix("Welcome to ") ? 1 : blocks.indices.first
        if let i = asks ?? first {
            var block = blocks[i]
            let whole = block.joined(separator: " ")
            if asks != nil, whole.count <= 200, whole.hasSuffix("?") {
                title = whole
                block = []
            } else if asks != nil, let mark = whole.range(of: "?") {
                // "Trust this folder? Codex can read, edit…": the question, then the rest of what it says.
                let before = whole[..<mark.upperBound]
                let start = before.range(of: ". ", options: .backwards)?.upperBound ?? before.startIndex
                title = String(before[start...])
                let rest = whole[..<start] + whole[mark.upperBound...].drop { $0 == " " }
                block = rest.isEmpty ? [] : [String(rest)]
            } else {
                title = block.removeFirst()
            }
            blocks[i] = block
        }
        if ai == .google, title.hasPrefix(GeminiSignIn.itsWords) { title = GeminiSignIn.asks }
        var words: [String] = []
        if let command { words.append("$ " + command) }
        if let reason { words.append(reason) }
        for block in blocks where !block.isEmpty {
            // A few short lines are a list ("Calendar: primary"); longer ones are a sentence that was wrapped.
            let short = block.count <= 4 && block.allSatisfy { $0.count < 60 && $0.contains(": ") }
            words.append(block.joined(separator: short ? "\n" : " "))
        }
        words += under
        return (yes, no, title, nil, nil, words.joined(separator: "\n\n").nonEmpty, false)
    }

    /// "Requesting permission for:" over the command, a file with what goes in it, a connector's tool, or a question.
    private static func antigravity(_ ai: AIProvider, _ lines: [String], _ options: [DialogOption])
        -> (DialogOption?, DialogOption?, String, String?, String?, String?, Bool) {
        let asked = lines.map { $0.replacing(#/^Question \d+/\d+: /#, with: "") }
        var blocks = paragraphs(asked.map(AIScreen.undrawn))
        let isQuestion = asked != lines
        // ("No, exit" quits it: not a place for words on what to do instead.)
        let yes = isQuestion ? nil : options.first { word($0.label) == "yes" }
        let no = isQuestion ? nil : options.first { word($0.label) == "no" && !$0.label.hasSuffix("exit") }
        if yes != nil, no != nil, let i = blocks.firstIndex(where: { $0[0].hasPrefix("Requesting permission for:") }) {
            // All up to the question: a command can have empty lines.
            let from = asked.firstIndex { $0.hasPrefix("Requesting permission for:") } ?? 0
            let to = asked.lastIndex { $0 == "Run this command?" } ?? asked.count
            let command = ([String(asked[from].dropFirst("Requesting permission for:".count))] + asked[(from + 1)..<max(from + 1, to)]).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let over = blocks[..<i].map { $0.joined(separator: " ") }.joined(separator: "\n\n").nonEmpty
            if !command.isEmpty { return (yes, no, "\(ai.name) wants to run", command, over, nil, true) }
        }
        // "atlast/tabs_list", and whether it may: whose tool it is, then which.
        if yes != nil, no != nil, blocks.count > 1, blocks.last == ["Allow calling this tool?"], let m = blocks[blocks.count - 2].joined().wholeMatch(of: /([^\/\s]+)\/(\S+)/) {
            let over = blocks.dropLast(2).map { $0.joined(separator: " ") }.joined(separator: "\n\n").nonEmpty
            return (yes, no, "\(ai.name) wants to use " + (m.1 == "atlast" ? "the browser" : String(m.1)), String(m.2), over, nil, false)
        }
        var title = "\(ai.name) is asking you something"
        // A question is the first thing in its box; what it needs a yes for comes before it asks.
        let last = blocks.lastIndex { $0.joined(separator: " ").hasSuffix("?") }
        if let i = isQuestion ? blocks.indices.first : last ?? blocks.indices.last { title = blocks.remove(at: i).joined(separator: " ") }
        let note = blocks.map { block in
            // A path broken over two lines is one; what goes in a file stays in its lines.
            block[0].hasPrefix("/") && block.count <= 3 && block.dropFirst().allSatisfy { !$0.contains(" ") } ? block.joined() : block.joined(separator: block.contains { $0.contains(#/^\d+\s/#) } ? "\n" : " ")
        }
        return (yes, no, title, nil, nil, note.joined(separator: "\n\n").nonEmpty, false)
    }

    /// What another AI says under its answers: that the last one didn't work ("Failed to sign in. Message: …"). Not
    /// its keys, nor how to use its list.
    private static func under(_ rows: ArraySlice<String>) -> [String] {
        let lines = rows.map { row -> String in
            let text = AIScreen.undrawn(row).trimmingCharacters(in: .whitespaces)
            let isHelp = !KeyHint.parse(row).isEmpty || text.contains(#/^\(Use .+\)$|^option \d+/\d+|^[↑↓▲▼ ]+$|^Press /#)
            return isHelp ? "" : text
        }
        // One line alone is a program's name or a hint; a problem says so, in a sentence.
        return paragraphs(lines).map { $0.joined(separator: " ") }.filter { $0.count >= 24 && $0.contains(" ") && !$0.hasPrefix("Terms of Service") && !$0.hasPrefix("https://") }
    }

    /// The bars Claude draws down the left of a command or a long question.
    private static let bars = "│┃▏▎"
    private static func unbarred(_ line: String) -> String {
        guard let first = line.first, bars.contains(first) else { return line }
        return line.dropFirst().trimmingCharacters(in: .whitespaces)
    }

    /// The lines, in blocks set apart by empty ones and rules.
    private static func paragraphs(_ lines: [String]) -> [[String]] {
        lines.split { $0.isEmpty || isRule($0) }.map(Array.init)
    }

    /// The command in its box: between two dashed rules with a bar at their left, or (older boxes) the first line.
    private static func command(in rows: ArraySlice<String>) -> String? {
        let lines = rows.map { $0.trimmingCharacters(in: .whitespaces) }
        if let top = lines.firstIndex(where: isRule), let bottom = lines[(top + 1)...].firstIndex(where: isRule) {
            let inside = lines[(top + 1)..<bottom].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: bars + "|").union(.whitespaces)) }
            let text = inside.filter { !$0.isEmpty }.joined(separator: " ")
            if !text.isEmpty { return text }
        }
        // The last one above the options is the question itself.
        let words = lines.filter { !$0.isEmpty && !isRule($0) }
        return words.count > 1 ? words[0] : nil
    }

    /// What it says between the command's box and the question: why it asks, and that it stops waiting in a while.
    private static func warnings(under lines: ArraySlice<String>) -> String? {
        let rules = lines.indices.filter { isRule(lines[$0]) }
        guard rules.count >= 2 else { return nil }
        var blocks: [[String]] = [[]]
        for line in lines[(rules[1] + 1)...] {
            let text = line.trimmingCharacters(in: CharacterSet(charactersIn: "│┃▏▎|⚠\u{FE0E}\u{FE0F}").union(.whitespaces))
            if text.isEmpty || line.hasPrefix("⚠") { blocks.append([]) }
            if !text.isEmpty { blocks[blocks.count - 1].append(text) }
        }
        // The last is the question. That it needs a yes is what the question says.
        let said = blocks.filter { !$0.isEmpty }.dropLast().map { $0.joined(separator: " ") }.filter { $0 != "This command requires approval" }
        return said.joined(separator: "\n\n").nonEmpty
    }

    private static func word(_ label: String) -> String { label.lowercased().prefix { $0.isLetter }.description }
    private static func isRule(_ line: String) -> Bool { line.count > 3 && (line.allSatisfy { "─╌▔━-".contains($0) } || AIScreen.isDrawing(line)) }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
