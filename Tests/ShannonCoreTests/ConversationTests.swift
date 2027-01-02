import Foundation
import Testing
@testable import ShannonCore

struct ConversationTests {
    /// Stopped before an answer and written again: Claude Code keeps both in its file, side by side.
    @Test func aMessageWrittenAgain() {
        func prompt(_ text: String, after: String?) -> [String: Any] {
            var line: [String: Any] = ["type": "user", "message": ["role": "user", "content": text]]
            line["parentUuid"] = after
            return line
        }
        func words(_ c: Conversation) -> [String] { c.turns.compactMap { if case .prompt(let t) = $0.kind { t } else { nil } } }
        var c = Conversation()
        c.ingest(prompt("bug?", after: "a"))
        c.ingest(prompt("bug? this one", after: "a"))
        #expect(words(c) == ["bug? this one"])
        c.ingest(["type": "assistant", "message": ["id": "m", "content": [["type": "text", "text": "Fixed."]]]])
        // Answered, or after something else: both stay.
        c.ingest(prompt("and this", after: "a"))
        c.ingest(prompt("and that", after: "b"))
        #expect(words(c) == ["bug? this one", "and this", "and that"])
        c.takeBackLast()
        #expect(words(c) == ["bug? this one", "and this"])
        // The first messages of a chat have none before them.
        var new = Conversation()
        new.ingest(prompt("one", after: nil)); new.ingest(prompt("two", after: nil))
        #expect(words(new) == ["one", "two"])
    }

    private typealias F = ChatFile
    private func chat(_ lines: String...) -> Conversation {
        var made = Conversation()
        lines.forEach { made.ingest(line: $0) }
        return made
    }

    @Test("a turn is what you asked, the work, and the answer") func aTurn() throws {
        let read = chat(
            F.line("permission-mode", ["permissionMode": "plan"]),
            F.you("sort the recipes by season", at: 0),
            F.claude("m1", [F.says("I'll see how they're stored."), F.calls("look", "Bash", ["command": "pytest -q"])]),
            F.back("look", "31 passed"),
            F.claude("m2", [F.calls("fix", "Edit", ["file_path": "/kitchen/recipes.py", "old_string": "by_name\nby_date", "new_string": "by_season"])]),
            F.back("fix"),
            F.claude("m3", [F.says("They're in order: **soups** come first in winter.")], ends: true),
            F.system("turn_duration", at: 96.5, ["durationMs": 96_500]),
            // Not said in this chat: an agent's own line, and a reminder from Claude Code.
            F.claude("m4", [F.says("from an agent")], ["isSidechain": true]),
            F.you("<system-reminder>keep it short</system-reminder>"))
        #expect(read.permissionMode == "plan" && read.turns.count == 1)
        let turn = try #require(read.turns.first)
        #expect(turn.kind == .prompt("sort the recipes by season") && turn.duration == 96.5)
        #expect(turn.work.count == 3 && turn.answer == ["They're in order: **soups** come first in winter."])
        #expect(turn.workSummary == "Ran the tests, changed 1 file")
        let calls = turn.steps.compactMap { if case .tool(let call) = $0 { call } else { nil } }
        #expect(calls.map(\.id) == ["look", "fix"] && calls[0].result == "31 passed" && calls[1].removed == 2 && calls[1].added == 1)
    }

    @Test("what Claude wrote before a question stays with it") func beforeAQuestion() {
        let questions: [[String: Any]] = [["question": "Which oven?", "options": [["label": "Gas"], ["label": "Wood"]]], ["question": "How many?", "options": [["label": "Six"]]]]
        var read = chat(F.you("plan the dinner"),
                        F.claude("m1", [F.says("Two things to settle first."), F.calls("ask", "AskUserQuestion", ["questions": questions])]))
        #expect(read.turns[0].asked == [.init(id: "ask", text: ["Two things to settle first."], answers: [])])
        read.ingest(line: F.back("ask", #"Your questions have been answered: "Which oven?"="Wood", "How many?"="Six". Go on with these."#))
        read.ingest(line: F.claude("m2", [F.says("Six pizzas, then.")], ends: true))
        #expect(read.turns[0].asked[0].answers == [.init(question: "Which oven?", answer: "Wood"), .init(question: "How many?", answer: "Six")])
        #expect(read.turns[0].answer == ["Six pizzas, then."])
    }

    @Test("a picture's file is known from the line after it") func picturesFiles() {
        func file(_ path: String) -> String { F.line("user", ["isMeta": true, "message": ["content": [F.says("[Image: source: \(path)]")]]]) }
        let read = chat(
            F.line("user", ["message": ["content": [F.says("[Image #1] the menu"), ["type": "image", "source": [:] as [String: Any]]]]]), file("/menus/first draft.png"),
            F.claude("m1", [F.calls("list", "Bash", ["command": "ls /menus"])]),
            F.line("attachment", ["attachment": ["type": "queued_command", "commandMode": "prompt", "prompt": [F.says("[Image #2] with prices"), ["type": "image"]]] as [String: Any]]),
            file("/menus/prices.png"))
        #expect(read.turns.count == 1 && read.turns[0].images == 1 && read.turns[0].imagePaths == ["/menus/first draft.png"])
        #expect(read.turns[0].steps.last == .message("[Image #2] with prices", images: ["/menus/prices.png"]))
    }

    @Test("a rewritten file shows what changed in it, with its lines' numbers") func rewrittenFile() throws {
        let patch: [[String: Any]] = [["oldStart": 4, "oldLines": 2, "newStart": 4, "newLines": 3, "lines": [" flour", "-salt", "+sea salt", "+yeast"]],
                                      ["oldStart": 20, "oldLines": 1, "newStart": 21, "newLines": 1, "lines": [" bake"]]]
        let read = chat(F.you("better bread"),
                        F.claude("m1", [F.calls("w", "Write", ["file_path": "/kitchen/bread.md", "content": "flour\nsea salt\nyeast\nbake\n"])]),
                        F.back("w", "ok", ["type": "update", "structuredPatch": patch]))
        guard case .tool(let call)? = read.turns.first?.steps.first else { Issue.record("its call isn't there"); return }
        #expect(call.added == 2 && call.removed == 1)
        #expect(call.diff.map(\.kind) == [.context, .removed, .added, .added, .gap, .context])
        #expect(call.diff.map(\.text) == ["flour", "salt", "sea salt", "yeast", "", "bake"])
        #expect(call.diff.map(\.number) == [4, 5, 5, 6, nil, 21])
    }

    @Test("a new file is numbered from one") func newFile() {
        let call = Conversation.toolCall(id: "w", name: "Write", input: ["file_path": "/kitchen/list.txt", "content": "eggs\nmilk\n"])
        #expect(call.added == 2 && call.diff.map(\.number) == [1, 2])
    }

    @Test("commands, news and a chat summed up are turns of their own") func otherTurns() {
        var read = chat(
            F.you("<command-name>/effort</command-name>\n<command-args>low</command-args>"),
            F.you("<local-command-stdout>Set effort to low</local-command-stdout>"),
            F.you(F.news(call: "a7", status: "completed", "<summary>Agent \"Taste\" finished</summary>")),
            F.system("compact_boundary", ["content": "Conversation compacted"]),
            F.you("This session is being continued…", ["isCompactSummary": true]))
        #expect(read.turns.map(\.kind) == [.prompt("/effort low"), .notice("Agent \"Taste\" finished"), .compacted])
        // Something pasted, as all Shannon sends, is still what you said.
        let pasted = F.you("\n\n<pasted_content id=\"c41\">\nthe oven won't light\n</pasted_content id=\"c41\">")
        read.ingest(line: pasted)
        #expect(read.turns.last?.kind == .prompt("the oven won't light"))
        var usage = ClaudeUsage()
        usage.ingest(line: pasted)
        #expect(usage.prompts == 1)
    }

    @Test("what the app said beside the chat shows in it") func whatTheAppSaid() {
        func lost(_ times: Int) -> String { F.system("api_error", ["retryAttempt": times, "maxRetries": 8]) }
        var read = chat(
            F.you("<command-name>/effort</command-name>\n<command-args>low</command-args>"),
            F.you("<local-command-stdout>\u{1B}[1mSet effort to low\u{1B}[22m</local-command-stdout>"),
            F.you("<bash-input>ls pantry</bash-input>"),
            F.you("<bash-stdout>rice\nbeans</bash-stdout><bash-stderr>no jam</bash-stderr>"),
            F.system("local_command", ["content": "<command-name>/focus</command-name>"]), F.printed("Focus view enabled"),
            F.you("carry on"), F.system("informational", ["level": "warning", "content": "Nearly at your limit"]), lost(1), lost(2))
        func notes(_ turn: Int) -> [String] { read.turns[turn].notes.map { ($0.isError ? "! " : "") + $0.text } }
        #expect(read.turns.map(\.kind) == [.prompt("/effort low"), .prompt("! ls pantry"), .prompt("carry on")])
        #expect(notes(0) == ["Set effort to low"] && notes(1) == ["rice\nbeans", "! no jam"])
        #expect(notes(2) == ["Nearly at your limit", "! Claude can’t be reached. Trying again (try 2 of 8)"])
        // Back again: the answer takes the place of the wait, and the notice doesn't cut it off.
        read.ingest(line: F.claude("m1", [F.says("Soup it is.")], ends: true))
        #expect(notes(2) == ["Nearly at your limit"] && read.turns[2].answer == ["Soup it is."])
    }

    /// One of the lines Claude Code writes when an agent ends: its report, addressed to Claude.
    private func report(_ id: String, queued: Bool, name: String = "general-purpose") -> String {
        let text = #"<agent-message from=\"\#(id)\">\n[Subagent hand-back] The text below is the final report of a subagent.\n  All **done**, see <summary>x</summary>.\n</agent-message>"#
        let origin = #""origin":{"kind":"peer","from":"\#(id)","senderTaskId":"\#(id)","handback":true,"name":"\#(name)"}"#
        return queued
            ? #"{"type":"attachment","attachment":{"type":"queued_command","commandMode":"prompt","isMeta":true,\#(origin),"prompt":"\#(text)"}}"#
            : #"{"type":"user","isMeta":true,\#(origin),"message":{"role":"user","content":"Another Claude session sent a message:\n\#(text)"}}"#
    }

    private func finished(_ id: String, _ what: String, queued: Bool) -> String {
        let text = #"<task-notification>\n<task-id>\#(id)</task-id>\n<status>completed</status>\n<summary>Agent \"\#(what)\" finished</summary>\n</task-notification>"#
        return queued ? #"{"type":"attachment","attachment":{"type":"queued_command","commandMode":"task-notification","prompt":"\#(text)"}}"#
            : #"{"type":"user","origin":{"kind":"task-notification"},"message":{"role":"user","content":"\#(text)"}}"#
    }

    private func conversation(_ lines: [String]) -> Conversation {
        var c = Conversation()
        lines.forEach { c.ingest(line: $0) }
        return c
    }

    private let asked = #"{"type":"user","message":{"role":"user","content":"compare the prices"}}"#
    private func says(_ text: String) -> String { #"{"type":"assistant","message":{"content":[{"type":"text","text":"\#(text)"}]}}"# }
    private func starts(_ id: String, _ what: String) -> [String] {
        [#"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"call-\#(id)","name":"Agent","input":{"description":"\#(what)","prompt":"go"}}]}}"#,
         #"{"type":"user","toolUseResult":{"status":"async_launched","agentId":"\#(id)"},"message":{"content":[{"type":"tool_result","tool_use_id":"call-\#(id)","content":"Launched"}]}}"#]
    }

    @Test("agents that end while Claude works leave your message, and its answer") func reportsWhileWorking() {
        let c = conversation([asked, says("I'll start two agents.")] + starts("a1", "Read shop A") + starts("a2", "Read shop B")
            + [says("Waiting for both."), report("a1", queued: true), finished("a1", "Read shop A", queued: true), says("One is back.")]
            + starts("a3", "Check it") + [finished("a2", "Read shop B", queued: true), says("Shop B is cheaper.")])
        #expect(c.turns.count == 1)
        #expect(c.turns[0].kind == .prompt("compare the prices"))
        #expect(c.turns[0].answer == ["Shop B is cheaper."])
        #expect(c.turns[0].messages.isEmpty)
        // Each is told once among the steps.
        #expect(c.turns[0].steps.filter { if case .notice = $0 { true } else { false } }
            == [.notice(#"Agent "Read shop A" finished"#), .notice(#"Agent "Read shop B" finished"#)])
    }

    @Test("agents that end once Claude has answered wake it, with a line each and the answer before kept") func reportsAfterTheAnswer() {
        let start = [asked] + starts("a1", "Read shop A") + starts("a2", "Read shop B") + [says("I'm on it.")]
        for lines in [[report("a1", queued: false), finished("a1", "Read shop A", queued: true), report("a2", queued: true), finished("a2", "Read shop B", queued: true)],
                      [finished("a1", "Read shop A", queued: false), finished("a2", "Read shop B", queued: false), report("a1", queued: false), report("a2", queued: false)]] {
            let c = conversation(start + lines + [says("Shop B is cheaper.")])
            #expect(c.turns.map(\.kind) == [.prompt("compare the prices"), .notice(#"Agent "Read shop A" finished"#), .notice(#"Agent "Read shop B" finished"#)])
            #expect(c.turns[0].answer == ["I'm on it."])
            #expect(c.turns[2].answer == ["Shop B is cheaper."])
        }
    }

    @Test("a report without Claude Code's own line says which agent it was, if that's known") func reportAlone() {
        #expect(conversation([asked] + starts("a1", "Read shop A") + [says("On it."), report("a1", queued: false)]).turns.last?.kind == .notice(#"Agent "Read shop A" finished"#))
        #expect(conversation([asked, says("On it."), report("a9", queued: false)]).turns.last?.kind == .notice("An agent finished"))
        // Woken again later, the same agent is told again.
        let c = conversation([asked, says("On it."), finished("a1", "Look", queued: false), says("More."), finished("a1", "Look", queued: false)])
        #expect(c.turns.count == 3)
    }

    @Test("a message from another chat is a line; yours stay whole") func otherChats() {
        let text = #"<cross-session-message from=\"uds:/tmp/1.sock\" from-name=\"Marketing\">\nIs it done?\n</cross-session-message>"#
        let origin = #""origin":{"kind":"peer","from":"uds:/tmp/1.sock","name":"Marketing","body":"Is it done?"}"#
        var c = conversation([asked, says("Yes."), #"{"type":"user","isMeta":true,\#(origin),"message":{"role":"user","content":"\#(text)"}}"#])
        #expect(c.turns.last?.kind == .notice("Message from “Marketing”"))
        // As older versions wrote them, without saying who from.
        c = conversation([asked, says("Yes.")] + starts("a1", "x") + [#"{"type":"attachment","attachment":{"type":"queued_command","commandMode":"prompt","prompt":"\#(text)"}}"#])
        #expect(c.turns.last?.steps.last == .notice("Message from “Marketing”"))
        c = conversation([asked] + starts("a1", "x") + [#"{"type":"attachment","attachment":{"type":"queued_command","commandMode":"prompt","origin":{"kind":"human"},"prompt":"<agent-message from=\"a\"> shows in my chat"}}"#])
        #expect(c.turns.last?.messages == [#"<agent-message from="a"> shows in my chat"#])
    }

    @Test("reading from the middle of a turn, an agent's line isn't where a turn starts") func startingMidTurn() {
        #expect(conversation([finished("a1", "Look", queued: true), says("Done.")]).turns.map(\.kind) == [.notice(Conversation.earlier)])
    }

    @Test("Claude counts as working from when a report wakes it") func reportWakes() {
        var u = ClaudeUsage()
        u.ingest(line: #"{"type":"assistant","timestamp":"2026-12-23T10:00:00.000Z","message":{"id":"m1","model":"claude-opus-5-6","stop_reason":"end_turn","usage":{"input_tokens":10,"output_tokens":5},"content":[{"type":"text","text":"On it."}]}}"#)
        #expect(u.turnEnded)
        u.ingest(line: report("a1", queued: false).replacingOccurrences(of: #""type":"user","#, with: #""type":"user","timestamp":"2026-12-23T10:05:00.000Z","#))
        #expect(!u.turnEnded)
        #expect(u.prompts == 0)
    }

    @Test func findsChoicesWithClaudesPicks() {
        let md = """
        **Three choices before I build:**
        1. **Where it lives:**
           - (a) a toggle that swaps the pane (my pick)
           - (b) the Reader in the right sidebar
        2. **Typing in Reader mode:**
           - (a) a prompt field at the bottom (my pick)
           - (b) any key flips back to the terminal

           Claude's own dialogs would still mean flipping to the terminal.
        3. **What's open by default:**
           - (a) work folded, answers open (my pick)
           - (b) everything open
           - (c) only the latest turn's work open

        If you pick something different, tell me.
        """
        let qs = ChoiceQuestion.parse(md)
        #expect(qs.map(\.title) == ["Where it lives", "Typing in Reader mode", "What's open by default"])
        #expect(qs.map(\.pick) == ["a", "a", "a"])
        #expect(qs[2].options.map(\.letter) == ["a", "b", "c"])
        #expect(qs[0].options[0].text == "a toggle that swaps the pane")
        let real = "Two choices:\n\n1. **Color:**\n   - (a) blue (my pick)\n   - (b) red\n2. **Size:**\n   - (a) small\n   - (b) large (my pick)\n\n```bash\nls /nonexistent-shannon-test\n```"
        #expect(ChoiceQuestion.parse(real).map(\.pick) == ["a", "b"])
        // A plain numbered list isn't a set of choices.
        #expect(ChoiceQuestion.parse("1. Fix the bug\n2. Add a test").isEmpty)
    }

    @Test func recognizesCommandsAndFailures() {
        let cmd = #"cd ~/acme-work/trees/go-live-cards && GITHUB_RELEASE_TOKEN="$(gh auth token)" bash scripts/dev.sh"#
        #expect(ShellCommand.runnable(language: nil, code: cmd) == cmd)
        #expect(ShellCommand.runnable(language: "bash", code: "$ npm test") == "npm test")
        #expect(ShellCommand.runnable(language: "swift", code: "let x = 1") == nil)
        #expect(ShellCommand.runnable(language: nil, code: "func welcome() {}") == nil)
        // Claude's "type this in this chat, with the !": runnable, and it takes the keyboard.
        let bang = "! bash /Users/me/acme-work/trees/deploy-versions/scripts/set-cloudflare-deploy-token.sh"
        #expect(ShellCommand.runnable(language: nil, code: bang) == String(bang.dropFirst(2)))
        #expect(ShellCommand.runnable(language: "bash", code: "!  npm test") == " npm test")
        #expect(ShellCommand.expectsYou(bang))
        // A command in a sentence's code span; a file, a word or a function call isn't one.
        #expect(ShellCommand.inlineRunnable("bash scripts/db-roles.sh") == "bash scripts/db-roles.sh")
        #expect(ShellCommand.inlineRunnable("! npm run db:migrate") == "npm run db:migrate")
        #expect(ShellCommand.inlineRunnable("./deploy.sh --live") == "./deploy.sh --live")
        #expect(ShellCommand.inlineRunnable("scripts/db-roles.sh") == nil)
        #expect(ShellCommand.inlineRunnable("npm") == nil)
        #expect(ShellCommand.inlineRunnable("make it so") == nil)
        #expect(ShellCommand.inlineRunnable("line_count(text)") == nil)
        #expect(!ShellCommand.expectsYou(cmd))
        #expect(ShellCommand.looksFailed("zsh: command not found: npx"))
        #expect(ShellCommand.looksFailed("Error: Cannot find module 'x'"))
        #expect(!ShellCommand.looksFailed("Found 0 errors. Watching for file changes.\nReady on http://localhost:5173"))
    }

    /// What you copy somewhere else comes in the same block as what you run.
    @Test(arguments: [
        "I built a browser to fix what annoyed me in Chrome, then fused it with my AI app: Shannon Atlast (free, open source, Mac)",
        "make sure it works, then tell me", "open the door", "find what annoys you", "Hello", "hello world", "MadeNewBrowser", "/compact", "API_KEY=abc123",
        "/Users/me/Documents/plan.pdf", "https://example.com/submit", "ana-photo.png", "func welcome() {}", "let x = 1", "{ \"a\": 1 }", "SELECT 1", "src/app.ts",
        "Hi Sam,\n\nThanks for writing. It's private.", "added 12 packages in 3s", "well-known - but new", "# Title\nSome words here",
    ])
    func wordsArentACommand(_ text: String) { #expect(ShellCommand.runnable(language: nil, code: text) == nil) }

    @Test(arguments: [
        "npm install", "cp .env.example .env   # then add your key", "git commit -m \"Fix what the sale broke\"", "make", "open -a Safari", "./deploy.sh", "scripts/dev.sh --live", "~/bin/tool", "/usr/bin/log show",
        "mytool --force", "mytool login && other", "PORT=3000 npm run dev", "NAME=\"a b\" ./go", "for f in *.png; do echo $f; done", "$ mytool login", "# first\nnpm ci\nnpm test",
        "cd ~/site\nnpm run dev", "/opt/homebrew/bin/python3 x.py", "docker run -it \\\n  ubuntu",
    ])
    func commandsAreOffered(_ text: String) { #expect(ShellCommand.runnable(language: nil, code: text) != nil) }

    @Test func proseIsReadNotColored() {
        let post = "I'm the developer. I had made an app called Shannon that runs Claude Code, Codex, Grok and Gemini.\n\nIt runs on WebKit, Safari's engine.\n\nSite: https://example.com/a/\nCode (MIT): https://example.com/b"
        #expect(ShellCommand.isProse(language: nil, code: post) && ShellCommand.isProse(language: "text", code: post))
        #expect(ShellCommand.isProse(language: nil, code: "I built a browser to fix what annoyed me in Chrome, then fused it with my AI app: Shannon Atlast (free, open source, Mac)"))
        #expect(!ShellCommand.isProse(language: "swift", code: post))
        for code in ["const total = items.reduce((a, b) => a + b, 0)", "npm run dev", "name   price   how many are left today", "| a | b | c | d | e |", "a ──▶ b then c then d", "src/\n  app.ts is the first file you read", "if (a and b and c and d) {"] {
            #expect(!ShellCommand.isProse(language: nil, code: code), "\(code)")
        }
    }

    @Test func completesCommandsAndFiles() {
        let all = SlashCommands.builtIn
        #expect(SlashCommands.matching("eff", in: all).first?.insert == "/effort")
        #expect(SlashCommands.matching("co", in: all).map(\.insert).prefix(4) == ["/compact", "/config", "/context", "/cost"])
        #expect(SlashCommands.matching("bt", in: all).first?.insert == "/btw")
        #expect(SlashCommands.argumentChoices(for: "/model so").map(\.insert) == ["/model sonnet"])
        #expect(SlashCommands.argumentChoices(for: "/effort ").count == 5)
        #expect(SlashCommands.argumentChoices(for: "/model sonnet extra").isEmpty)
        #expect(SlashCommands.opensDialog("/permissions"))
        #expect(SlashCommands.opensDialog("/btw what is this?"))
        #expect(!SlashCommands.opensDialog("/model sonnet"))
        #expect(!SlashCommands.opensDialog("/compact"))
        let files = ["Sources/App/AppModel.swift", "Sources/Views/ModelView.swift", "README.md", "docs/model-notes.md"]
        #expect(FileIndex.matching("model", in: files).map(\.insert)
            == ["@docs/model-notes.md", "@Sources/Views/ModelView.swift", "@Sources/App/AppModel.swift"])
    }

    @Test func parsesMarkdownBlocks() {
        let md = """
        ## What I changed

        Live is empty because **acme.com** doesn't record.
        - Staff included by default.
          Wraps here.
        - Same place on every tab.
        1. publish the texts
        2. turn on two switches

        | Agent | Finding |
        |---|---|
        | Mapper | Swift app |

        ```swift
        let x = 1
        ```
        > a quote
        ---
        """
        #expect(MarkdownBlock.parse(md) == [
            .heading(level: 2, text: "What I changed"),
            .paragraph("Live is empty because **acme.com** doesn't record."),
            .list([.init(indent: 0, marker: "•", text: "Staff included by default. Wraps here."),
                   .init(indent: 0, marker: "•", text: "Same place on every tab."),
                   .init(indent: 0, marker: "1.", text: "publish the texts"),
                   .init(indent: 0, marker: "2.", text: "turn on two switches")]),
            .table(header: ["Agent", "Finding"], rows: [["Mapper", "Swift app"]]),
            .code(language: "swift", text: "let x = 1"),
            .quote("a quote"),
            .rule,
        ])
    }
}

struct TranscriptLineTests {
    /// What stays of a line before it's parsed.
    private func shortened(_ line: String) -> String {
        Array(line.utf8).withUnsafeBytes { String(decoding: TranscriptLine.shortened($0), as: UTF8.self) }
    }

    /// A tool's result, as Claude writes it, and what's read of it.
    private func result(_ text: String, _ more: String = "") throws -> String {
        let string = String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
        let line = #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"a","content":\#(string)}]}\#(more)}"#
        let content = (TranscriptLine.object(line)?["message"] as? [String: Any])?["content"] as? [[String: Any]]
        return try #require(content?.first?["content"] as? String)
    }

    @Test func inlineImageDataIsCutAndTheRestStays() throws {
        let png = String(repeating: "iVBORw0KGgoAAAANSUhEUg+/=", count: 2000)
        let line = #"{"type":"user","message":{"content":[{"type":"text","text":"look at this"},{"type":"image","source":{"type":"base64","data":""# + png
            + #""}}]},"toolUseResult":{"file":{"base64":""# + png + #"","type":"image/png"}}}"#
        let text = shortened(line)
        #expect(text.count < 400)
        #expect(text.contains(#""data":"""#) && text.contains(#""base64":"""#))
        #expect(TranscriptLine.object(line)?["type"] as? String == "user")
        var c = Conversation()
        c.ingest(line: line)
        #expect(c.turns.count == 1)
    }

    @Test func longWordsAreLeftAlone() {
        // Spaces break any run, so nothing is cut.
        let prose = #"{"type":"assistant","text":""# + String(repeating: "word \\n", count: 6000) + #""}"#
        #expect(shortened(prose) == prose)
        // Words that begin like data.
        let mixed = #"{"type":"assistant","text":""# + String(repeating: "A", count: 9000) + #" and so on"}"#
        #expect(shortened(mixed) == mixed)
    }

    @Test func aLongResultKeepsItsFirstLinesAndHowManyThereAre() throws {
        let lines = (1...5000).map { "line \($0) of the build" }
        let text = try result(lines.joined(separator: "\n"))
        let kept = text.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(kept.count == 5000 && kept.prefix(TranscriptLine.linesKept).map(String.init) == Array(lines.prefix(TranscriptLine.linesKept)))
        #expect(text.count < 11_000)
        // Chat says the same of it as when it's read whole.
        for text in [lines.joined(separator: "\n"), lines.joined(separator: "\r\n"), "\n\n  \n" + lines.joined(separator: "\n\n") + "\n\n",
                     lines.map { "\t\u{a0}" + $0 }.joined(separator: "\n \n")] {
            #expect(SubagentActivity.firstLines(try result(text)) == SubagentActivity.firstLines(text))
        }
    }

    @Test func aCutNeverSplitsACharacter() throws {
        for character in ["é", "漢", "🎉", "\u{1}", "\"", "\\", "👩‍👩‍👧"] {
            for shift in 0..<4 {
                let line = String(repeating: "x", count: shift) + String(repeating: character, count: 5000)
                let kept = try result(line + "\nmore").unicodeScalars.split(separator: "\n")
                // The line's start, and a "." for the rest of it.
                #expect(kept.count == 2 && line.unicodeScalars.starts(with: kept[0].dropLast()) && kept[1].elementsEqual("more".unicodeScalars))
            }
        }
        // Escaped the way other programs write them.
        let escaped = #"{"type":"user","content":[{"type":"tool_result","content":""# + String(repeating: #"\ud83c\udf89\u00e9"#, count: 3000) + #"\nmore"}]}"#
        let content = (TranscriptLine.object(escaped)?["content"] as? [[String: Any]])?.first?["content"] as? String
        #expect(content?.hasPrefix("🎉é🎉é") == true && content?.hasSuffix("\nmore") == true)
    }

    @Test func whatChatShowsWholeStaysWhole() throws {
        // One long line: it may be a line of an edit.
        let line = String(repeating: "a line of an edit; ", count: 1000)
        #expect(try result(line) == line)
        // Code that says "\n" is still one line.
        let code = String(repeating: #"print("a\n" + b); "#, count: 1000)
        #expect(try result(code) == code)
        // What a background task reported says at its end how it went.
        let long = String(repeating: "step\n", count: 4000)
        #expect(try result(long, #","note":"<task-notification>""#) == long)
    }

    @Test func aKeyYouPastedIsAMessage() {
        let key = String(repeating: "aB3+", count: 1500)
        var c = Conversation()
        c.ingest(line: #"{"type":"user","uuid":"u1","timestamp":"2026-07-01T00:00:00Z","message":{"role":"user","content":""# + key + #""},"more":""# + String(repeating: "x ", count: 1500) + #""}"#)
        #expect(c.turns.count == 1 && c.turns.first?.kind == .prompt(key))
    }

    @Test func aBrokenCharacterDoesNotLoseTheLine() {
        var line = Array(#"{"type":"user","text":"caf"#.utf8)
        line += [0xC3] + Array(#"","more":1}"#.utf8)
        #expect(line.withUnsafeBytes { TranscriptLine.object($0) }?["text"] as? String == "caf\u{FFFD}")
    }

    @Test func aLineWithNoneOfTheWordsIsNotRead() {
        let line = #"{"type":"progress","cwd":"/p"}"#
        #expect(TranscriptLine.object(line, with: [Array(#""user""#.utf8)]) == nil)
        #expect(TranscriptLine.object(line, with: [Array(#""progress""#.utf8)])?["cwd"] as? String == "/p")
        #expect(TranscriptLine.object("[1, 2]") == nil && TranscriptLine.object("") == nil && TranscriptLine.object("{") == nil)
        #expect(TranscriptLine.object(line, with: [[]]) == nil)
    }
}

struct LineTailTests {
    @Test func readsWholeLinesAsTheFileGrows() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var tail = LineTail(), written = Data(), got: [String] = [], starts: [UInt64] = []
        func read() {
            tail.read(url.path) { line, start in
                got.append(String(decoding: line, as: UTF8.self))
                starts.append(start)
            }
        }
        for piece in ["one\ntw", "o\n", "", "\n\nthree", " and more", "\nfour"] {
            written += Data(piece.utf8)
            try written.write(to: url)
            read()
        }
        #expect(got == ["one", "two", "three and more"])
        #expect(starts == [0, 4, 10])
        var rest = ""
        tail.readRest { rest = String(decoding: $0, as: UTF8.self) }
        #expect(rest == "four" && tail.offset == UInt64(written.count) && LineTail.size(of: url.path) == tail.offset)
        // Through a link too; and a file that's gone isn't an empty one.
        let link = url.appendingPathExtension("link")
        defer { try? FileManager.default.removeItem(at: link) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
        #expect(LineTail.size(of: link.path) == tail.offset && LineTail.size(of: url.path + "-gone") == nil)
        read()
        #expect(got.count == 3)
    }

    @Test func startsInTheMiddleAndStopsWhereItsTold() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        // Longer than what's read at once, so lines lie across two reads.
        let lines = (0..<300).map { "\($0) " + String(repeating: "x", count: 40_000) }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
        func read(from: UInt64, to: UInt64 = .max, skipFirst: Bool) -> [String] {
            var tail = LineTail(at: from), got: [String] = []
            tail.read(url.path, to: to, skipFirst: skipFirst) { line, _ in got.append(String(decoding: line, as: UTF8.self)) }
            return got
        }
        #expect(read(from: 0, skipFirst: false) == lines)
        #expect(read(from: 5, skipFirst: true) == Array(lines.dropFirst()))
        #expect(read(from: 0, to: 100_000, skipFirst: false) == Array(lines.prefix(2)))
        #expect(read(from: 0, to: 0, skipFirst: false).isEmpty)
    }
}

struct TranscriptWindowTests {
    /// A transcript of `turns` turns, each a prompt, a tool call, its result and an answer.
    private func file(turns: Int, name: String = UUID().uuidString) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".jsonl")
        try Data(lines(0..<turns).utf8).write(to: url)
        return url
    }

    private func lines(_ range: Range<Int>) -> String {
        range.map { i in
            """
            {"type":"user","message":{"content":"prompt \(i)"}}
            {"type":"assistant","message":{"content":[{"type":"tool_use","id":"t\(i)","name":"Bash","input":{"command":"ls"}}]}}
            {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t\(i)","content":"ok"}]}}
            {"type":"assistant","message":{"content":[{"type":"text","text":"answer \(i)"}]}}

            """
        }.joined()
    }

    private func prompts(_ w: TranscriptWindow) -> [String] {
        w.conversation.turns.compactMap { if case .prompt(let p) = $0.kind { p } else { nil } }
    }

    private func names(_ range: ClosedRange<Int>) -> [String] { range.map { "prompt \($0)" } }

    @Test func opensOnTheLastPageOnly() throws {
        let url = try file(turns: 100)
        defer { try? FileManager.default.removeItem(at: url) }
        var w = TranscriptWindow(path: url.path)
        w.loadLatest()
        #expect(prompts(w) == names(90...99))
        #expect(w.hasEarlier)
        #expect(w.following)
        // Whole turns: the call has its result, the answer is there.
        guard case .tool(let call) = w.conversation.turns[0].steps[0] else { Issue.record("no call"); return }
        #expect(call.result == "ok")
        #expect(w.conversation.turns[0].answer == ["answer 90"])
    }

    /// ChatGPT's copy is written anew when its session starts again.
    @Test func aFileWrittenAnewIsReadFromItsStart() throws {
        let url = try file(turns: 12), other = try file(turns: 30)
        defer { try? FileManager.default.removeItem(at: url); try? FileManager.default.removeItem(at: other) }
        var w = TranscriptWindow(path: url.path)
        w.loadLatest()
        #expect(prompts(w).last == "prompt 11")
        try FileManager.default.removeItem(at: url)
        w.poll() // gone for a moment: what's shown stays
        #expect(prompts(w).last == "prompt 11")
        try FileManager.default.copyItem(at: other, to: url)
        w.poll()
        #expect(prompts(w) == names(20...29) && w.following)
        // The same file, cut short.
        try Data(contentsOf: try file(turns: 3)).write(to: url)
        w.poll()
        #expect(prompts(w) == names(0...2))
    }

    @Test func scrollingUpReadsPagesAndKeepsAtMostTheLimit() throws {
        let url = try file(turns: 100)
        defer { try? FileManager.default.removeItem(at: url) }
        var w = TranscriptWindow(path: url.path)
        w.loadLatest()
        for _ in 0..<2 { w.loadEarlier(); w.trimNewest(keeping: 10) }
        #expect(prompts(w) == names(70...99))
        #expect(w.following)
        w.loadEarlier()
        w.trimNewest(keeping: 10)
        #expect(prompts(w) == names(60...89))
        #expect(!w.following)
        // All the way up, no turn lost or repeated, and the size stays bounded.
        while w.hasEarlier {
            let first = prompts(w)[0]
            w.loadEarlier()
            w.trimNewest(keeping: 10)
            #expect(w.conversation.turns.count <= TranscriptWindow.maxTurns)
            if w.hasEarlier || first != "prompt 0" { #expect(prompts(w).firstIndex(of: first) != nil) }
        }
        #expect(prompts(w) == names(0...29))
    }

    @Test func scrollingBackDownReachesTheEndAndFollowsItAgain() throws {
        let url = try file(turns: 100)
        defer { try? FileManager.default.removeItem(at: url) }
        var w = TranscriptWindow(path: url.path)
        w.loadLatest()
        for _ in 0..<5 { w.loadEarlier(); w.trimNewest(keeping: 10) }
        #expect(!w.following)
        // Written while reading back: seen once the window gets there.
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(lines(100..<101).utf8))
        try handle.close()
        var seen = prompts(w)
        while !w.following {
            let before = w.conversation.turns.count
            w.loadLater()
            seen += prompts(w).filter { !seen.contains($0) }
            w.trimOldest(keeping: w.conversation.turns.count - before)
        }
        #expect(seen == names(40...100))
        #expect(prompts(w).last == "prompt 100")
    }

    @Test func followsTheFileWithStableIDsAndLetsGoOfOldTurns() throws {
        let url = try file(turns: 12)
        defer { try? FileManager.default.removeItem(at: url) }
        var w = TranscriptWindow(path: url.path)
        w.loadLatest()
        let id = w.conversation.turns.last?.id
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        // A line arriving in two writes is taken once it's whole.
        let next = lines(12..<13)
        try handle.write(contentsOf: Data(next.prefix(20).utf8))
        w.poll()
        #expect(prompts(w).last == "prompt 11")
        try handle.write(contentsOf: Data(next.dropFirst(20).utf8))
        w.poll()
        #expect(prompts(w).last == "prompt 12")
        #expect(w.conversation.turns.first { if case .prompt("prompt 11") = $0.kind { true } else { false } }?.id == id)
        try handle.write(contentsOf: Data(lines(13..<20).utf8))
        w.poll()
        // Under the limit, nothing goes: a window cut to one page would read it back again.
        w.trimToLatest()
        #expect(prompts(w) == names(2...19))
        try handle.write(contentsOf: Data(lines(20..<40).utf8))
        try handle.close()
        w.poll()
        w.trimToLatest()
        #expect(prompts(w) == names(10...39))
        w.loadEarlier()
        #expect(prompts(w) == names(0...39))
    }

    @Test func oneHugeTurnStillComesWhole() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let noise = String(repeating: "x", count: 1024 * 1024)
        var text = lines(0..<3) + #"{"type":"user","message":{"content":"big"}}"# + "\n"
        for i in 0..<12 { text += #"{"type":"assistant","message":{"content":[{"type":"text","text":"\#(i) \#(noise)"}]}}"# + "\n" }
        try Data(text.utf8).write(to: url)
        var w = TranscriptWindow(path: url.path)
        w.loadLatest()
        let big = try #require(w.conversation.turns.last)
        #expect(big.kind == .prompt("big"))
        #expect(big.steps.count == 12)
    }

    /// Three short turns, then one turn of 600 steps: over the limit alone, like a long ChatGPT run.
    private func fileWithLongLastTurn() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
        var text = lines(0..<3) + #"{"type":"user","message":{"content":"long"}}"# + "\n"
        for i in 0..<600 {
            text += #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"l\#(i)","name":"Bash","input":{"command":"ls"}}]}}"# + "\n"
            text += #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"l\#(i)","content":"ok"}]}}"# + "\n"
        }
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func theTurnOnScreenIsNeverLetGo() throws {
        let url = try fileWithLongLastTurn()
        defer { try? FileManager.default.removeItem(at: url) }
        var w = TranscriptWindow(path: url.path)
        w.loadLatest()
        #expect(prompts(w) == ["long"])
        let long = try #require(w.conversation.turns.last?.id)
        // At the top of the long turn: the turns before come in, and the long one, on screen, stays.
        w.loadEarlier()
        w.trimNewest(keeping: 3, protecting: long...long)
        #expect(prompts(w) == names(0...2) + ["long"])
        #expect(w.following)
        // Before the fix it let the long turn go to get under the limit, then read it back, for ever.
        var old = TranscriptWindow(path: url.path)
        old.loadLatest()
        old.loadEarlier()
        old.trimNewest(keeping: 3)
        #expect(prompts(old) == names(0...2))
    }

    @Test func followingSparesTheTurnsOnScreen() throws {
        let url = try file(turns: 40)
        defer { try? FileManager.default.removeItem(at: url) }
        var w = TranscriptWindow(path: url.path)
        w.loadLatest()
        while w.hasEarlier { w.loadEarlier() }
        #expect(prompts(w) == names(0...39))
        let ids = w.conversation.turns.map(\.id)
        // 40 turns, over the limit of 30: only what's past the turns near the screen goes.
        w.trimToLatest(protecting: ids[5]...ids[39])
        #expect(prompts(w) == names(5...39))
        w.trimToLatest(protecting: ids[35]...ids[39])
        #expect(prompts(w) == names(10...39))
    }
}
