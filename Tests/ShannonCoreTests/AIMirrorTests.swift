import Foundation
import Testing
@testable import ShannonCore

/// Another AI's session file becomes a Claude Code transcript that Chat reads like Claude's own.
@Suite struct AIMirrorTests {
    private func conversation(_ lines: [String]) -> Conversation {
        var c = Conversation()
        lines.forEach { c.ingest(line: $0) }
        return c
    }

    @Test func grokUpdatesBecomeATurn() {
        var mirror = AIMirror(ai: .grok)
        var out: [String] = []
        for line in [
            #"{"sessionId":"s1","update":{"sessionUpdate":"user_message_chunk","content":{"type":"text","text":"List the files"}}}"#,
            #"{"update":{"sessionUpdate":"agent_thought_chunk","content":{"type":"text","text":"thinking"}}}"#,
            #"{"update":{"sessionUpdate":"tool_call","toolCallId":"c1","title":"ls","kind":"execute","status":"in_progress","rawInput":{"command":"ls"}}}"#,
            #"{"update":{"sessionUpdate":"tool_call_update","toolCallId":"c1","status":"completed","rawOutput":{"output":"a.swift\nb.swift"}}}"#,
            #"{"update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Two files: "}}}"#,
            #"{"update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"a.swift and b.swift."}}}"#,
            #"{"update":{"sessionUpdate":"usage","stopReason":"end_turn","usage":{"input_tokens":900,"output_tokens":20}}}"#,
        ] { out += mirror.lines(from: line) }
        #expect(mirror.sessionID == "s1")
        #expect(!mirror.turnOpen)
        let turns = conversation(out).turns
        #expect(turns.count == 1)
        guard case .prompt(let prompt) = turns[0].kind else { Issue.record("no prompt"); return }
        #expect(prompt == "List the files")
        #expect(turns[0].answer == ["Two files: a.swift and b.swift."])
        guard case .tool(let call) = turns[0].steps.first else { Issue.record("no tool"); return }
        #expect(call.name == "Bash" && call.summary == "ls" && call.result?.contains("a.swift") == true)
        #expect(turns[0].duration != nil)
    }

    /// What Codex asks, and your answers: as its call's result, or, asked while it works, as a message of yours.
    @Test func codexQuestionsAndAnswers() {
        var mirror = AIMirror(ai: .openai)
        var out: [String] = []
        func item(_ payload: [String: Any]) { out += mirror.lines(from: AIMirror.json(["timestamp": "2026-12-26T10:00:00.000Z", "type": "response_item", "payload": payload])) }
        func said(_ text: String) { item(["type": "message", "role": "user", "content": [["type": "input_text", "text": text]]]) }
        said("Plan the sale")
        item(["type": "function_call", "name": "request_user_input_async", "call_id": "a", "arguments": #"{"questions":[{"title":"Which size?","options":["Queen","King"]},{"title":"Which words?"}]}"#])
        item(["type": "function_call_output", "call_id": "a", "output": #"{"accepted":true}"#])
        said("<send_user_message_question_reply>\n{\"questionItemId\":\"q\",\"question\":\"Which size?\",\"answer\":\"King\"}\n</send_user_message_question_reply>")
        item(["type": "function_call", "name": "request_user_input", "call_id": "b", "arguments": #"{"questions":[{"id":"c","header":"Color","question":"Which color?","options":[{"label":"Blue","description":"Calm"}]}]}"#])
        item(["type": "function_call_output", "call_id": "b", "output": #"{"answers":{"c":{"answers":["Blue"]}}}"#])
        let turns = conversation(out).turns
        #expect(turns.count == 1 && mirror.turnOpen)
        #expect(turns[0].asked.flatMap(\.answers).map { [$0.question, $0.answer] } == [["Which size?", "King"], ["Which color?", "Blue"]])
        #expect(turns[0].workSummary == "Asked you 3 questions")
        #expect(AIMirror.codexAnswers("<send_user_message_question_reply>[]</send_user_message_question_reply>") == nil)
    }

    @Test func aTurnIsOpenUntilItEnds() {
        var mirror = AIMirror(ai: .grok)
        _ = mirror.lines(from: #"{"update":{"sessionUpdate":"user_message_chunk","content":{"type":"text","text":"hi"}}}"#)
        #expect(mirror.turnOpen)
    }

    @Test func codexRolloutBecomesATurn() {
        var mirror = AIMirror(ai: .openai)
        var out: [String] = []
        for line in [
            #"{"timestamp":"2026-12-19T10:00:00.000Z","type":"session_meta","payload":{"id":"019a-uuid","cwd":"/repo"}}"#,
            #"{"timestamp":"2026-12-19T10:00:01.000Z","type":"turn_context","payload":{"cwd":"/repo","model":"gpt-x","effort":"high"}}"#,
            #"{"timestamp":"2026-12-19T10:00:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<environment_context>…</environment_context>"}]}}"#,
            #"{"timestamp":"2026-12-19T10:00:01.000Z","type":"event_msg","payload":{"type":"task_started","turn_id":"t1"}}"#,
            #"{"timestamp":"2026-12-19T10:00:01.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Fix the build"}]}}"#,
            #"{"timestamp":"2026-12-19T10:00:01.000Z","type":"event_msg","payload":{"type":"user_message","message":"Fix the build"}}"#,
            #"{"timestamp":"2026-12-19T10:00:02.000Z","type":"response_item","payload":{"type":"function_call","name":"exec_command","arguments":"{\"cmd\":\"swift build\"}","call_id":"call_1"}}"#,
            #"{"timestamp":"2026-12-19T10:00:05.000Z","type":"response_item","payload":{"type":"function_call_output","call_id":"call_1","output":"{\"output\":\"Build complete!\",\"metadata\":{\"exit_code\":0}}"}}"#,
            #"{"timestamp":"2026-12-19T10:00:06.000Z","type":"response_item","payload":{"type":"custom_tool_call","name":"apply_patch","call_id":"call_2","input":"*** Begin Patch\n*** Update File: Sources/App.swift\n@@\n-a\n+b\n*** End Patch"}}"#,
            #"{"timestamp":"2026-12-19T10:00:06.500Z","type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"call_2","output":"Success"}}"#,
            #"{"timestamp":"2026-12-19T10:00:07.000Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Fixed: the build passes."}]}}"#,
            #"{"timestamp":"2026-12-19T10:00:07.000Z","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":12000,"cached_input_tokens":8000,"output_tokens":300}}}}"#,
        ] { out += mirror.lines(from: line) }
        #expect(mirror.sessionID == "019a-uuid" && mirror.model == "gpt-x" && mirror.effort == "high")
        #expect(mirror.turnOpen)
        out += mirror.lines(from: #"{"timestamp":"2026-12-19T10:00:08.000Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"t1"}}"#)
        #expect(!mirror.turnOpen)
        let turns = conversation(out).turns
        #expect(turns.count == 1)
        guard case .prompt(let prompt) = turns[0].kind else { Issue.record("no prompt"); return }
        #expect(prompt == "Fix the build")
        let calls = turns[0].steps.compactMap { if case .tool(let c) = $0 { c } else { nil } }
        #expect(calls.map(\.name) == ["Bash", "Edit"])
        #expect(calls[0].summary == "swift build" && calls[0].result == "Build complete!")
        #expect(calls[1].summary.hasSuffix("Sources/App.swift"))
        #expect(turns[0].answer == ["Fixed: the build passes."])
        var usage = ClaudeUsage()
        out.forEach { usage.ingest(line: $0) }
        #expect(usage.model == "gpt-x" && usage.contextTokens == 12000 && usage.effort == "high")
        // /model gpt-y --reasoning=low: Codex says so at once, and the next answer is made at it.
        out = mirror.lines(from: #"{"timestamp":"2026-12-19T10:01:00.000Z","type":"event_msg","payload":{"type":"thread_settings_applied","thread_settings":{"model":"gpt-y","reasoning_effort":"low"}}}"#)
        #expect(mirror.model == "gpt-y" && mirror.effort == "low" && out.isEmpty)
    }

    /// A long ChatGPT task that tells you something along the way: its screen stops saying it's working, its file doesn't.
    @Test func codexIsUnderwayUntilItsFileSaysSo() {
        var mirror = AIMirror(ai: .openai)
        func at(_ time: String) -> Date { ISO8601DateFormatter().date(from: "2026-12-31T\(time)Z")! }
        func says(_ time: String, _ type: String, _ payload: String) {
            _ = mirror.lines(from: #"{"timestamp":"2026-12-31T\#(time).000Z","type":"\#(type)","payload":{\#(payload)}}"#)
        }
        let started = at("14:00:00")
        #expect(!mirror.isUnderway(since: started, now: at("14:00:01")))
        says("14:03:52", "event_msg", #""type":"task_started","turn_id":"t1""#)
        says("14:03:53", "event_msg", #""type":"item_completed","item":{"type":"UserMessage","content":[{"type":"text","text":"Look through it all"}]}"#)
        says("15:55:17", "response_item", #""type":"function_call","name":"send_message_to_user_async","call_id":"c1","arguments":"{\"message\":\"Halfway there\"}""#)
        #expect(mirror.turnOpen && mirror.isUnderway(since: started, now: at("15:55:40")))
        // The app was opened again on it since: that task was cut short.
        #expect(!mirror.isUnderway(since: at("15:55:30"), now: at("15:55:40")))
        // Nothing written for half an hour, and its screen quiet: no telling what became of it.
        #expect(!mirror.isUnderway(since: started, now: at("16:26:00")))
        says("15:56:00", "event_msg", #""type":"task_complete","turn_id":"t1","last_agent_message":"All read.""#)
        #expect(!mirror.turnOpen && !mirror.isUnderway(since: started, now: at("15:56:01")))
        says("15:57:00", "event_msg", #""type":"task_started","turn_id":"t2""#)
        #expect(mirror.isUnderway(since: started, now: at("15:57:01")))
        says("15:57:05", "event_msg", #""type":"turn_aborted","reason":"interrupted""#)
        #expect(!mirror.isUnderway(since: started, now: at("15:57:06")))
    }

    @Test func geminiFileIsReadAgainAsItGrows() {
        var mirror = AIMirror(ai: .google)
        let first = #"{"sessionId":"g1","messages":[{"id":"1","timestamp":"2026-12-19T10:00:00Z","type":"user","content":"What's in here?"},{"id":"2","timestamp":"2026-12-19T10:00:02Z","type":"gemini","content":"","model":"gemini-x","toolCalls":[{"id":"t1","name":"run_shell_command","args":{"command":"ls"},"status":"executing"}]}]}"#
        let second = #"{"sessionId":"g1","messages":[{"id":"1","timestamp":"2026-12-19T10:00:00Z","type":"user","content":"What's in here?"},{"id":"2","timestamp":"2026-12-19T10:00:02Z","type":"gemini","content":"","model":"gemini-x","toolCalls":[{"id":"t1","name":"run_shell_command","args":{"command":"ls"},"status":"success","resultDisplay":"a.txt"}]},{"id":"3","timestamp":"2026-12-19T10:00:04Z","type":"gemini","content":"One file: a.txt.","tokens":{"input":500,"output":10,"cached":0}}]}"#
        var out = mirror.gemini(Data(first.utf8))
        out += mirror.gemini(Data(second.utf8))
        out += mirror.gemini(Data(second.utf8)) // unchanged: nothing new
        out += mirror.finishTurn()
        let turns = conversation(out).turns
        #expect(turns.count == 1)
        let calls = turns[0].steps.compactMap { if case .tool(let c) = $0 { c } else { nil } }
        #expect(calls.count == 1 && calls[0].name == "Bash" && calls[0].result == "a.txt")
        #expect(turns[0].answer == ["One file: a.txt."])
        #expect(mirror.sessionID == "g1" && mirror.model == "gemini-x")
    }

    @Test func geminiLogRewritesAMessageAsItGrows() {
        var mirror = AIMirror(ai: .google)
        var out: [String] = []
        for line in [
            #"{"sessionId":"g2","projectHash":"x","startTime":"2026-12-19T10:00:00.000Z"}"#,
            #"{"id":"a1","timestamp":"2026-12-19T10:00:00.000Z","type":"user","content":[{"text":"list files"}]}"#,
            #"{"$set":{"lastUpdated":"2026-12-19T10:00:00.000Z"}}"#,
            #"{"id":"b2","timestamp":"2026-12-19T10:00:01.000Z","type":"gemini","content":"","model":"gemini-x"}"#,
            #"{"id":"b2","timestamp":"2026-12-19T10:00:01.000Z","type":"gemini","content":"","model":"gemini-x","toolCalls":[{"id":"call_1","name":"list_directory","args":{"dir_path":"."},"status":"scheduled","displayName":"ReadFolder"}]}"#,
            #"{"id":"b2","timestamp":"2026-12-19T10:00:02.000Z","type":"gemini","content":"","model":"gemini-x","toolCalls":[{"id":"call_1","name":"list_directory","args":{"dir_path":"."},"status":"success","resultDisplay":"Listed 3 item(s).","displayName":"ReadFolder"}],"tokens":{"input":5000,"output":40,"cached":0}}"#,
            #"{"id":"c3","timestamp":"2026-12-19T10:00:03.000Z","type":"gemini","content":"Three files.","model":"gemini-x"}"#,
        ] { out += mirror.lines(from: line) }
        out += mirror.finishTurn()
        #expect(mirror.sessionID == "g2")
        let turns = conversation(out).turns
        #expect(turns.count == 1)
        let calls = turns[0].steps.compactMap { if case .tool(let c) = $0 { c } else { nil } }
        #expect(calls.count == 1 && calls[0].name == "ReadFolder" && calls[0].result == "Listed 3 item(s).")
        #expect(turns[0].answer == ["Three files."])
    }

    /// Only the message a line is about is looked at: the copy is the one that looking at all of them gives.
    @Test func aLongGeminiLogReadsTheSameMessageByMessage() {
        var log = [#"{"sessionId":"g3"}"#]
        func user(_ n: Int) { log.append(#"{"id":"u\#(n)","timestamp":"2026-12-19T10:00:00.000Z","type":"user","content":"question \#(n)"}"#) }
        func answer(_ n: Int, _ rest: String) { log.append(#"{"id":"g\#(n)","timestamp":"2026-12-19T10:00:01.000Z","type":"gemini","model":"gemini-\#(n % 2)","content":"\#(rest)}"#) }
        for n in 0..<6 {
            user(n)
            answer(n, "\"")
            answer(n, #"","toolCalls":[{"id":"c\#(n)","name":"grep","args":{"pattern":"x"},"status":"executing"}]"#)
            // A tool's result, in the message before too.
            log.append(#"{"$patch":{"id":"g\#(max(n - 1, 0))","content":"Answer \#(n)."}}"#)
            log.append(#"{"$patch":{"id":"g\#(n)","toolCalls":[{"id":"c\#(n)","status":"success","resultDisplay":"found \#(n)"}]}}"#)
            if n == 3 { // Packed together: a shorter list takes its place.
                log.append(#"{"$set":{"messages":[{"id":"s","timestamp":"2026-12-19T10:00:02.000Z","type":"user","content":"what was said"},{"id":"g3","timestamp":"2026-12-19T10:00:02.000Z","type":"gemini","model":"gemini-1","content":"Three."}]}}"#)
            }
            log.append(#"{"id":"i\#(n)","timestamp":"2026-12-19T10:00:03.000Z","type":"info","content":"Note \#(n)"}"#)
        }
        var one = AIMirror(ai: .google), all = AIMirror(ai: .google)
        func read(_ lines: [String]) -> [NSDictionary] { lines.compactMap { AIMirror.object($0) as NSDictionary? } }
        for line in log {
            let new = one.lines(from: line)
            guard !line.contains("$set"), !line.contains("sessionId") else { #expect(new.isEmpty); continue }
            #expect(read(new) == read(all.gemini(messages: one.geminiOrder.compactMap { one.geminiJSON[$0].flatMap(AIMirror.object) })))
            #expect(one.model == all.model)
        }
        #expect(one.geminiDone == all.geminiDone && one.geminiDone.count > 20)
    }

    /// Gemini's errors are in its file, ChatGPT's only on its screen: both show as what the app said.
    @Test func whatTheAppSaidComesAsNotes() {
        var gemini = AIMirror(ai: .google)
        var out = gemini.lines(from: #"{"id":"a1","timestamp":"2026-12-19T10:00:00.000Z","type":"user","content":"hi"}"#)
        out += gemini.lines(from: #"{"id":"e1","timestamp":"2026-12-19T10:00:01.000Z","type":"error","content":"Quota exceeded"}"#)
        #expect(conversation(out).turns.first?.notes.map(\.text) == ["Quota exceeded"])
        #expect(conversation(out).turns.first?.notes.first?.isError == true)
        let codex = AIMirror(ai: .openai)
        #expect(conversation([codex.notice(AIScreen.Notice("Usage limit", isError: true))]).turns.last?.notes.map(\.text) == ["Usage limit"])
    }

    @Test func modelsComeFromTheAppsOwnLists() {
        let codex = #"{"fetched_at":"x","models":[{"slug":"gpt-a","display_name":"GPT A","visibility":"list","default_reasoning_level":"medium","supported_reasoning_levels":[{"effort":"low"},{"effort":"medium"},{"effort":"high"}]},{"slug":"hidden","visibility":"hide"}]}"#
        let home = FileManager.default.temporaryDirectory.appending(path: "codexhome-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: home.appending(path: ".codex"), withIntermediateDirectories: true)
        try? Data(codex.utf8).write(to: home.appending(path: ".codex/models_cache.json"))
        let models = AIProvider.codexModels(home: home)
        #expect(models.map(\.id) == ["gpt-a"] && models[0].efforts.map(\.id) == ["low", "medium", "high"] && models[0].defaultEffort == "medium")
        let cache = Data(#"{"models":[{"slug":"gpt-a","display_name":"A","visibility":"list","supported_reasoning_levels":[{"effort":"low"},{"effort":"xhigh"}],"default_reasoning_level":"low"},{"slug":"gpt-b","display_name":"B","visibility":"list","supported_reasoning_levels":[{"effort":"low"},{"effort":"xhigh"}],"default_reasoning_level":"low"},{"slug":"gpt-h","visibility":"hide"}]}"#.utf8)
        let configured = AIProvider.codexModels(cache: cache, config: "model = \"gpt-b\"\nmodel_reasoning_effort = \"xhigh\" # mine\n[profiles.x]\nmodel = \"gpt-a\"\n")
        #expect(configured.map(\.id) == ["gpt-b", "gpt-a"] && configured[0].detail == "Default" && configured[0].defaultEffort == "xhigh")
        #expect(AIProvider.codexModels(cache: cache, config: "").map(\.id) == ["gpt-a", "gpt-b"])
        let gemini = AIProvider.geminiModels(listed: #"Loading…\n[{"modelId":"gemini-x-pro","displayName":"Gemini X Pro"}]"#)
        #expect(gemini.map(\.id) == ["gemini-x-pro"])
        #expect(AIProvider.grokModels(listed: "You are not authenticated.\n\nAvailable models:\n  * grok-4.6 (default)\n  - grok-4.5\n", cache: nil).map(\.id) == ["grok-4.6", "grok-4.5"])
    }

    @Test func codexFileCitationsBecomeLinks() {
        let text = "Guides:\n\n:codex-file-citation{path=\"/Users/me/app/Blue One/out.pdf\" purpose=\"output\"}\n\n:codex-file-citation{path=\"/tmp/x.pdf\"}"
        #expect(AIMirror.codexCitations(text, cwd: "/Users/me/app") == "Guides:\n\n[Blue One/out.pdf](/Users/me/app/Blue%20One/out.pdf)\n\n[x.pdf](/tmp/x.pdf)")
        #expect(AIMirror.codexCitations("no citations", cwd: nil) == "no citations")
    }
}
