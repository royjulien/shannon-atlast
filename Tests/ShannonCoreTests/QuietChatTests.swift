import Foundation
import Testing
@testable import ShannonCore

struct QuietChatTests {
    private func rows(_ lines: [String]) -> [QuietChat.Row] {
        var c = Conversation()
        lines.forEach { c.ingest(line: $0) }
        return QuietChat.rows(c.turns)
    }

    private func you(_ text: String) -> String { #"{"type":"user","message":{"role":"user","content":"\#(text)"}}"# }
    private func says(_ text: String) -> String { #"{"type":"assistant","message":{"content":[{"type":"text","text":"\#(text)"}]}}"# }
    private func edits(_ file: String) -> [String] {
        [#"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"\#(file)","name":"Edit","input":{"file_path":"/a/\#(file)","old_string":"a","new_string":"b"}}]}}"#,
         #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"\#(file)","content":"ok"}]}}"#]
    }
    private func ended(_ seconds: Int) -> String { #"{"type":"system","subtype":"turn_duration","durationMs":\#(seconds * 1000),"timestamp":"2026-12-23T10:00:00.000Z"}"# }
    private func madeRoom(_ trigger: String = "auto") -> [String] {
        [#"{"type":"system","subtype":"compact_boundary","content":"Conversation compacted","compactMetadata":{"trigger":"\#(trigger)","preTokens":900000}}"#,
         #"{"type":"user","isCompactSummary":true,"message":{"role":"user","content":"This session is being continued…"}}"#]
    }
    private let whileAway = #"{"type":"system","subtype":"informational","level":"notice","content":"Compacted while idle, before the prompt cache expired · turn off with \"idleCompaction\": false in settings.json"}"#
    private func task(_ summary: String, call: String = "x") -> String {
        #"{"type":"user","origin":{"kind":"task-notification"},"message":{"role":"user","content":"<task-notification>\n<task-id>\#(summary.count)</task-id>\n<tool-use-id>\#(call)</tool-use-id>\n<summary>\#(summary.replacingOccurrences(of: "\"", with: "\\\""))</summary>\n</task-notification>"}}"#
    }
    private let lost = #"{"type":"assistant","isApiErrorMessage":true,"error":"server_error","message":{"content":[{"type":"text","text":"API Error: Your computer went to sleep mid-response."}]}}"#

    // MARK: Making room

    @Test("made in the middle of the work, room doesn't cut it: one turn, one answer, every file it changed") func midWork() {
        let all = rows([you("fix it")] + edits("a.swift") + madeRoom() + edits("b.swift") + [says("Halfway.")] + edits("c.swift") + madeRoom() + [says("Fixed."), ended(90)])
        #expect(all.count == 1)
        #expect(all[0].turn.kind == .prompt("fix it"))
        #expect(all[0].turn.answer == ["Fixed."])
        #expect(all[0].turn.duration == 90)
        #expect(all[0].turn.steps.filter { if case .tool = $0 { true } else { false } }.count == 3)
    }

    @Test("made while Claude waits for you, it leaves nothing, and the answer as it was") func whileIdle() {
        let before = [you("fix it")] + edits("a.swift") + [says("Fixed."), ended(5)]
        let plain = rows(before)
        var night = before
        for _ in 0..<12 { night += madeRoom() + [whileAway] }
        let quiet = rows(night)
        #expect(quiet.map(\.turn) == plain.map(\.turn))
        // The last of the file's turns, so paging keeps what's on screen; Claude isn't working on that answer.
        var c = Conversation()
        night.forEach { c.ingest(line: $0) }
        #expect(quiet[0].last == c.turns.last?.id && c.turns.count == 13)
        #expect(!quiet[0].isCurrent(c.turns.last?.id))
        #expect(rows(night + [you("and now?"), says("Now this.")]).map(\.turn.kind) == [.prompt("fix it"), .prompt("and now?")])
    }

    @Test("just made, with Claude still at work, that's the turn it works on") func justMade() {
        let lines = [you("fix it")] + edits("a.swift") + madeRoom()
        var c = Conversation()
        lines.forEach { c.ingest(line: $0) }
        #expect(QuietChat.rows(c.turns).map { $0.isCurrent(c.turns.last?.id) } == [true])
    }

    @Test("asked for with /compact, it shows") func askedFor() {
        #expect(rows([you("fix it"), says("Fixed."), ended(5)] + madeRoom("manual")).map(\.turn.kind) == [.prompt("fix it"), .compacted])
        // As older versions wrote it, without saying why.
        #expect(rows([you("hi"), #"{"type":"system","subtype":"compact_boundary","content":"Conversation compacted"}"#]).last?.turn.kind == .compacted)
    }

    @Test("a new answer is what the chat stops at, until you've read it") func unreadAnswer() {
        func unread(_ lines: [String], after read: QuietChat.Mark?) -> [String]? { QuietChat.unread(rows(lines), after: read)?.turn.answer }
        let first = [you("fix it"), says("Fixed."), ended(5)]
        let read = QuietChat.mark(rows(first))
        #expect(unread(first, after: read) == nil)
        #expect(unread(first, after: nil) == ["Fixed."])
        // Your next message, its steps, then its answer, which may go on.
        let next = first + [you("and that?")] + edits("a.swift")
        #expect(unread(next, after: read) == nil)
        #expect(unread(next + [says("Done.")], after: read) == ["Done."])
        // Read as far as it went: more of it isn't new, what comes after more work is.
        let some = QuietChat.mark(rows(next + [says("Done.")]))
        #expect(unread(next + [says("Done."), says("More.")], after: some) == nil)
        #expect(unread(next + [says("Done.")] + edits("b.swift") + [says("All of it.")], after: some) == ["All of it."])
        #expect(unread(next + [says("Done.")], after: QuietChat.mark(rows(next))) == ["Done."])
        // One you haven't read stays the place, whatever Claude does next; your own next message moves on.
        #expect(unread(next + [says("Done."), ended(5), task("Tests ended"), says("Also this.")], after: read) == ["Done."])
        #expect(unread(next + [says("Done."), ended(5), you("ok")], after: read) == nil)
        #expect(QuietChat.unread([], after: nil) == nil)
    }

    @Test("a page that starts there shows what Claude did after it") func atTheTop() {
        #expect(rows(madeRoom()).isEmpty)
        #expect(rows(madeRoom() + edits("a.swift") + [says("Fixed.")]).map(\.turn.answer) == [["Fixed."]])
    }

    @Test("after a night of it, a chat opens on its last answers, and reads back through all of it") func openingAfterANight() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "quiet-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        var lines: [String] = []
        for i in 0..<40 {
            lines += [you("question \(i)"), says("answer \(i)"), ended(3)]
            for _ in 0..<(i % 4 == 3 ? 25 : 1) { lines += madeRoom() + [whileAway] }
        }
        for _ in 0..<80 { lines += madeRoom() + [whileAway] }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
        var window = TranscriptWindow(path: file.path)
        window.loadLatest()
        #expect(QuietChat.rows(window.conversation.turns).suffix(10).map(\.turn.answer) == (30..<40).map { ["answer \($0)"] })
        // At the end, a trim takes only what's over, counted in what shows.
        window.trimToLatest()
        #expect(QuietChat.rows(window.conversation.turns).count >= TranscriptWindow.pageTurns)
        var pages = 0
        while window.hasEarlier, pages < 10 {
            let before = QuietChat.rows(window.conversation.turns).count
            window.loadEarlier()
            pages += 1
            #expect(QuietChat.rows(window.conversation.turns).count >= min(40, before + 9))
        }
        #expect(QuietChat.rows(window.conversation.turns).compactMap(\.turn.answer.first) == (0..<40).map { "answer \($0)" })
        // Reading back, the newest go once there are over 30 to see, and come again on the way down.
        window.trimNewest(keeping: 1)
        #expect(!window.following && QuietChat.rows(window.conversation.turns).count == TranscriptWindow.maxTurns)
        while !window.following { window.loadLater() }
        #expect(QuietChat.rows(window.conversation.turns).last?.turn.answer == ["answer 39"])
    }

    // MARK: What ended

    @Test("what ended one after the other is one line, whatever came in between") func oneLine() {
        let all = rows([you("go"), says("Started."), ended(1), task(#"Agent "Read A" finished"#)] + madeRoom() + [whileAway, task(#"Agent "Read the other" finished"#), says("Both are in.")])
        #expect(all.map(\.news.count) == [0, 2, 0])
        #expect(QuietChat.oneLine(all[1].news) == "2 agents finished")
        #expect(all.last?.turn.answer == ["Both are in."])
        // Not across one of your messages.
        #expect(rows([task(#"Agent "A" finished"#), you("ok"), task(#"Agent "B" finished"#)]).map(\.news.count) == [1, 0, 1])
    }

    @Test("lines read together", arguments: [
        (["A command finished"], "A command finished"),
        (["A command finished", "A command finished", #"Command "Build it" finished"#], "3 commands finished"),
        ([#"Agent "A" finished"#, "An agent finished"], "2 agents finished"),
        (["A command finished", #"Command "Check it" finished"#, "A command failed"], "3 commands ended, 1 failed"),
        (["A command failed", "A command failed"], "2 commands failed"),
        ([#"News from "the server""#, #"News from "the server""#], #"News from "the server""#),
        ([#"Agent "A" finished"#, #"Command "Test it" failed"#, "A command finished"], #"Command "Test it" failed, and 2 more"#),
    ]) func together(_ lines: [String], _ line: String) {
        #expect(QuietChat.oneLine(lines) == line)
    }

    @Test("a command is named by what it's for, never by itself", arguments: [
        (#"Background command "Run the tests" completed (exit code 0)"#, #"Command "Run the tests" finished"#),
        (#"Background command "Run the tests" failed with exit code 2"#, #"Command "Run the tests" failed"#),
        (#"Background command "cd /Users/me/app && npm run build" completed (exit code 0)"#, "A command finished"),
        (#"Background command "npm run build" failed with exit code 1"#, "A command failed"),
        (#"Background command "Serve the page" was stopped after reaching its background time limit"#, #"Command "Serve the page" ran too long and was stopped"#),
        ("Background shell command didn't finish before the previous session ended", "A command was cut off when the chat was closed"),
        ("3 background shell command tasks didn't finish before the previous session ended", "3 commands were cut off when the chat was closed"),
        (#"Dynamic workflow "Check every page" completed"#, #"Workflow "Check every page" finished"#),
        (#"Monitor event: "the build log""#, #"News from "the build log""#),
        (#"Monitor "the build log" stream ended"#, #"Stopped watching "the build log""#),
        (#"Agent "Read shop A" finished"#, #"Agent "Read shop A" finished"#),
        ("MCP task k7fz9 (atlast/run) completed.", "A step in the browser finished"),
        ("MCP task k7fz9 (atlast/request_user) completed.", "Your answer came in"),
        ("MCP task k7fz9 (claude_ai_Google_Drive/read) failed.", "A step in Google Drive failed"),
        ("", "Something in the background finished"),
    ]) func words(_ said: String, _ line: String) {
        #expect(QuietChat.words(for: said) == line)
    }

    @Test("a command without a name of its own takes what Claude said it's for") func fromItsCall() {
        let starts = [#"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"make -j8 all","description":"Build everything","run_in_background":true}}]}}"#,
                      #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"Running"}]}}"#]
        #expect(rows([you("go")] + starts + [says("Building."), ended(1), task(#"Background command "make -j8 all" completed (exit code 0)"#, call: "t1")]).last?.news == [#"Command "Build everything" finished"#])
    }

    // MARK: A lost connection

    @Test("a lost connection shows until Claude goes on") func lostConnection() {
        let cut = [you("go")] + edits("a.swift") + [says("Looking at it."), lost]
        #expect(rows(cut)[0].turn.notes.map(\.text) == ["Your computer went to sleep mid-response."])
        #expect(rows(cut)[0].turn.answer == ["Looking at it."])
        for after in [[says("Here it is.")], [you("continue"), says("Here it is.")], [task(#"Agent "A" finished"#), says("Here it is.")]] {
            let all = rows(cut + after)
            #expect(all.allSatisfy { $0.turn.notes.isEmpty })
            #expect(all[0].turn.answer.first == "Looking at it." && all.last?.turn.answer.last == "Here it is.")
            // Still among the steps, for who opens them.
            #expect(all[0].turn.work.contains(.notice("API Error: Your computer went to sleep mid-response.")))
        }
        // When that's all your message got, it stays under it.
        #expect(rows([you("go"), lost, you("again"), says("Here.")])[0].turn.notes.count == 1)
    }
}
