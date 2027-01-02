import Foundation
import Testing
@testable import ShannonCore

@Suite("What a chat used, and holds") struct UsageTests {
    private typealias F = ChatFile

    @Test("an answer written in two lines counts once; an agent's counts, but isn't what the chat holds") func tokens() {
        var usage = ClaudeUsage()
        let used = ["input_tokens": 2, "cache_creation_input_tokens": 500, "cache_read_input_tokens": 240_000, "output_tokens": 458]
        usage.read(F.claude("m1", at: 0, [["type": "thinking"]], model: "claude-opus-5-5", usage: used), F.claude("m1", at: 1, [F.says("Hi")], model: "claude-opus-5-5", usage: used))
        #expect(usage.tokens.output == 458 && usage.tokens.cacheRead == 240_000 && usage.contextTokens == 240_502)
        #expect(usage.contextWindow == (1_000_000, .observed)) // it wouldn't fit in the usual one
        usage.read(F.claude("s1", model: "claude-haiku", usage: ["input_tokens": 10, "output_tokens": 5], ["isSidechain": true]))
        #expect(usage.tokens.output == 463 && usage.contextTokens == 240_502 && usage.model == "claude-opus-5-5")
    }

    @Test("compacted, it holds less at once; an agent compacted changes nothing") func compacting() {
        var usage = ClaudeUsage()
        usage.read(F.claude("m1", usage: ["input_tokens": 2, "cache_read_input_tokens": 374_769]))
        #expect(usage.contextTokens == 374_771)
        usage.read(F.system("compact_boundary", ["compactMetadata": ["trigger": "manual", "preTokens": 374_771, "postTokens": 19_748]]),
                   F.system("compact_boundary", ["isSidechain": true, "compactMetadata": ["postTokens": 5]]))
        #expect(usage.contextTokens == 19_748 && usage.contextWindow == (1_000_000, .observed))
    }

    @Test("only what you typed counts as a message of yours") func messages() {
        var usage = ClaudeUsage()
        usage.read(F.you("fix the bug", at: 0), F.back("t", "ok", [String: Any]()), F.you("<command-name>/clear</command-name>"),
                   F.you("Caveat", ["isMeta": true]), F.you("an agent's task", ["isSidechain": true]),
                   F.line("user", at: 300, ["message": ["role": "user", "content": [F.says("and ship it"), ["type": "image"]]]]), F.system("turn_duration", ["durationMs": 192_000]))
        #expect(usage.prompts == 2 && usage.lastPromptAt == F.ten + 300 && usage.lastTurnDuration == 192)
    }

    @Test("how much its model holds: what Claude Code said of it beats every guess") func window() {
        var usage = ClaudeUsage()
        #expect(usage.contextWindow == (200_000, .assumed))
        usage.lastUsedWindow = 200_000
        #expect(usage.contextWindow == (200_000, .lastUsed))
        usage.catalogWindow = 1_000_000
        #expect(usage.contextWindow == (1_000_000, .catalog))
        usage.catalogWindow = nil
        usage.read(F.printed(" \u{1b}[1mContext Usage\u{1b}[22m  Opus 5.5 (1M context)\n claude-opus-5-5[1m]"))
        #expect(usage.contextWindow == (1_000_000, .declared))
        // Told of another model, not of its size: 200,000 it is, unless the list knows.
        usage.read(F.printed("Set model to Sonnet 5"))
        #expect(usage.contextWindow == (200_000, .declared))
        usage.catalogWindow = 1_000_000
        #expect(usage.contextWindow == (1_000_000, .catalog))
    }

    @Test("the sizes in Claude Code's own files") func files() {
        let models: [[String: Any]] = [["id": "claude-opus-5-5", "runtime": ["max_input_tokens": 1_000_000]], ["id": "claude-haiku-4-5", "runtime": ["max_input_tokens": 200_000]], ["id": "claude-x"]]
        let catalog = Data(F.json(["catalog": ["config": ["models": models]]]).utf8)
        #expect(["claude-opus-5-5", "claude-haiku-4-5-20251001", "claude-x", "claude-sonnet-5-5"].map { ClaudeFiles.window(of: $0, inCatalog: catalog) } == [1_000_000, 200_000, nil, nil])
        let used: [String: Any] = ["/srv": ["lastModelUsage": ["claude-haiku-4-5": [:], "claude-opus-5-5[1m]": [:]]], "/old": ["lastModelUsage": ["claude-opus-5-5": [:]]]]
        let claude = Data(F.json(["projects": used]).utf8)
        #expect(["/srv", "/old", "/none"].map { ClaudeFiles.window(of: "claude-opus-5-5", lastUsedIn: $0, claudeJSON: claude) } == [1_000_000, 200_000, nil])
    }

    @Test("the focus view is as you last set it") func focusView() {
        var usage = ClaudeUsage()
        #expect(usage.focusView == nil)
        for (words, on) in [("enabled", true), ("disabled", false)] {
            usage.read(F.printed("Focus view " + words))
            #expect(usage.focusView == on)
        }
    }
}

@Suite("What Claude leaves running") struct SideWorkTests {
    private typealias F = ChatFile
    private func agent(_ id: String, _ more: [String: Any] = [:]) -> [String: Any] { F.calls(id, "Agent", more.merging(["description": id]) { a, _ in a }) }

    @Test("a command in the background, until it fails, is stopped, or another turn starts others") func commands() {
        var usage = ClaudeUsage()
        func left(_ id: String, _ task: String) -> String {
            F.back(id, at: 1, "Command running in background with ID: \(task). Output is being written to: /tmp/x/tasks/\(task).output. You will be notified.",
                   ["stdout": "", "backgroundTaskId": task])
        }
        usage.read(F.claude("m1", at: 0, [
            F.calls("dev", "Bash", ["command": "npm run dev", "description": "Start the dev server", "run_in_background": true]),
            F.calls("test", "Bash", ["command": "npm test", "run_in_background": true]), F.calls("ls", "Bash", ["command": "ls"]),
        ]), left("dev", "b1"), left("test", "b2"))
        #expect(usage.side.shells.map(\.description) == ["Start the dev server", "npm test"] && usage.side.runningShells == 2 && usage.side.agents.isEmpty)
        #expect(usage.side.shells[0].taskID == "b1" && usage.side.shells[0].outputFile == "/tmp/x/tasks/b1.output")

        usage.read(F.you(F.news(call: "test", task: "b2", status: "failed", "<summary>Background command \"npm test\" failed with exit code 1</summary>"), at: 41))
        let test = usage.side.shells[1]
        #expect(test.status == .failed && test.exit == "exit code 1" && test.duration == 40) // from when it was started, not asked for
        usage.read(F.claude("m2", at: 120, [F.calls("k", "TaskStop", ["task_id": "b1"])]), F.back("k", at: 121, "stopped", ["task_id": "b1"]))
        #expect(usage.side.shells[0].status == .stopped)

        usage.read(F.you("run it again"), F.claude("m3", [F.calls("dev2", "Bash", ["command": "npm run dev", "run_in_background": true])]))
        #expect(usage.side.shells.map(\.id) == ["dev2"])
    }

    @Test("agents, one Claude waits for and one it doesn't, from their start to their end") func agents() {
        var usage = ClaudeUsage()
        usage.read(F.claude("m1", at: 0, [agent("find", ["subagent_type": "Explore"]), agent("prices", ["run_in_background": true]), F.calls("ls", "Bash")]),
                   F.back("prices", at: 1, "Async agent launched", ["status": "async_launched", "agentId": "a2"]),
                   F.back("find", at: 90, "found it", ["status": "completed", "totalDurationMs": 90_000, "totalTokens": 41_000, "totalToolUseCount": 12]))
        #expect(usage.side.agents.map(\.id) == ["find", "prices"] && usage.side.agents.map(\.status) == [.completed, .running] && usage.side.agents[1].background)
        let find = usage.side.agents[0]
        #expect(find.type == "Explore" && find.duration == 90 && find.totalTokens == 41_000 && find.toolUses == 12)
        usage.read(F.you(F.news(call: "prices", task: "a2", status: "completed"), at: 300, ["origin": ["kind": "task-notification"]]))
        #expect(usage.side.agents[1].status == .completed && usage.side.agents[1].duration == 300)
        #expect(usage.prompts == 0) // nobody typed any of that
    }

    @Test("an agent Claude writes to again goes on, on the same line, timed from then") func goingOn() {
        var usage = ClaudeUsage()
        let over = F.news(call: "t1", task: "a1", status: "completed")
        usage.read(F.claude("m1", at: 0, [agent("t1", ["run_in_background": true])]), F.back("t1", at: 1, "launched", ["status": "async_launched", "agentId": "a1"]), F.you(over, at: 120))
        #expect(usage.side.agents.map(\.status) == [.completed] && usage.side.agents[0].agentID == "a1")
        usage.read(F.claude("m2", at: 180, [F.calls("s1", "SendMessage", ["to": "a1", "message": "keep going"])]),
                   F.back("s1", at: 181, "Resuming agent a1", ["success": true, "resumedAgentId": "a1"]))
        #expect(usage.side.agents.map(\.status) == [.running] && usage.side.agents[0].finishedAt == nil)
        usage.read(F.you(over, at: 241))
        #expect(usage.side.agents[0].status == .completed && usage.side.agents[0].duration == 60)
    }

    @Test("news that waited for Claude to be free is dated from when it came, and can come two at a time") func waitingNews() {
        var usage = ClaudeUsage()
        func over(_ id: String) -> String {
            F.news(call: id, status: "completed", "<usage><subagent_tokens>41475</subagent_tokens><tool_uses>1</tool_uses><duration_ms>6121</duration_ms></usage>")
        }
        for id in ["q", "a", "b"] { usage.read(F.claude("m" + id, at: 0, [agent(id, ["run_in_background": true])])) }
        usage.read(F.queued(over("q"), at: 47),
                   F.line("attachment", at: 90, ["attachment": ["type": "queued_command", "commandMode": "task-notification", "prompt": over("q")]]))
        let first = usage.side.agents[0]
        #expect(first.status == .completed && first.duration == 6.121 && first.finishedAt == F.ten + 47 && first.totalTokens == 41_475 && first.toolUses == 1)
        usage.read(F.you(over("a") + over("b")))
        #expect(usage.side.agents.allSatisfy { $0.status == .completed })
    }

    /// Each step is what happens, and the agents listed after it.
    @Test("the list starts over with a new message, unless one failed or still runs") func startingOver() {
        func start(_ id: String) -> String { F.claude("m" + id, [agent(id)]) }
        func end(_ id: String, failed: Bool = false) -> String { F.back(id, failed: failed, ["status": failed ? "failed" : "completed"]) }
        let next = F.you("next task")
        var usage = ClaudeUsage()
        for (lines, listed) in [
            ([next, start("a"), start("b"), end("a"), end("b")], "ab"), ([next, start("c")], "c"), ([start("d")], "cd"),
            ([end("c"), end("d", failed: true), next, start("e")], "cde"), ([next, start("f")], "cdef"),
        ] {
            lines.forEach { usage.read($0) }
            #expect(usage.side.agents.map(\.id).joined() == listed)
        }
    }

    @Test("what an earlier Claude started never says it's over: it doesn't count as running") func leftByAnother() {
        var usage = ClaudeUsage(processStart: F.ten - 600)
        usage.read(F.claude("m1", at: -3600, [agent("old", ["run_in_background": true]), F.calls("watch", "Monitor")]))
        #expect(usage.side.runningNow == [] && usage.side.agents.map(usage.side.isStale) == [true])
        usage.read(F.you("after coming back"), F.claude("m2", at: 0, [agent("new")]))
        #expect(usage.side.agents.map(\.id) == ["new"])
    }

    @Test("a workflow you refused doesn't run, and a monitor does until Claude stops it") func monitors() {
        var usage = ClaudeUsage()
        usage.read(F.claude("m1", at: 0, [F.calls("w", "Workflow"), F.calls("n", "Monitor")]), F.back("w", at: 1, "The user refused", failed: true, "Error: refused"),
                   F.back("n", at: 2, "watching", ["taskId": "k2"]))
        #expect(usage.side.runningNow == ["1 monitor"])
        usage.read(F.claude("m2", at: 300, [F.calls("s", "TaskStop", ["task_id": "k2"])]), F.back("s", at: 301, "stopped", ["task_id": "k2"]))
        #expect(usage.side.runningNow == [])
    }

    @Test("what an agent did, step by step") func steps() {
        var agent = SubagentActivity()
        agent.read(F.you("Run `sleep 4`, then reply: done"), F.claude("1", [["type": "thinking", "thinking": "hmm"]], model: "claude-haiku-4-5"),
                   F.claude("2", [F.calls("t1", "Bash", ["command": "sleep 4", "description": "Sleep"])]), F.back("t1", "a\nb\nc\nd\ne\nf\ng\nh"),
                   F.claude("3", [F.calls("t2", "Read", ["file_path": "/etc/hosts"])]), F.back("t2", [F.says("denied")], failed: true), F.claude("4", [F.says("done")]))
        #expect(agent.model == "claude-haiku-4-5")
        #expect(agent.entries == [
            .task("Run `sleep 4`, then reply: done"), .tool(.init(id: "t1", name: "Bash", summary: "sleep 4", result: "a\nb\nc\nd\ne\nf\n… +2 lines")),
            .tool(.init(id: "t2", name: "Read", summary: "/etc/hosts", result: "denied", failed: true)), .text("done"),
        ])
    }
}

/// Claude Code calls itself at work ("shell", "busy") as long as anything it started is, answered or not.
@Suite("Answered, with work left running") struct AnsweredTests {
    private typealias F = ChatFile

    private func chat(_ state: String, _ usage: ClaudeUsage) -> AgentSnapshot {
        AgentSnapshot(record: ClaudeSessionRecord(pid: 1, id: "s", state: state), transcript: nil, terminal: nil, usage: usage)!
    }

    @Test("with a command in the background, its last answer is enough to know") func command() {
        var usage = ClaudeUsage()
        usage.read(F.you("start both servers", at: 0), F.claude("m1", at: 5, [F.calls("b", "Bash", ["command": "npm run dev", "run_in_background": true])]))
        #expect(chat("shell", usage).status == .busy && !chat("shell", usage).backgroundWork)
        usage.read(F.claude("m2", at: 9, [F.says("Both are up.")], ends: true))
        #expect(chat("shell", usage).status == .idle && chat("shell", usage).backgroundWork)
        usage.read(F.you("now run the tests", at: 120))
        #expect(chat("shell", usage).status == .busy)
    }

    @Test("or that the turn is timed; then Claude can start one by itself") func timed() {
        var usage = ClaudeUsage()
        usage.read(F.you("fix the tabs", at: 0))
        #expect(chat("shell", usage).status == .busy && !chat("shell", usage).backgroundWork)
        usage.read(F.system("turn_duration", at: 560, ["durationMs": 525_754]))
        #expect(chat("shell", usage).status == .idle && chat("shell", usage).backgroundWork)
        var alone = usage
        alone.read(F.claude("m9", at: 700, [F.calls("b9", "Bash")]))
        usage.read(F.you("push to dev", at: 1000))
        #expect([alone, usage].map { chat("shell", $0).status } == [.busy, .busy])
    }

    @Test("with an agent in the background, until it reports back") func agent() {
        var usage = ClaudeUsage()
        usage.read(F.you("research pricing", at: 0), F.claude("m1", at: 5, [
            F.calls("t", "Agent", ["description": "Research pricing", "run_in_background": true]), F.calls("b", "Bash", ["command": "npm run dev", "run_in_background": true]),
        ]), F.back("t", at: 6, "Async agent launched", ["status": "async_launched", "agentId": "a1"]))
        #expect(chat("busy", usage).status == .busy)
        usage.read(F.claude("m2", at: 9, [F.says("Started.")], ends: true), F.system("turn_duration", at: 9.5, ["durationMs": 9000]))
        #expect(chat("busy", usage).status == .idle && chat("busy", usage).backgroundSummary == "1 shell and 1 agent still running")
        usage.read(F.you(F.news(call: "t", status: "completed"), at: 300))
        #expect(chat("busy", usage).status == .busy)
        // With nothing left running, busy is Claude itself.
        var bare = ClaudeUsage()
        bare.read(F.system("turn_duration", at: 9.5, ["durationMs": 9000]))
        #expect(chat("busy", bare).status == .busy)
    }

    @Test("with a workflow and a monitor, each until its own end") func watching() {
        var usage = ClaudeUsage()
        usage.read(F.you("review it and watch the deploy", at: 0),
                   F.claude("m1", at: 5, [F.calls("w", "Workflow", ["script": "x"]), F.calls("n", "Monitor", ["command": "tail -f log", "description": "deploy"])]),
                   F.back("w", at: 6, "launched", ["status": "async_launched", "taskId": "k1"]), F.back("n", at: 6.5, "watching", ["taskId": "k2", "persistent": true, "timeoutMs": 0]))
        #expect(chat("busy", usage).status == .busy && !chat("busy", usage).backgroundWork)
        usage.read(F.claude("m2", at: 9, [F.says("Both started.")], ends: true))
        for state in ["busy", "idle"] {
            #expect(chat(state, usage).status == .idle && chat(state, usage).backgroundSummary == "1 workflow and 1 monitor still running")
        }
        // Something it saw, which has no status, isn't its end.
        usage.read(F.queued(F.news(task: "k2", status: nil, "<summary>Monitor event</summary>\n<event>deployed</event>"), at: 60))
        #expect(usage.side.running(.monitor) == 1)
        usage.read(F.queued(F.news(call: "w", task: "k1", status: "completed"), at: 120))
        #expect(usage.side.runningNow == ["1 monitor"])
        usage.read(F.queued(F.news(task: "k2", status: "stopped"), at: 180))
        #expect(usage.side.runningNow == [] && !chat("idle", usage).backgroundWork)
    }
}
