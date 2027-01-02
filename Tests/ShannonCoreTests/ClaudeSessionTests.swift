import Foundation
import Testing
@testable import ShannonCore

@Suite("What a chat is called") struct ChatNameTests {
    private typealias F = ChatFile

    @Test("the later of two names counts, and only lines that are names") func laterWins() {
        var chat = ClaudeTranscriptState()
        chat.read(
            F.you(#"I read "ai-title" somewhere"#), F.line("ai-title", ["aiTitle": "First idea"]), F.line("last-prompt", ["lastPrompt": "fix the drag bug"]),
            F.line("pr-link", ["prNumber": 28, "prUrl": "https://github.com/o/r/pull/28"]), F.line("ai-title", ["aiTitle": "Tab groups"]), #"not JSON, "ai-title""#)
        #expect(chat.aiTitle == "Tab groups" && chat.customTitle == nil && chat.lastPrompt == "fix the drag bug")
        #expect(chat.prNumber == "28" && chat.prURL == "https://github.com/o/r/pull/28")
        chat.read(F.line("custom-title", ["customTitle": "\"Release notes\""]))
        #expect(chat.customTitle == "Release notes")
    }

    @Test("a piece of a file is read without the line it starts in the middle of") func pieces() {
        let name = F.line("ai-title", ["aiTitle": "Second"])
        let piece = [
            #"tle","customTitle":"cut off"}"#, F.you(String(repeating: "x", count: 50_000)), F.line("ai-title", ["aiTitle": "First"]),
            F.claude("m", [F.says("mentions custom-title in passing")]), F.line("custom-title", ["customTitle": "Named"]), name,
        ].joined(separator: "\n")
        let read = ClaudeTranscriptState.reading(Data(piece.utf8), cutFirst: true)
        #expect(read.customTitle == "Named" && read.aiTitle == "Second")
        #expect(ClaudeTranscriptState.reading(Data(name.utf8), cutFirst: true).aiTitle == nil)
        #expect(ClaudeTranscriptState.reading(Data(name.utf8), cutFirst: false).aiTitle == "Second")
        #expect(!ClaudeTranscriptState.reading(Data(), cutFirst: false).hasTitle)
    }

    @Test("a name is found however far back it is", arguments: [0, 3, 40, 120]) func farBack(messages: Int) throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let said = F.you(String(repeating: "word ", count: 20_000), ["cwd": "/p/shop"]) + "\n" // 120 of them are 12 MB
        let after = String(repeating: said, count: messages), folder = messages == 0 ? nil : "/p/shop"
        let named = F.line("ai-title", ["aiTitle": "Far back"]) + "\n" + after
        try Data(named.utf8).write(to: file)
        var (chat, size) = ClaudeTranscriptState.latest(in: file.path)
        #expect(chat.aiTitle == "Far back" && chat.folder == folder && size == UInt64(named.utf8.count))
        // A last line still being written, and a file without a name.
        try Data((named + F.line("last-prompt", ["lastPrompt": "now"])).utf8).write(to: file)
        #expect(ClaudeTranscriptState.latest(in: file.path).state.lastPrompt == "now")
        try Data(after.utf8).write(to: file)
        chat = ClaudeTranscriptState.latest(in: file.path).state
        #expect(!chat.hasTitle && chat.folder == folder)
    }

    @Test("no file, no name") func noFile() { #expect(ClaudeTranscriptState.latest(in: "/nowhere").size == 0) }

    @Test("a terminal's title is Claude's when it starts with its sign", arguments: [
        ("✳ Terminal.app replica", ClaudeTitle(status: .idle, name: "Terminal.app replica")), ("◑ Ok", ClaudeTitle(status: .busy, name: "Ok")),
        ("✳ Claude Code", ClaudeTitle(status: .idle, name: "Claude Code")), ("vim README.md", nil), ("", nil),
    ] as [(String, ClaudeTitle?)])
    func terminalTitles(title: String, says: ClaudeTitle?) { #expect(ClaudeTitle(title) == says) }

    private func record(_ fields: [String: Any]) throws -> ClaudeSessionRecord {
        try JSONDecoder().decode(ClaudeSessionRecord.self, from: Data(F.json(fields.merging(["pid": 7, "sessionId": "s"]) { a, _ in a }).utf8))
    }

    @Test("a session's own file: a name Claude made from the folder's isn't one") func sessionFile() throws {
        let made = try record(["cwd": "/x", "startedAt": 1000, "kind": "interactive", "name": "shannon-92", "nameSource": "derived", "status": "shell", "extra": [1]])
        #expect(made.status == .busy && made.givenName == nil && made.folder == "/x" && made.startedAt == Date(timeIntervalSince1970: 1))
        let given = try record(["name": "\"Release notes\"", "status": "idle"])
        #expect(given.status == .idle && given.givenName == "Release notes")
    }

    @Test("your name for it first, then Claude's, then its terminal's") func whichName() throws {
        let busy = try record(["status": "busy", "name": "x-9f", "nameSource": "derived"])
        func name(_ record: ClaudeSessionRecord?, _ chat: ClaudeTranscriptState?, _ title: String?) -> String? {
            AgentSnapshot(record: record, transcript: chat, terminal: title.flatMap { ClaudeTitle($0) })?.title
        }
        var chat = ClaudeTranscriptState()
        chat.aiTitle = "Claude's"
        #expect(name(busy, chat, "✳ the terminal's") == "Claude's")
        // Its file knows better than the sign how it's doing.
        #expect(AgentSnapshot(record: busy, transcript: chat, terminal: ClaudeTitle("✳ x"))?.status == .busy)
        chat.customTitle = "Yours"
        #expect(name(busy, chat, nil) == "Yours")
        #expect(name(nil, nil, "◑ Ok") == "Ok" && name(busy, nil, "✳ Claude Code") == nil)
        #expect(AgentSnapshot(record: nil, transcript: nil, terminal: nil) == nil)
    }

    @Test("that it waits for you is in its file: the sign is the same as when it's done") func waiting() throws {
        let asks = try record(["status": "waiting", "waitingFor": "input needed", "name": "x", "nameSource": "derived"])
        let chat = try #require(AgentSnapshot(record: asks, transcript: nil, terminal: ClaudeTitle("✳ Fix bug")))
        #expect(chat.status == .waiting && chat.waitingFor == "input needed" && chat.title == "Fix bug")
    }
}

@Suite("Going back to a chat") struct ResumeTests {
    @Test("the same options, without those that pick a chat, nor a first message", arguments: [
        (["claude", "--dangerously-skip-permissions"], "claude --dangerously-skip-permissions"),
        (["claude", "--model", "opus", "--add-dir", "/tmp/a b"], "claude --model opus --add-dir '/tmp/a b'"),
        (["claude", "--resume", "old-id", "--verbose"], "claude --verbose"),
        (["claude", "-r", "old", "-c", "--resume=x"], "claude"),
        (["claude", "--continue", "fix the bug"], "claude"),
        (["claude", "--resume"], "claude"), // which then lets you pick
        (["2.1.281", "--verbose"], "claude --verbose"), // its launcher starts it by its version
        ([], "claude"),
    ])
    func commands(arguments: [String], command: String) {
        #expect(AgentSessionRef(sessionID: "9b4e-1", title: nil, arguments: arguments).resumeCommand == command + " --resume 9b4e-1")
    }

    @Test("kept with its terminal") func saved() throws {
        let tab = TerminalTab(agentSession: AgentSessionRef(sessionID: "s", title: "T", arguments: ["claude"]))
        #expect(try JSONDecoder().decode(TerminalTab.self, from: JSONEncoder().encode(tab)).agentSession == tab.agentSession)
        let older = Data(#"{"id":"\#(UUID())","autoTitle":"x"}"#.utf8)
        #expect(try JSONDecoder().decode(TerminalTab.self, from: older).agentSession == nil)
    }
}

@Suite("Tabs from macOS's Terminal") struct TerminalAppTabTests {
    private let chat = AgentSessionRef(sessionID: "s", title: "T", arguments: ["claude"])
    private func tab(_ folder: String?, _ content: TerminalAppTab.Content = .shell(running: nil), title: String? = nil, tty: String = "t") -> TerminalAppTab {
        TerminalAppTab(tty: tty, window: 1, index: 1, folder: folder, title: title, content: content)
    }

    @Test("grouped by folder, in the order they come") func folders() {
        let tabs = [tab("/x/api", tty: "1"), tab("/x/web", .tmux(session: "b"), tty: "2"), tab("/y/api", .claude(chat, pid: 1, working: false), tty: "3"), tab(nil, tty: "4")]
        #expect(TerminalAppTab.byFolder(tabs).map { $0.name + " " + $0.tabs.map(\.tty).joined() } == ["api 13", "web 2", "Imported 4"])
    }

    @Test("a name you gave comes over; a prompt's or a Claude's doesn't") func names() {
        #expect(["deploy box", "✳ Some AI title", "me@host:~", " ", nil].map { tab("/x", title: $0).name } == ["deploy box", nil, nil, nil, nil])
        #expect(tab("/x", .tmux(session: "build"), title: "tmux-open").name == "build" && tab("/x", .claude(chat, pid: 1, working: false), title: "mine").name == nil)
    }

    @Test("a Claude at work isn't picked by itself") func picked() {
        #expect([true, false].map { tab("/x", .claude(chat, pid: 1, working: $0)).comesByDefault } == [false, true] && tab("/x").comesByDefault)
    }

    @Test("they join the group of their folder's name, and you stay where you are") func joining() {
        var d = Drawing("a")
        func new(_ names: String...) -> [TerminalTab] { names.map { TerminalTab(autoTitle: $0) } }
        d.window.add(groups: [("web", new("b", "c"))])
        d.window.add(groups: [("web", new("d")), ("api", new("e"))])
        #expect(d.window.drawing == "a web(b c d) api(e)" && d.window.front == "a" && d.window.faults == [])
    }
}
