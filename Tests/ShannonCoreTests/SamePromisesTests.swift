import Foundation
import Testing
@testable import ShannonCore

/// The same conversation, as each AI's app writes it in its own file, is the same conversation in Chat: what Chat
/// does with Claude's is what it does with ChatGPT's, Grok's and Gemini's. (The orders of things are checked by the
/// model in specs/AIChats.tla; this holds the code to it, in each app's real format.)
@Suite struct SamePromisesTests {
    enum Event: Equatable {
        /// You send a message, with pictures or not.
        case ask(String, pictures: [String] = [])
        /// You send one while it works.
        case interject(String, pictures: [String] = [])
        case narrate(String), tool(String), answer(String)
        /// It's done.
        case done
        case stop
        /// A turn nobody wrote for: its goal, an agent that ended.
        case ownTurn
    }

    /// What Chat makes of a turn.
    struct Seen: Equatable, CustomStringConvertible {
        let prompt: String?, pictures: [String], messages: [String], messagePictures: [[String]], tools: Int
        var answer: [String], stopped: Bool
        let closed: Bool
        var description: String { "\(prompt ?? "(own)") \(pictures) +\(messages)\(messagePictures) tools:\(tools) → \(answer)\(stopped ? " stopped" : "")\(closed ? "" : " OPEN")" }
    }

    static func seen(_ lines: [String]) -> [Seen] {
        var c = Conversation()
        lines.forEach { c.ingest(line: $0) }
        return c.turns.map { turn in
            var prompt: String?
            if case .prompt(let text) = turn.kind { prompt = Conversation.withoutImageMarkers(text) }
            return Seen(prompt: prompt, pictures: turn.imagePaths, messages: turn.messagesWithImages.map { Conversation.withoutImageMarkers($0.text) },
                        messagePictures: turn.messagesWithImages.map(\.images),
                        tools: turn.steps.filter { if case .tool = $0 { true } else { false } }.count, answer: turn.answer,
                        stopped: turn.cutShort != nil, closed: turn.duration != nil)
        }
    }

    // MARK: As each app writes it

    private static func json(_ o: [String: Any]) -> String { AIMirror.json(o) }
    private static let at = "2026-12-27T10:00:00.000Z"
    private static func marked(_ text: String, _ pictures: [String]) -> String {
        (pictures.indices.map { "[Image #\($0 + 1)]" } + (text.isEmpty ? [] : [text])).joined(separator: " ")
    }

    static func claude(_ events: [Event]) -> [String] {
        var out: [String] = [], n = 0
        func line(_ o: [String: Any]) { out.append(json(o.merging(["timestamp": at]) { a, _ in a })) }
        func sources(_ pictures: [String]) { for p in pictures { line(["type": "user", "isMeta": true, "message": ["role": "user", "content": [["type": "text", "text": "[Image: source: \(p)]"]]]]) } }
        for event in events {
            n += 1
            switch event {
            case .ask(let text, let pictures):
                line(["type": "user", "origin": ["kind": "human"], "promptSource": "typed", "message": ["role": "user", "content": marked(text, pictures)]])
                sources(pictures)
            case .interject(let text, let pictures):
                line(["type": "attachment", "attachment": ["type": "queued_command", "commandMode": "prompt", "prompt": marked(text, pictures)]])
                sources(pictures)
            case .narrate(let text), .answer(let text):
                line(["type": "assistant", "message": ["id": "m\(n)", "content": [["type": "text", "text": text]]]])
            case .tool(let command):
                line(["type": "assistant", "message": ["id": "m\(n)", "content": [["type": "tool_use", "id": "t\(n)", "name": "Bash", "input": ["command": command]]]]])
                line(["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "t\(n)", "content": "ok"]]]])
            case .stop:
                line(["type": "user", "message": ["role": "user", "content": [["type": "text", "text": "[Request interrupted by user]"]]]])
                line(["type": "system", "subtype": "turn_duration", "durationMs": 1000])
            case .done: line(["type": "system", "subtype": "turn_duration", "durationMs": 1000])
            case .ownTurn:
                line(["type": "user", "origin": ["kind": "task-notification"], "promptSource": "system",
                      "message": ["role": "user", "content": "<task-notification><summary>Agent \"x\" completed</summary></task-notification>"]])
            }
        }
        return out
    }

    static func codex(_ events: [Event]) -> [String] {
        var mirror = AIMirror(ai: .openai), out: [String] = [], n = 0, last: String?, open = false
        func line(_ type: String, _ payload: [String: Any]) { out += mirror.lines(from: json(["timestamp": at, "type": type, "payload": payload])) }
        func user(_ parts: [[String: Any]]) { line("response_item", ["type": "message", "role": "user", "content": parts]) }
        func start() { line("event_msg", ["type": "task_started", "turn_id": "t\(n)"]); open = true; last = nil }
        func send(_ text: String, _ pictures: [String]) {
            let words = marked(text, pictures)
            user(pictures.enumerated().flatMap { i, p -> [[String: Any]] in
                [["type": "input_text", "text": "<image name=[Image #\(i + 1)] path=\"\(p)\">"], ["type": "input_image", "image_url": "data:"], ["type": "input_text", "text": "</image>"]]
            } + [["type": "input_text", "text": words]])
            line("event_msg", ["type": "item_completed", "item": ["type": "UserMessage", "id": "u\(n)", "client_id": "c\(n)",
                               "content": pictures.map { ["type": "local_image", "path": $0] } + [["type": "text", "text": words, "text_elements": [Any]()]]]])
        }
        for event in events {
            n += 1
            switch event {
            case .ask(let text, let pictures):
                if !open { start() }
                user([["type": "input_text", "text": "<environment_context>…</environment_context>"]])
                send(text, pictures)
            case .interject(let text, let pictures): send(text, pictures)
            case .narrate(let text): line("response_item", ["type": "message", "role": "assistant", "phase": "commentary", "content": [["type": "output_text", "text": text]]])
            case .answer(let text):
                last = text
                line("response_item", ["type": "message", "role": "assistant", "phase": "final_answer", "content": [["type": "output_text", "text": text]]])
            case .tool(let command):
                line("response_item", ["type": "function_call", "name": "exec_command", "call_id": "c\(n)", "arguments": json(["cmd": command])])
                line("response_item", ["type": "function_call_output", "call_id": "c\(n)", "output": "ok"])
            case .stop:
                user([["type": "input_text", "text": "<turn_aborted>\nThe user interrupted the previous turn.\n</turn_aborted>"]])
                line("event_msg", ["type": "turn_aborted", "reason": "interrupted"]); open = false
            case .done:
                var end: [String: Any] = ["type": "task_complete", "turn_id": "t\(n)"]
                end["last_agent_message"] = last
                line("event_msg", end); open = false
            case .ownTurn:
                start()
                user([["type": "input_text", "text": "<codex_internal_context source=\"goal\">…</codex_internal_context>"]])
            }
        }
        return out
    }

    static func grok(_ events: [Event]) -> [String] {
        var mirror = AIMirror(ai: .grok), out: [String] = [], n = 0
        func line(_ update: [String: Any]) { out += mirror.lines(from: json(["timestamp": 1_798_311_306, "method": "session/update", "params": ["sessionId": "s", "update": update]])) }
        for event in events {
            n += 1
            switch event {
            case .ask(let text, let pictures), .interject(let text, let pictures):
                line(["sessionUpdate": "hook_execution"])
                let words: [[String: Any]] = text.isEmpty ? [] : [["type": "text", "text": text]]
                for content in words + pictures.map({ ["type": "image", "uri": "file://\($0)", "mimeType": "image/png"] }) {
                    line(["sessionUpdate": "user_message_chunk", "content": content, "_meta": ["promptIndex": n]])
                }
                line(["sessionUpdate": "agent_thought_chunk", "content": ["type": "text", "text": "hm"]])
            case .narrate(let text), .answer(let text):
                line(["sessionUpdate": "agent_thought_chunk", "content": ["type": "text", "text": "hm"]])
                for piece in [String(text.prefix(3)), String(text.dropFirst(3))] { line(["sessionUpdate": "agent_message_chunk", "content": ["type": "text", "text": piece]]) }
            case .tool(let command):
                line(["sessionUpdate": "tool_call", "toolCallId": "c\(n)", "kind": "execute", "rawInput": ["command": command]])
                line(["sessionUpdate": "tool_call_update", "toolCallId": "c\(n)", "status": "completed", "rawOutput": "ok"])
            case .stop: line(["sessionUpdate": "turn_completed", "stop_reason": "cancelled"])
            case .done: line(["sessionUpdate": "turn_completed", "stop_reason": "end_turn"])
            case .ownTurn: break
            }
        }
        return out
    }

    static func gemini(_ events: [Event]) -> [String] {
        var mirror = AIMirror(ai: .google), out: [String] = [], n = 0
        func line(_ o: [String: Any]) { out += mirror.lines(from: json(o)) }
        func message(_ type: String, _ rest: [String: Any]) { line(["id": "\(type)\(n)", "timestamp": at, "type": type].merging(rest) { $1 }) }
        for event in events {
            n += 1
            switch event {
            case .ask(let text, _), .interject(let text, _): message("user", ["content": [["text": text + "\n--- a file's content ---"]], "displayContent": [["text": text]]])
            case .narrate(let text), .answer(let text): message("gemini", ["model": "g", "content": [["text": "Thinking", "thought": true], ["text": text]]])
            case .tool(let command):
                message("gemini", ["model": "g", "content": "", "toolCalls": [["id": "c\(n)", "name": "run_shell_command", "args": ["command": command], "status": "executing"]]])
                message("gemini", ["model": "g", "content": "", "toolCalls": [["id": "c\(n)", "name": "run_shell_command", "args": ["command": command], "status": "success", "resultDisplay": "ok"]]])
                n += 1
                message("user", ["content": [["functionResponse": ["id": "c\(n)", "response": ["output": "ok"]]]]])
            // Its screen says so, not its file.
            case .stop, .done: out += mirror.finishTurn()
            case .ownTurn: break
            }
        }
        return out
    }

    // MARK: The promises

    /// What happened to Julien: an answer, then a message with a picture. The message stayed gray, and its steps went
    /// to the turn before, over the answer.
    @Test func aPictureAfterAnAnswer() {
        let events: [Event] = [.ask("Check the ads"), .tool("ls"), .answer("All good."), .done,
                               .ask("And this one?", pictures: ["/tmp/a \"b\" [1].png"]), .narrate("Looking."), .tool("cat"), .answer("Fine too."), .done]
        let want = Self.seen(Self.claude(events))
        #expect(want.map(\.answer) == [["All good."], ["Fine too."]] && want[1].pictures == ["/tmp/a \"b\" [1].png"])
        #expect(Self.seen(Self.codex(events)) == want)
    }

    @Test func aPictureAlone() {
        let events: [Event] = [.ask("", pictures: ["/tmp/a.png", "/tmp/b.png"]), .answer("Two cats."), .done]
        for lines in [Self.claude(events), Self.codex(events), Self.grok(events)] {
            let turns = Self.seen(lines)
            #expect(turns.map(\.prompt) == ["Image"] && turns.map(\.pictures) == [["/tmp/a.png", "/tmp/b.png"]] && turns[0].answer == ["Two cats."])
        }
    }

    /// Every conversation the generator comes up with, in each app's format, against Claude's.
    @Test(arguments: 0..<8) func theSameConversation(part: Int) {
        for seed in (part * 250)..<((part + 1) * 250) {
            for (name, write, can) in [("ChatGPT", Self.codex, Can(pictures: true, interjects: true, ownTurns: true, saysStopped: true)),
                                       ("Grok", Self.grok, Can(pictures: true, interjects: false, ownTurns: false, saysStopped: true)),
                                       ("Gemini", Self.gemini, Can(pictures: false, interjects: false, ownTurns: false, saysStopped: false))] {
                let events = Self.conversation(seed: UInt64(seed), can)
                var want = Self.seen(Self.claude(events))
                if !can.saysStopped { for i in want.indices { want[i].stopped = false } }
                var got = Self.seen(write(events))
                if !can.saysStopped { for i in got.indices { got[i].stopped = false } }
                guard got != want else { continue }
                // Claude's stop is a step: text before it isn't an answer. Where the file has no stop, it's one.
                if !can.saysStopped, events.contains(.stop) { for i in want.indices { if want[i].answer != got[i].answer, want[i].answer.isEmpty { want[i].answer = got[i].answer } } }
                if got != want { Issue.record("\(name), seed \(seed): \(events)\n got \(got)\nwant \(want)"); return }
            }
        }
    }

    struct Can { let pictures: Bool, interjects: Bool, ownTurns: Bool, saysStopped: Bool }

    private static func conversation(seed: UInt64, _ can: Can) -> [Event] {
        var state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1
        func roll(_ n: Int) -> Int {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return Int(state % UInt64(n))
        }
        let words = ["continue", "Fix the build", "<div> is too wide", "# AGENTS.md is old, change it", "what's in\ntwo lines?", "yes"]
        var events: [Event] = [], n = 0
        func pictures() -> [String] { can.pictures && roll(3) == 0 ? (0...roll(2)).map { "/tmp/p\(n)-\($0).png" } : [] }
        for turn in 0..<(1 + roll(4)) {
            n += 1
            if turn > 0, can.ownTurns, roll(4) == 0 { events.append(.ownTurn) } else { events.append(.ask(words[roll(words.count)], pictures: pictures())) }
            for _ in 0..<roll(5) {
                n += 1
                switch roll(can.interjects ? 3 : 2) {
                case 0: events.append(.narrate("Step \(n)"))
                case 1: events.append(.tool("run \(n)"))
                default: if case .ownTurn = events.last { events.append(.tool("run \(n)")) } else { events.append(.interject(words[roll(words.count)] + " \(n)", pictures: pictures())) }
                }
            }
            if roll(5) == 0, events.last != .ownTurn { events.append(.stop) } else { events += [.answer("Answer \(n)"), .done] }
        }
        return events
    }

    // MARK: What only some apps do

    private func codexLines(_ payloads: [(String, [String: Any])]) -> Conversation {
        var mirror = AIMirror(ai: .openai), c = Conversation()
        for (type, payload) in payloads { mirror.lines(from: Self.json(["timestamp": Self.at, "type": type, "payload": payload])).forEach { c.ingest(line: $0) } }
        return c
    }
    private func user(_ text: String) -> (String, [String: Any]) { ("response_item", ["type": "message", "role": "user", "content": [["type": "input_text", "text": text]]]) }
    private func typed(_ text: String) -> (String, [String: Any]) {
        ("event_msg", ["type": "item_completed", "item": ["type": "UserMessage", "client_id": "c", "content": [["type": "text", "text": text]]]])
    }
    private func says(_ text: String, final: Bool = true) -> (String, [String: Any]) {
        ("response_item", ["type": "message", "role": "assistant", "phase": final ? "final_answer" : "commentary", "content": [["type": "output_text", "text": text]]])
    }
    private func event(_ type: String, _ rest: [String: Any] = [:]) -> (String, [String: Any]) { ("event_msg", ["type": type].merging(rest) { $1 }) }
    private let call = ("response_item", ["type": "function_call", "name": "exec_command", "call_id": "x", "arguments": "{\"cmd\":\"ls\"}"] as [String: Any])

    @Test func aMessageIsShownOnceWhicheverCopyComesFirst() {
        for copies in [[user("hi"), typed("hi")], [typed("hi"), user("hi")], [user("hi")], [typed("hi")]] {
            #expect(codexLines([event("task_started")] + copies + [says("Hello."), event("task_complete")]).turns.map(\.answer) == [["Hello."]])
        }
        // The same words again are another message.
        let twice = codexLines([event("task_started"), user("go"), typed("go"), says("One."), event("task_complete"), event("task_started"), user("go"), typed("go"), says("Two."), event("task_complete")])
        #expect(twice.turns.map(\.kind) == [.prompt("go"), .prompt("go")])
    }

    /// Only the copy for the AI, with the tags around a picture; and a message sent while it works, before its answer.
    @Test func aPictureWithoutTheAppsOwnCopy() {
        let picture: (String, [String: Any]) = ("response_item", ["type": "message", "role": "user", "content": [
            ["type": "input_text", "text": "<image name=[Image #1] path=\"/tmp/a.png\">"], ["type": "input_image", "image_url": "data:"],
            ["type": "input_text", "text": "</image>"], ["type": "input_text", "text": "[Image #1] this?"]]])
        let c = codexLines([event("task_started"), user("go"), says("Done."), event("task_complete"), event("task_started"), picture, call, says("Yes."), event("task_complete")])
        #expect(c.turns.map(\.kind) == [.prompt("go"), .prompt("[Image #1] this?")] && c.turns.map(\.answer) == [["Done."], ["Yes."]])
        #expect(c.turns.map(\.imagePaths) == [[], ["/tmp/a.png"]])
    }

    /// A chat an older version began, brought over: each message comes at the end of the turn before its own.
    @Test func aMessageAheadOfItsTurn() {
        func old(_ text: String) -> (String, [String: Any]) { ("response_item", ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": text]]]) }
        let c = codexLines([event("task_started"), user("one"), event("task_complete"), event("task_started"), call, old("First."), user("two"), event("task_complete"),
                            event("task_started"), call, old("Second."), event("task_complete")])
        #expect(c.turns.map(\.kind) == [.prompt("one"), .prompt("two")] && c.turns.map(\.answer) == [["First."], ["Second."]])
    }

    @Test func whyThereIsNoAnswer() {
        let c = codexLines([event("task_started"), user("go"), call, event("task_complete", ["error": ["message": "Out of credits."]]),
                            event("task_started"), event("task_complete", ["error": ["message": "Out of credits."]])])
        #expect(c.turns.map { $0.notes.map(\.text) } == [["Out of credits."], ["Out of credits."]] && c.turns.allSatisfy { $0.duration != nil })
    }

    @Test func whatTheEditorAddsIsLeftOut() {
        let c = codexLines([event("task_started"), user("# Context from my IDE setup:\n\n## Open tabs:\n- a.swift\n\n## My request for Codex:\nFix a.swift\n"), says("Done."), event("task_complete")])
        #expect(c.turns.map(\.kind) == [.prompt("Fix a.swift")])
    }

    @Test func anAnswerToAQuestionAfterItsTurn() {
        let reply = "<send_user_message_question_reply>\n{\"question\":\"Which size?\",\"answer\":\"King\"}\n</send_user_message_question_reply>"
        for before in [[says("Which size?"), event("task_complete", ["last_agent_message": "Which size?"]), event("task_started")], [says("Which size?")]] {
            let c = codexLines([event("task_started"), user("Plan it")] + before + [user(reply), says("King it is."), event("task_complete", ["last_agent_message": "King it is."])])
            #expect(c.turns.map(\.kind) == [.prompt("Plan it"), .notice("Your answer came in")])
            #expect(c.turns.map(\.answer) == [["Which size?"], ["King it is."]])
        }
    }

    /// Its app says what the answer was: it's what shows, whatever came after it or didn't come at all.
    @Test func theAnswerIsTheLastThing() {
        let never = codexLines([event("task_started"), user("go"), call, event("task_complete", ["last_agent_message": "Done."])])
        #expect(never.turns.map(\.answer) == [["Done."]])
        let before = codexLines([event("task_started"), user("go"), says("Done.", final: false), call, event("task_complete", ["last_agent_message": "Done."])])
        #expect(before.turns.map(\.answer) == [["Done."]])
        let plan = codexLines([event("task_started"), user("go"), says("<proposed_plan>\n# Plan\n1. Go\n</proposed_plan>"), event("task_complete", ["last_agent_message": "# Plan\n1. Go"])])
        #expect(plan.turns.map(\.answer) == [["# Plan\n1. Go"]])
    }

    @Test func summingUpWhenYouAsk() {
        let c = codexLines([event("task_started"), user("go"), says("Done."), event("task_complete"), event("task_started"), ("compacted", ["message": ""]), event("task_complete")])
        #expect(c.turns.map(\.kind) == [.prompt("go"), .compacted] && c.turns[0].answer == ["Done."])
        // By itself, on the way to an answer: nothing to say.
        let own = codexLines([event("task_started"), user("go"), call, ("compacted", ["message": ""]), says("Done."), event("task_complete")])
        #expect(own.turns.map(\.kind) == [.prompt("go")])
    }

    /// Stopped before a word came, your message goes back to the field: the turn before keeps its answer and its time.
    @Test func aMessageTakenBack() {
        let first = [event("task_started"), user("go"), says("Done."), event("task_complete")]
        let c = codexLines(first + [event("task_started"), user("wait"), event("turn_aborted", ["reason": "interrupted"]), event("thread_rolled_back", ["num_turns": 1])])
        #expect(c.turns.map(\.kind) == [.prompt("go")] && c.turns[0].answer == ["Done."])
        // Chat took it back before the file said anything.
        var mirror = AIMirror(ai: .openai), early = Conversation()
        for (i, (type, payload)) in (first + [event("task_started"), user("wait"), event("turn_aborted", ["reason": "interrupted"]), event("thread_rolled_back", ["num_turns": 1])]).enumerated() {
            if i == 6 { early.takeBackLast() }
            mirror.lines(from: Self.json(["timestamp": Self.at, "type": type, "payload": payload])).forEach { early.ingest(line: $0) }
        }
        #expect(early.turns.map(\.kind) == [.prompt("go")] && early.turns[0].answer == ["Done."] && early.turns[0].cutShort == nil)
        // An answer that came all the same brings it back.
        early.ingest(line: Self.json(["type": "assistant", "message": ["id": "m", "content": [["type": "text", "text": "Sure."]]]]))
        #expect(early.turns.map(\.answer) == [["Done."], ["Sure."]])
    }

    @Test func geminiGoesBackAndMakesRoom() {
        var mirror = AIMirror(ai: .google), c = Conversation()
        func line(_ o: [String: Any]) { mirror.lines(from: Self.json(o)).forEach { c.ingest(line: $0) } }
        func message(_ id: String, _ type: String, _ text: String) { line(["id": id, "timestamp": Self.at, "type": type, "content": text]) }
        message("0", "user", "<session_context>\nToday is…\n</session_context>")
        message("1", "user", "go"); message("2", "gemini", "Done.")
        message("3", "user", "wait")
        line(["$rewindTo": "3"])
        #expect(c.turns.map(\.kind) == [.prompt("go")])
        // What it forgets stays in Chat, once.
        line(["$patch": ["updates": [["id": "2", "content": "(cut)"]], "removeIds": ["1"], "orderIds": ["2"]]])
        message("4", "user", "next"); message("5", "gemini", "Sure.")
        #expect(c.turns.map(\.kind) == [.prompt("go"), .prompt("next")] && c.turns.map(\.answer) == [["Done."], ["Sure."]])
    }
}

/// Your own ChatGPT chats, held to the same promises by what their files say themselves: each message Codex notes
/// that you typed is in Chat, and each turn's answer as Codex gave it at the end shows as an answer. It says how
/// many, never what: `SHANNON_REAL_CHATS=1 swift test --filter RealChats`.
@Suite struct RealChats {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SHANNON_REAL_CHATS"] != nil)) func keepTheirMessagesAndAnswers() throws {
        let home = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions")
        var files = 0, typed = 0, lostMessages = 0, answers = 0, folded = 0, open = 0, own = 0, twice = 0, misplaced = 0
        for case let file as URL in FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil) ?? .init() where file.pathExtension == "jsonl" {
            var mirror = AIMirror(ai: .openai), c = Conversation(), tail = LineTail(), sent: [String: Int] = [:], given: [String: Int] = [:], helper = false
            func words(_ text: String) -> String { text.filter { !$0.isWhitespace } }
            tail.read(file.path) { line, _ in
                if let obj = TranscriptLine.object(line, whole: true), let payload = obj["payload"] as? [String: Any] {
                    if obj["type"] as? String == "session_meta", payload["source"] is [String: Any] { helper = true }
                    if let item = payload["item"] as? [String: Any], item["type"] as? String == "UserMessage", item["client_id"] is String {
                        let text = (item["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
                        if AIMirror.codexAnswers(text) == nil { sent[words(text.components(separatedBy: "## My request for Codex:").last!), default: 0] += 1 }
                    }
                    if payload["type"] as? String == "task_complete", let last = payload["last_agent_message"] as? String, !words(last).isEmpty {
                        given[words(AIMirror.codexCitations(last, cwd: mirror.cwd)), default: 0] += 1
                    }
                }
                mirror.lines(from: line).forEach { c.ingest(line: $0) }
            }
            guard !helper else { continue }
            files += 1
            var shown: [String: Int] = [:], answered: [String] = []
            for turn in c.turns {
                if case .prompt(let text) = turn.kind { shown[words(text), default: 0] += 1 } else { own += 1 }
                turn.messages.forEach { shown[words($0), default: 0] += 1 }
                answered.append(words(turn.answer.joined()))
            }
            for (text, count) in sent { typed += count; lostMessages += max(0, count - (shown[text] ?? 0)); twice += max(0, (shown[text] ?? 0) - count) }
            // A turn with a message of yours and nothing at all after it, where another has work and no message.
            for (a, b) in zip(c.turns, c.turns.dropFirst()) {
                if case .prompt = a.kind, a.steps.isEmpty, case .notice = b.kind { misplaced += 1 }
            }
            for (text, count) in given { answers += count; folded += max(0, count - answered.count { $0.contains(text) }) }
            open += c.turns.dropLast().count { $0.duration == nil }
        }
        print("REAL files \(files), your messages \(typed) lost \(lostMessages) twice \(twice), answers \(answers) folded \(folded), turns left open \(open), turns of its own \(own), work away from its message \(misplaced)")
        #expect(lostMessages == 0 && folded == 0 && twice == 0 && open == 0 && misplaced == 0)
    }
}
