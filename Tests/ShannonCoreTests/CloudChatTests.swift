import Foundation
import Testing
@testable import ShannonCore

@Suite struct CloudChatTests {
    private let then = Date(timeIntervalSince1970: 1_780_000_000)

    private func read(_ log: inout CloudLog, _ lines: [String], now: Date? = Date(timeIntervalSince1970: 1_780_000_020)) -> Conversation {
        var c = Conversation()
        for line in lines { log.lines(from: line, now: now).forEach { c.ingest(line: $0) } }
        return c
    }

    private let answer = [
        #"{"type":"thread.started","thread_id":"6b300c89"}"#, #"{"type":"turn.started"}"#,
        #"{"type":"item.started","item":{"id":"item_0","type":"command_execution","command":"/bin/bash -lc 'ls -la'","aggregated_output":"","exit_code":null,"status":"in_progress"}}"#,
        #"{"type":"item.completed","item":{"id":"item_0","type":"command_execution","command":"/bin/bash -lc 'ls -la'","aggregated_output":"a\nb","exit_code":0,"status":"completed"}}"#,
        #"{"type":"item.completed","item":{"id":"item_1","type":"agent_message","text":"Two files.","phase":"final_answer"}}"#,
        #"{"type":"turn.completed","usage":{"input_tokens":0,"cached_input_tokens":0,"output_tokens":0}}"#,
    ]

    @Test func chatGPTAnswersInTheChat() {
        var log = CloudLog(ai: .openai)
        let c = read(&log, [CloudLog.sent("List the files", at: then)] + answer + [CloudLog.ended(nil, at: then.addingTimeInterval(30))])
        #expect(log.session == "6b300c89" && !log.running && log.unsent == nil && log.firstPrompt == "List the files")
        #expect(c.turns.count == 1)
        #expect(c.turns[0].answer == ["Two files."])
        #expect(c.turns[0].notes.isEmpty)
        #expect(c.turns[0].duration == 20)
        #expect(c.turns[0].steps.contains { if case .tool(let call) = $0 { call.name == "Bash" && call.result != nil } else { false } })
    }

    /// Codex numbers its items from 0 again with each message.
    @Test func secondMessageKeepsItsOwnSteps() {
        var log = CloudLog(ai: .openai)
        let c = read(&log, [CloudLog.sent("One", at: then)] + answer + [CloudLog.ended(nil, at: then), CloudLog.sent("Two", at: then)] + answer)
        #expect(c.turns.count == 2)
        #expect(c.turns.allSatisfy { $0.answer == ["Two files."] && $0.steps.count == c.turns[0].steps.count })
        #expect(log.running && log.lastPrompt == "Two" && log.firstPrompt == "One")
    }

    @Test func whatDidNotGoIsGivenBack() {
        var log = CloudLog(ai: .openai)
        let c = read(&log, [CloudLog.sent("Hello", at: then), #"{"type":"error","message":"You’re out of messages"}"#, CloudLog.ended("exit 1", at: then)])
        #expect(c.turns.isEmpty && log.firstPrompt == nil)
        #expect(log.unsent == .init(text: "Hello", reason: "You’re out of messages"))
        _ = read(&log, [CloudLog.sent("Hello", at: then)] + answer)
        #expect(log.unsent == nil)
    }

    @Test func aLostConnectionSaysSoAndStoppingDoesNot() {
        for (stopped, notes) in [(false, 1), (true, 0)] {
            var log = CloudLog(ai: .openai)
            let c = read(&log, [CloudLog.sent("Hello", at: then), #"{"type":"turn.started"}"#, CloudLog.ended("gone", stopped: stopped, at: then)])
            #expect(c.turns.count == 1 && c.turns[0].notes.count == notes && c.turns[0].duration != nil && !log.running)
        }
    }

    @Test func claudeOnlyTakesTheMessage() {
        var log = CloudLog(ai: .claude)
        let c = read(&log, [CloudLog.sent("Fix it", at: then), CloudLog.taken(.init(session: "session_1", title: "Fix", note: "Not on GitHub"), at: then), CloudLog.ended(nil, at: then)])
        #expect(log.session == "session_1" && log.title == "Fix" && log.note == "Not on GitHub" && !log.running)
        #expect(c.turns.count == 1 && c.turns[0].notes.isEmpty)
        let more = read(&log, [CloudLog.sent("More", at: then), CloudLog.taken(.init(session: "session_1"), at: then)])
        #expect(more.turns.count == 1 && more.turns[0].duration == nil)
        #expect(log.title == "Fix" && log.lastPrompt == "More")
    }

    /// Read again later, a turn took as long as it did.
    @Test func readAgainItIsTheSame() {
        var log = CloudLog(ai: .openai)
        let c = read(&log, [CloudLog.sent("One", at: then)] + answer + [CloudLog.ended(nil, at: then)], now: nil)
        #expect(c.turns[0].duration == 0 && c.turns[0].answer == ["Two files."])
    }

    @Test func claudesFirstWordsAreRead() {
        let printed = "\u{1B}[?25l\u{1B}]11;?\u{07}\u{1B}[c\u{1B}[2K\u{1B}[1A^[[?62;22cCreated cloud session: Test session\r\nView: https://claude.ai/code/session_01Qot?from=cli&m=0\r\nResume with: claude --teleport session_01Qot\r\nNo GitHub repository was found.\r\n\u{1B}(B\u{0F}\u{1B}[0m\u{1B}7\u{1B}[r\u{1B}8"
        let started = CloudChat.started(printed)
        #expect(started?.session == "session_01Qot" && started?.title == "Test session")
        #expect(started?.note?.hasPrefix("No GitHub repository was found.") == true)
        #expect(started?.note?.contains("\u{1B}") == false && started?.note?.contains("\u{0F}") == false)
        #expect(CloudChat.started("Resume with: claude --teleport $(rm)") == nil)
        #expect(CloudChat.asksTrust("\u{1B}[4GYes,\u{1B}[9GI\u{1B}[11Gtrust\u{1B}[17Gthis\u{1B}[22Gfolder"))
        #expect(!CloudChat.asksTrust(printed))
    }

    @Test func argumentsAndReasons() {
        #expect(CloudChat.arguments(.openai, message: "hi", images: ["/a.png"], session: "x") == ["exec", "resume", "--cloud", "--json", "--image=/a.png", "x", "hi"])
        #expect(CloudChat.arguments(.openai, message: "-v", session: nil) == ["exec", "--cloud", "--json", " -v"])
        #expect(CloudChat.arguments(.claude, message: "hi", session: nil) == ["--cloud", "hi"])
        #expect(CloudChat.arguments(.claude, message: "hi", session: "session_1") == ["-p", "hi", "--cloud", "session_1", "--output-format", "json"])
        #expect(CloudChat.reason(.openai, printed: "Reading additional input from stdin...\nError: no plan\n") == "no plan")
        #expect(CloudChat.reason(.openai, printed: "error: unexpected argument '--cloud' found\n\nUsage: codex").contains("too old"))
    }

    @Test func theProjectsCopy() {
        #expect(CloudChat.Copy.of(remote: nil, status: "", unpushed: "") == .none)
        #expect(CloudChat.Copy.of(remote: "git@gitlab.com:a/b.git", status: "", unpushed: "") == .none)
        #expect(CloudChat.Copy.of(remote: "https://github.com/a/b.git\n", status: "", unpushed: "\n") == .github("a/b", ahead: false))
        #expect(CloudChat.Copy.of(remote: "https://github.com/a/b", status: " M x", unpushed: "") == .github("a/b", ahead: true))
        #expect(CloudChat.Copy.of(remote: "https://github.com/a/b", status: "", unpushed: "1a2b fix") == .github("a/b", ahead: true))
    }

    @Test func aPaneKeepsItsCloudChat() throws {
        var tab = TerminalTab(), other = TerminalPane()
        other.cloud = CloudChat(ai: .openai)
        tab.updatePane(tab.id) { $0.cloud = CloudChat(ai: .claude) }
        tab.splitPane(tab.id, axis: .horizontal, newPane: other)
        let back = try JSONDecoder().decode(TerminalTab.self, from: JSONEncoder().encode(tab))
        #expect(back == tab && back.panes.map(\.cloud?.ai) == [.claude, .openai])
        #expect(tab.closePane(tab.id) == .promoted(pane: other.id))
        #expect(tab.cloud?.ai == .openai)
    }
}
