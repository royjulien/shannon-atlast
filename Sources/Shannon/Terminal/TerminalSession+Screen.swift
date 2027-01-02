import AppKit
import ShannonCore
import SwiftTerm
import SwiftUI

/// What the AI in a terminal shows there and says nowhere else: its message field, its questions, its panels.
extension TerminalSession {
    /// What's remembered of the screen from one look to the next.
    struct ScreenNotes {
        fileprivate var screen: (of: [Int], rows: [String])?
        /// What has stood where the AI's message field should be, looked at once a second.
        var covered = CoveredField()
        fileprivate var dialog: (dialog: OpenDialog?, waiting: Bool, at: Date)?
        /// How often ChatGPT's folded questions were opened in a row.
        fileprivate var openings = 0
        fileprivate var colorsPassed = 0
    }

    /// The screen as text, top to bottom. Read again only once something was drawn, or it was resized:
    /// every chat's is looked at each second, and most are still. Always the program's own screen, wherever you've
    /// scrolled to.
    func screenRows() -> [String] {
        let t = view.getTerminal(), now = [view.writes, t.cols, t.rows]
        if let last = notes.screen, last.of == now { return last.rows }
        let rows = t.liveLines().map { $0?.words ?? "" }
        notes.screen = (now, rows)
        return rows
    }

    /// How many "[Image #N]" Claude Code's message box holds: a pasted picture's path becomes one once Claude has
    /// read the file. Nil when the box isn't on screen.
    func pastedImageCount() -> Int? {
        let lines = screenRows()
        // The box: from the "❯" line under a rule, to the next rule.
        guard let start = lines.indices.reversed().first(where: { i in
            i > 0 && lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("❯") && lines[i - 1].contains("──")
        }) else { return nil }
        let end = lines[start...].firstIndex { $0.contains("──") } ?? lines.count
        return lines[start..<end].joined(separator: "\n").components(separatedBy: "[Image").count - 1
    }

    /// What Claude Code suggests you say, in grey in its empty message box.
    func promptSuggestion() -> String? {
        let rows = screenRows()
        guard let box = AIScreen.claudeField(rows) else { return nil }
        let line = rows[box].trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("❯") else { return nil }
        let text = line.dropFirst().trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    /// Whether the AI's message field is on screen. Its dialogs (pickers, panels, `/btw`'s answer) take its place.
    var showsField: Bool { AIScreen.read(screenRows(), by: agent?.ai ?? .claude).state == .field }

    /// Another AI can be written to: its field is up. Over anything else the Return would answer that: Grok's
    /// first question, whether you trust the folder, took a message for a yes.
    var takesMessage: Bool { agent?.ai == nil || showsField }

    /// What the AI's screen shows. While it loads there's only the command that started it: nothing of its own yet.
    func read(_ rows: [String], by ai: AIProvider) -> AIScreen {
        let screen = AIScreen.read(rows, by: ai)
        guard screen.state == .other, !notes.covered.fieldSeen,
              AIScreen.isOnlyStarted(rows, arguments: ai == .claude ? claude.arguments : otherAI.arguments) else { return screen }
        return AIScreen(.blank)
    }

    /// The word Claude Code's spinner shows while it works ("Cogitating…"), read off the
    /// screen above its message box, so Chat knows it started before its files say so.
    func claudeActivity() -> String? {
        if agent?.ai != nil { return nil }
        let rows = screenRows()
        let spinners: Set<Character> = ["·", "✢", "✳", "✶", "✻", "✽", "*", "∗"]
        // The message box's top rule: the spinner sits a few rows above it.
        guard let box = AIScreen.claudeField(rows) else { return nil }
        for row in stride(from: box - 2, through: max(0, box - 14), by: -1) {
            let trimmed = rows[row].trimmingCharacters(in: .whitespaces)
            guard let first = trimmed.first, spinners.contains(first),
                  let dots = trimmed.firstIndex(of: "…") else { continue }
            let word = trimmed[trimmed.index(after: trimmed.startIndex)...dots].trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty, word.count < 40 else { continue }
            return word
        }
        return nil
    }

    /// What an AI shows in place of its message field, for Chat to show too.
    struct OpenDialog: Equatable {
        let ai: AIProvider
        /// The rows as drawn, with their colors, and as text.
        let rows: [AttributedString]
        let text: [String]
        /// Keys it says you can press.
        let keys: [KeyHint]
        /// A panel you opened yourself (Claude's /model, /config).
        var isPanel = false
        /// Not a question Shannon recognises: whatever is there.
        var isOther = false
        /// It's updating itself: nothing to answer.
        var isUpdating = false

        /// It as a question with numbered answers. Asked for several times a second by whatever shows it, so
        /// the last few are kept: a box is only read again once it says something else.
        @MainActor var ask: ClaudeAsk? {
            let box = Box(ai: ai, text: text)
            if let known = Self.read.first(where: { $0.box == box }) { return known.ask }
            let ask = ClaudeAsk(rows: text, by: ai)
            Self.read.insert((box, ask), at: 0)
            if Self.read.count > 12 { Self.read.removeLast() }
            return ask
        }
        private struct Box: Equatable { let ai: AIProvider, text: [String] }
        @MainActor private static var read: [(box: Box, ask: ClaudeAsk?)] = []
        /// Gemini's sign-in, which has a card of its own.
        @MainActor var geminiSignIn: GeminiSignIn? { ai == .google ? GeminiSignIn(rows: text, by: ai) : nil }
        /// Antigravity's first question, before it has ever run, and the one about a folder: with cards of their own too.
        var terms: AntigravityStart.Terms? { if ai == .antigravity, case .terms(let terms)? = AntigravityStart(onScreen: text) { terms } else { nil } }
        var trust: AntigravityTrust? { ai == .antigravity ? AntigravityTrust(rows: text) : nil }
        /// The same, when it's simple enough to show as the app's own; a panel shows as it's drawn.
        @MainActor var simpleAsk: ClaudeAsk? { isPanel ? nil : ask.flatMap { $0.isSimple ? $0 : nil } }
    }

    /// The AI's open dialog: a question, a panel (pickers, `/btw`), or anything else that stands where its
    /// message field should be. Nil while the field shows. `waiting`: it says it waits for you (or you must
    /// not write to it now), so whatever is there counts at once; else it must have been there a moment.
    ///
    /// While the screen is being drawn it's what it was just before: Claude counts down in some of its questions and
    /// draws them again every second, and half a question was shown as "Claude shows this". `now`: as it is this
    /// moment, to answer it.
    func openDialog(waiting: Bool, now: Bool = false) -> OpenDialog? {
        if !now, let last = notes.dialog, last.waiting == waiting, view.isDrawing, Date().timeIntervalSince(last.at) < 1.5 { return last.dialog }
        let dialog = readDialog(waiting: waiting)
        if !now || !view.isDrawing { notes.dialog = (dialog, waiting, Date()) }
        return dialog
    }

    /// Once its screen is whole, or after a moment.
    func drawn() async {
        for _ in 0..<30 where view.isDrawing { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func readDialog(waiting: Bool) -> OpenDialog? {
        let ai = agent?.ai ?? .claude
        let t = view.getTerminal()
        let lines = t.liveLines()
        let text = lines.map { $0?.words ?? "" }
        let screen = read(text, by: ai)
        let updating = screen.state == .other && ai.isUpdating(onScreen: text)
        switch screen.state {
        case .field, .blank: return nil
        case .panel, .question: break
        case .other:
            guard !screen.rows.isEmpty else { return nil }
            if updating || (ai == .claude ? waiting : ai.question(onScreen: text) != nil) { break }
            guard notes.covered.shows() else { return nil }
        }
        return OpenDialog(ai: ai, rows: screen.rows.map { lines[$0].map(Self.attributed) ?? AttributedString() },
                          text: Array(text[screen.rows]), keys: screen.keys,
                          isPanel: screen.state == .panel, isOther: screen.state == .other, isUpdating: updating)
    }

    /// Its message field still has what you sent, or that's nowhere on its screen.
    func holds(_ sent: String) -> Bool { AIScreen.holds(screenRows(), by: agent?.ai ?? .claude, sent) }
    func shows(_ sent: String) -> Bool { AIScreen.shows(screenRows(), by: agent?.ai ?? .claude, sent) }
    /// No message has reached it yet, as far as its screen says.
    var isNewChat: Bool { AIScreen.isNewChat(screenRows(), by: agent?.ai ?? .claude) }

    /// What the terminal shows under your last message, for when the conversation has no answer to show. Not what
    /// it had said before, which the conversation has.
    func lastSaid(to sent: String?, before conversation: [String]) -> OpenDialog? {
        let ai = agent?.ai ?? .claude
        let t = view.getTerminal()
        let lines = t.liveLines()
        let text = lines.map { $0?.words ?? "" }
        guard let rows = AIScreen.said(text, by: ai, sent: sent), !AIScreen.repeats(Array(text[rows]), conversation) else { return nil }
        return OpenDialog(ai: ai, rows: rows.map { lines[$0].map(Self.attributed) ?? AttributedString() }, text: Array(text[rows]), keys: [], isOther: true)
    }

    /// Notes what stands in the field's place, and marks an AI that waits there as waiting: what isn't in its
    /// own files (an update to install, a session to pick up from a summary) is only on its screen.
    func noteField(_ agent: inout AgentSnapshot?) {
        guard let now = agent else { return }
        let ai = now.ai ?? .claude
        let rows = screenRows()
        noteFoldedQuestions(&agent, rows, ai)
        if passColors(rows, ai) { return }
        if now.status == .waiting, isPutOff(now.waitingFor) { // left for later: quiet until you take it up again
            agent?.status = .idle
            agent?.waitingFor = nil
            return
        }
        makeRoom(rows, ai)
        let screen = read(rows, by: ai)
        // Working, Claude redraws its whole screen: a moment without its box says nothing. Nor that it has had one:
        // opening an earlier chat, it says it works before it draws anything.
        let state = now.status == .busy && screen.state == .other ? .blank : screen.state
        notes.covered.note(state, rows[screen.rows])
        if ai == .claude { agent?.starts = claude.starts(now, rows: rows, fieldIsUp: screen.state == .field) }
        guard now.status == .idle else { return }
        if state == .other, ai.isUpdating(onScreen: rows) { agent?.status = .busy; return }
        if state == .question || (state == .other && notes.covered.waits()) {
            let asked = ai == .claude ? nil : ai.question(onScreen: rows)
            if isPutOff(asked) { return } // left for later: quiet until you take it up again
            agent?.status = .waiting
            agent?.waitingFor = asked
        }
    }

    /// Claude leaves out the top of a question taller than its terminal ("↑ 9 more lines"): what it wants to run.
    /// While nobody looks at that terminal it gets the rows it lacks, and Claude draws all of it. Shown again,
    /// the terminal takes the size of its place.
    private func makeRoom(_ rows: [String], _ ai: AIProvider) {
        guard ai == .claude, let missing = AIScreen.linesLeftOut(rows), view.isHidden || view.superview == nil, rows.count > 0 else { return }
        let wanted = min(rows.count + missing + 2, 160)
        guard wanted > rows.count else { return }
        view.setFrameSize(NSSize(width: view.frame.width, height: (view.frame.height / CGFloat(rows.count) * CGFloat(wanted)).rounded(.up)))
    }

    /// ChatGPT asked while it goes on working, and its terminal only says "2 questions": opened, they're a question
    /// like any other. In the terminal you open them yourself; there, and if it won't open, the chat needs you.
    private func noteFoldedQuestions(_ agent: inout AgentSnapshot?, _ rows: [String], _ ai: AIProvider) {
        guard AIScreen.foldsQuestions(rows, by: ai) else { notes.openings = 0; return }
        if notes.openings < 4, mayOpenQuestions() {
            notes.openings += 1
            view.send(txt: AIScreen.openQuestions)
            return
        }
        agent?.status = .waiting
        agent?.waitingFor = "something, while it works"
    }

    /// Antigravity's very first screen asks for the colors of a terminal. In Chat there's none to color: its own are kept, as they're
    /// picked already. In the terminal you choose. True while that's being done.
    private func passColors(_ rows: [String], _ ai: AIProvider) -> Bool {
        guard ai == .antigravity, AntigravityStart(onScreen: rows) == .colors else { notes.colorsPassed = 0; return false }
        guard notes.colorsPassed < 4, mayOpenQuestions() else { return false }
        notes.colorsPassed += 1
        view.send(txt: "\r")
        return true
    }

    private static func attributed(_ line: BufferLine) -> AttributedString {
        var out = AttributedString()
        var run = ""
        var runAttribute: Attribute?
        func flush() {
            guard let a = runAttribute, !run.isEmpty else { return }
            var piece = AttributedString(run)
            let inverse = a.style.contains(.inverse)
            var fg = color(inverse ? a.bg : a.fg) ?? (inverse ? Theme.terminal : Theme.text)
            if a.style.contains(.dim) { fg = fg.withAlphaComponent(0.6) }
            piece.swiftUI.foregroundColor = SwiftUI.Color(nsColor: fg)
            if let bg = color(inverse ? a.fg : a.bg) ?? (inverse ? Theme.text : nil) {
                piece.swiftUI.backgroundColor = SwiftUI.Color(nsColor: bg)
            }
            if a.style.contains(.bold) { piece.inlinePresentationIntent = .stronglyEmphasized }
            out += piece
            run = ""
        }
        let width = line.getTrimmedLength()
        for i in 0..<width {
            let cell = line[i]
            guard cell.width > 0 else { continue } // the second half of a wide character
            if cell.attribute != runAttribute { flush(); runAttribute = cell.attribute }
            let c = cell.getCharacter()
            run.append(c == "\u{0}" ? " " : c)
        }
        flush()
        return out
    }

    /// A cell color as an NSColor; nil for the terminal's own default.
    private static func color(_ c: Attribute.Color) -> NSColor? {
        switch c {
        case .trueColor(let r, let g, let b):
            return NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        case .ansi256(let code):
            return xterm(Int(code))
        case .defaultColor, .defaultInvertedColor:
            return nil
        }
    }

    /// The standard xterm 256-color palette.
    private static func xterm(_ code: Int) -> NSColor {
        let basic: [UInt32] = [0x000000, 0xCD3131, 0x0DBC79, 0xE5E510, 0x2472C8, 0xBC3FBC, 0x11A8CD, 0xE5E5E5,
                               0x666666, 0xF14C4C, 0x23D18B, 0xF5F543, 0x3B8EEA, 0xD670D6, 0x29B8DB, 0xFFFFFF]
        if code < 16 { return NSColor(hex: basic[code]) }
        if code >= 232 { let v = CGFloat(8 + (code - 232) * 10) / 255; return NSColor(srgbRed: v, green: v, blue: v, alpha: 1) }
        let i = code - 16
        func level(_ n: Int) -> CGFloat { n == 0 ? 0 : CGFloat(55 + n * 40) / 255 }
        return NSColor(srgbRed: level(i / 36), green: level(i / 6 % 6), blue: level(i % 6), alpha: 1)
    }

    /// The terminal's text, scrollback included, one string per row.
    func bufferLines() -> [String] {
        String(decoding: view.getTerminal().getBufferAsData(), as: UTF8.self).components(separatedBy: "\n")
    }
}

private extension BufferLine {
    /// As text, up to its last cell with something in it.
    var words: String { AIScreen.row((0..<getTrimmedLength()).lazy.map { (self[$0].getCharacter(), Int(self[$0].width)) }) }
}
