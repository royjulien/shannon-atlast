import Foundation
import Testing
@testable import ShannonCore

/// Antigravity CLI 1.6.4, as its screens and its files really were.
@Suite struct AntigravityTests {
    private static let colors = rows(#"""

        ▄▀▀▄
       ▀▀▀▀▀▀
      ▀▀▀▀▀▀▀▀
     ▄▀▀    ▀▀▄
    ▄▀▀      ▀▀▄

    Welcome to Antigravity CLI!

    Choose your color scheme:        ╭─────────────────────────────────────────────────────────────╮
                                     │ > you: add a greeting function                              │
      > terminal                     │                                                             │
        light                        │   Here's the change:                                        │
        solarized light              │                                                             │
        colorblind-friendly light    │   3     import "fmt"                                        │
        dark                         │   4                                                         │
        solarized dark               │   5  -  func main() {                                       │
        colorblind-friendly dark     │   5  +  func greet(name string) {                           │
        tokyo night                  │   6  +      fmt.Printf("Hello, %s!\n", name)                │
                                     │   7     }                                                   │
                                     │                                                             │
                                     │   ▾ Thought Process                                         │
                                     │     I need to add a greeting function. I'll use fmt.Printf. │
                                     │   ⚙ tool: write_file main.go                                │
                                     │   ◉ task: Implementing greeting                             │
                                     │   ✗ error: compilation failed                               │
                                     │   ⚠ warning: deprecation warning                            │
                                     │   → link: file:///path/to/main.go                           │
                                     │   ★ accent: highlighted text                                │
                                     │   · dim: press Enter to continue                            │
                                     ╰─────────────────────────────────────────────────────────────╯

        [Next]

      ↑/↓ Navigate · enter Confirm
                                                                                              Gemini 4 Neon · high
    """#)
    private static let terms = rows(#"""

        ▄▀▀▄
       ▀▀▀▀▀▀
      ▀▀▀▀▀▀▀▀
     ▄▀▀    ▀▀▄
    ▄▀▀      ▀▀▄

    Terms of Service & Data Use

    AI coding agents are known to have certain security risks, including autonomous code execution, data
    exfiltration, prompt injection and supply chain risks. Ensure that you monitor and verify all actions taken by
    the agent.

    --------------------------------------------------------------------------------------------------------------

      > [ ] Yes, I agree to help improve Antigravity CLI by allowing
          Google to collect and use my Interactions data,
          subject to the Google Antigravity CLI Terms of Service
          and Google Privacy Policy. I understand I can
          choose to opt out later whenever I want via my
          settings.

          Links:
          - Terms of Service: https://antigravity.google/terms
          - Privacy Policy: https://policies.google.com/privacy

        [Previous]      [Done]


      ↑/↓ Navigate · enter Toggle
                                                                                              Gemini 4 Neon · high
    """#)
    private static let termsDone = rows(#"""

        ▄▀▀▄
       ▀▀▀▀▀▀
      ▀▀▀▀▀▀▀▀
     ▄▀▀    ▀▀▄
    ▄▀▀      ▀▀▄

    Terms of Service & Data Use

    AI coding agents are known to have certain security risks, including autonomous code execution, data
    exfiltration, prompt injection and supply chain risks. Ensure that you monitor and verify all actions taken by
    the agent.

    --------------------------------------------------------------------------------------------------------------

        [ ] Yes, I agree to help improve Antigravity CLI by allowing
          Google to collect and use my Interactions data,
          subject to the Google Antigravity CLI Terms of Service
          and Google Privacy Policy. I understand I can
          choose to opt out later whenever I want via my
          settings.

          Links:
          - Terms of Service: https://antigravity.google/terms
          - Privacy Policy: https://policies.google.com/privacy

        [Previous]    >  Done


      ↑/↓ Navigate · enter Confirm
                                                                                              Gemini 4 Neon · high
    """#)
    private static let trust = rows(#"""
    Accessing workspace:

    /work/a-long-folder-name-that-goes-on/over-two-
    lines/shop

    Do you trust the contents of this project?

    Antigravity CLI requires permission to read, edit, and execute files here.

    > Yes, I trust this folder
      No, exit

      ↑/↓ Navigate · enter Confirm
                                                                                              Gemini 4 Neon · high
    """#)
    private static let question = rows(#"""
      Done. It said: {"output": "Created file."}

    ────────────────────────────────────────────────────────────
    > ASK me

    ▸ Thought Process
      A short thought.

    ? Which color do you want?

    Question
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

    Question 1/1: Which color do you want?

    > 1. Blue
      2. Green
      3. Red
      4. Write-in...

      ↑/↓ Navigate · enter Select · esc Skip
    esc to cancel                                              Gemini 4 Neon · high · ⚑ 1 needs you · alt+[ agents
    """#)
    private static let several = rows(#"""
      Done. It said: {"output": "A1: Green"}

    ────────────────────────────────────────────────────────────
    > TWO things

    ▸ Thought Process
      A short thought.

    ? Which sizes should the shop sell this winter, given that the big ones take twice the room in the store?
    ? When do we start?

    Question
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

    Question 1/2: Which sizes should the shop sell this winter, given that the big ones take twice the room in the
    store?

    > 1. [x] (Recommended) Small, which sells best
      2. [ ] Medium
      3. [ ] Large
      4. Write-in...

      ↑/↓ Navigate · → Next · space Toggle · enter Submit · esc Skip
    esc to cancel                                              Gemini 4 Neon · high · ⚑ 1 needs you · alt+[ agents
    """#)
    private static let severalThird = rows(#"""
      Done. It said: {"output": "A1: Green"}

    ────────────────────────────────────────────────────────────
    > TWO things

    ▸ Thought Process
      A short thought.

    ? Which sizes should the shop sell this winter, given that the big ones take twice the room in the store?
    ? When do we start?

    Question
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

    Question 1/2: Which sizes should the shop sell this winter, given that the big ones take twice the room in the
    store?

      1. [x] (Recommended) Small, which sells best
      2. [ ] Medium
    > 3. [x] Large
      4. Write-in...

      ↑/↓ Navigate · → Next · space Toggle · enter Submit · esc Skip
    esc to cancel                                              Gemini 4 Neon · high · ⚑ 1 needs you · alt+[ agents
    """#)
    private static let onWriteIn = rows(#"""
    ────────────────────────────────────────────────────────────
    > TWO things

    ▸ Thought Process
      A short thought.

    ? Which sizes should the shop sell this winter, given that the big ones take twice the room in the store?
    ? When do we start?

    Question
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

    Question 1/2: Which sizes should the shop sell this winter, given that the big ones take twice the room in the
    store?

      1. [ ] (Recommended) Small, which sells best
      2. [ ] Medium
      3. [ ] Large
    > 4. Write-in...

      ↑/↓ Navigate · → Next · space Toggle · enter Write-in · esc Skip
    esc to cancel                                              Gemini 4 Neon · high · ⚑ 1 needs you · alt+[ agents
    """#)
    private static let writing = rows(#"""

    ────────────────────────────────────────────────────────────
    > ASK me

    ▸ Thought Process
      A short thought.

    ? Which color do you want?

    Question
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

    Question 1/1: Which color do you want?

      1. Blue
      2. Green
      3. Red
    > 4. Write-in...

      Your answer:
      Purple, or a dark red



      enter Submit · esc Back
    esc to cancel                                              Gemini 4 Neon · high · ⚑ 1 needs you · alt+[ agents
    """#)
    private static let command = rows(#"""
    ────────────────────────────────────────────────────────────
    > Please RUN touch made.txt

    ○ Thought (Thinking it over)
    ● Ran (touch made.txt) (ctrl+o to expand)

    Command
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

    Requesting permission for:
       touch made.txt

    Run this command?
    > 1. Yes, run command
      2. Yes, and always allow in this conversation for commands that start with 'touch'
      3. Yes, and always allow for commands that start with 'touch' (Persist to settings.json)
      4. No, cancel

      ↑/↓ Navigate · tab Amend · ctrl+g edit/expand command
    esc to cancel                                              Gemini 4 Neon · high · ⚑ 1 needs you · alt+[ agents
    """#)
    private static let tool = rows(#"""
      Gemini 4 Neon (High)
      /work/shop/note.txt

    ────────────────────────────────────────────────────────────
    > MCP please

    ○ Thought (Thinking it over)
    ● Called 1 MCP tool (atlast/tabs_list) (ctrl+o to expand)

    MCP
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────

    atlast/tabs_list

    Allow calling this tool?
    > 1. Yes, allow tool call
      2. Yes, and always allow tool 'atlast/tabs_list' in this conversation
      3. Yes, and always allow tool 'atlast/tabs_list' (Persist to settings.json)
      4. No, deny tool call
      5. No, and always deny tool 'atlast/tabs_list' in this conversation
      6. No, and always deny tool 'atlast/tabs_list' (Persist to settings.json)

      ↑/↓ Navigate · tab Amend
    esc to cancel                                              Gemini 4 Neon · high · ⚑ 1 needs you · alt+[ agents
    """#)
    private static let field = rows(#"""
    > ASK me

    ▸ Thought Process
      A short thought.

    ? Which color do you want?
    > Green

    ▸ Thought Process

      Done. It said: {"output": "A1: Green"}

    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────
    >
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────
    ? for shortcuts                                                                           Gemini 4 Neon · high
    """#)
    private static let models = rows(#"""
    ▸ Thought Process

      Done. It said: {"output": "A1: (Recommended) Small, which sells best, Large\nA2: Today"}

    ────────────────────────────────────────────────────────────
    > SLOW please

    ────────────────────────────────────────────────────────────
    > FAIL now

    > /model
      ⎿  Model set to Gemini 4 Carbon (Low)

    > /effort
      ⎿  Effort set to high

    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────
    >
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────
    Switch Model

      Search:
              ────────────────────

      Gemini 4 Neon
    > Gemini 4 Carbon   (current · 512K)
      Gemini 4 Hydrogen
      Gemini 4 Argon
      Gemini 3.8 Flash
      Gemini 3.7 Flash
      Gemini 3.6 Flash
      Gemini 3.1 Pro

      Effort  ◂        ●━━━━━━━━━━━━━━●━━━━━━━━━━━━━━◉        ▸
                      low          medium          high
                Deeper reasoning for complex problems — slower but stronger

    Keyboard: ↑/↓ Navigate  ←/→ Effort  enter Select  esc Go Back

                                                                                            Gemini 4 Carbon · high
    """#)
    private static let typing = rows(#"""

    ────────────────────────────────────────────────────────────
    > SLOW please

    ────────────────────────────────────────────────────────────
    > FAIL now

    > /model
      ⎿  Model set to Gemini 4 Carbon (Low)

    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────
    >
    ──────────────────────────────────────────────────────────────────────────────────────────────────────────────
    ? for shortcuts                                                                          Gemini 4 Carbon · low
    """#)
    private static func rows(_ screen: String) -> [String] { screen.components(separatedBy: "\n") }

    private func asked(_ screen: [String]) -> ClaudeAsk? {
        let read = AIScreen.read(screen, by: .antigravity)
        return read.state == .question ? ClaudeAsk(rows: Array(screen[read.rows]), by: .antigravity) : nil
    }

    // MARK: Before it starts

    @Test func colorsAreTheTerminalsOwn() {
        #expect(AntigravityStart(onScreen: Self.colors) == .colors)
        #expect(asked(Self.colors) == nil)
    }

    @Test func itsTermsAreReadWhole() throws {
        for (screen, _) in [(Self.terms, 0), (Self.termsDone, 1)] {
            guard case .terms(let terms)? = AntigravityStart(onScreen: screen) else { Issue.record("not read"); return }
            #expect(terms.warning.hasPrefix("AI coding agents are known") && terms.warning.hasSuffix("taken by the agent."))
            #expect(terms.statement == "Yes, I agree to help improve Antigravity CLI by allowing Google to collect and use my Interactions data, subject to the Google Antigravity CLI Terms of Service and Google Privacy Policy. I understand I can choose to opt out later whenever I want via my settings.")
            #expect(!terms.shares && terms.choices.map(\.sharing) == [false, true])
            #expect(asked(screen) == nil) // never a list to pick from
            #expect(AIProvider.antigravity.question(onScreen: screen) == AntigravityStart.asks)
        }
        // As Chat gets it: the box alone.
        let read = AIScreen.read(Self.terms, by: .antigravity)
        #expect(read.state == .question && AntigravityStart(onScreen: Array(Self.terms[read.rows])) == AntigravityStart(onScreen: Self.terms))
    }

    /// What its screen does with each key, as seen: Return ticks or unticks the box, ↓ goes to "Previous", → to "Done".
    private func terms(ticked: Bool, at spot: Int) -> [String] {
        Self.terms.map { row in
            if row.contains("[ ] Yes") { return row.replacingOccurrences(of: "> [ ]", with: (spot == 0 ? "> " : "  ") + (ticked ? "[x]" : "[ ]")) }
            if row.contains("[Previous]") { return spot == 1 ? "  >  Previous       [Done]" : spot == 2 ? "    [Previous]    >  Done" : row }
            return row
        }
    }

    @Test(arguments: [true, false], [true, false]) func theAnswerIsTheOneYouGave(sharing: Bool, ticked: Bool) {
        for start in 0...2 {
            var spot = start, on = ticked, keys = 0, sent: Bool?
            while sent == nil, keys < 12 {
                guard let next = AntigravityStart.key(onScreen: terms(ticked: on, at: spot), sharing: sharing) else { break }
                keys += 1
                #expect(next.isLast == (spot == 2 && next.key == "\r"))
                switch next.key {
                case "\r": if spot == 0 { on.toggle() } else if spot == 2 { sent = on }
                case "\u{1B}[B": spot = 1
                case "\u{1B}[C": spot = 2
                case "\u{1B}[A": spot = spot == 2 ? 1 : 0
                default: Issue.record("another key")
                }
            }
            #expect(sent == sharing)
        }
    }

    /// Cut short, or with a box nobody knows, it isn't answered for you.
    @Test func halfOfTheTermsIsNotEnough() {
        let cut = Self.terms.filter { !$0.contains("settings.") }
        #expect(AntigravityStart(onScreen: cut) == nil)
        let noBox = Self.terms.filter { row in !["Yes, I agree", "Google to collect", "subject to", "and Google Privacy", "choose to opt", "settings."].contains { row.contains($0) } }
        guard case .terms(let terms)? = AntigravityStart(onScreen: noBox) else { Issue.record("not read"); return }
        #expect(terms.statement == nil && terms.choices.map(\.label) == ["Start Antigravity"])
    }

    @Test func itsFolder() throws {
        let read = AIScreen.read(Self.trust, by: .antigravity), shown = Array(Self.trust[read.rows])
        let trust = try #require(AntigravityTrust(rows: shown))
        #expect(trust.folder == "/work/a-long-folder-name-that-goes-on/over-two-lines/shop")
        #expect(trust.yes.label == "Yes, I trust this folder" && trust.current == trust.yes.number)
        let ask = try #require(asked(Self.trust))
        #expect(ask.title == AntigravityTrust.asks && !ask.isPermission && !ask.takesWords && ask.details.isEmpty)
        #expect(ask.options.map(\.label) == ["Yes, I trust this folder", "No, exit"])
        #expect(AntigravityTrust(rows: Self.command) == nil)
    }

    // MARK: Its questions

    @Test func oneAnswer() throws {
        let ask = try #require(asked(Self.question))
        #expect(ask.title == "Which color do you want?" && !ask.picksSeveral && !ask.isPermission)
        #expect(ask.options.filter(\.submits).map(\.label) == ["Blue", "Green", "Red"] && ask.ownWords?.number == 4)
        #expect(AIScreen.read(Self.question, by: .antigravity).keys.contains { $0.label == "Skip" && $0.leaves })
    }

    @Test func severalAnswers() throws {
        let ask = try #require(asked(Self.several)), third = try #require(asked(Self.severalThird))
        #expect(ask.title == "Which sizes should the shop sell this winter, given that the big ones take twice the room in the store?")
        #expect(ask.picksSeveral && ask.options.map(\.ticked) == [true, false, false, nil] && ask.current == 1)
        #expect(third.options.map(\.ticked) == [true, false, true, nil] && third.current == 3)
        #expect(ask.isSame(as: third)) // what's ticked doesn't make it another question
        #expect(asked(Self.onWriteIn)?.ownWords?.number == asked(Self.onWriteIn)?.current)
    }

    @Test func itsPlaceForYourWords() {
        #expect(AIScreen.antigravityWrites(Self.writing) && !AIScreen.antigravityWrites(Self.onWriteIn))
        #expect(asked(Self.writing)?.options.count == 4)
    }

    @Test func aCommandAndATool() throws {
        let command = try #require(asked(Self.command))
        #expect(command.isPermission && command.runs && command.subject == "touch made.txt" && command.allow?.number == 1 && command.refuse?.number == 4)
        #expect(command.alsoAllow.map(\.number) == [2, 3] && command.alsoAllow[1].label.hasSuffix(", from now on"))
        let tool = try #require(asked(Self.tool))
        #expect(tool.question == "Antigravity wants to use the browser" && tool.subject == "tabs_list" && tool.isPlain && tool.yes == "Yes, do it")
        #expect(tool.allow?.number == 1 && tool.alsoAllow.map(\.label) == ["Yes, and always allow this tool in this conversation", "Yes, and always allow this tool, from now on"])
    }

    @Test func itsField() {
        #expect(AIScreen.read(Self.field, by: .antigravity).state == .field && !AIScreen.antigravityWorks(Self.field))
        #expect(AIScreen.read(Self.typing, by: .antigravity).state == .field) // what completes a command is no question
        #expect(AIScreen.read(Self.models, by: .antigravity).state == .question)
        #expect(AIProvider.antigravity.permissionOnScreen(Self.field) == "default")
    }

    /// Only its screen says you stopped it: Chat says so in the turn, not once more over the message field.
    @Test func stopped() {
        let rule = String(repeating: "─", count: 110)
        let screen = ["> SLOW please", "", "  ⎿  Interrupted · What should Antigravity CLI do instead?", "", rule, ">", rule, "? for shortcuts                     Gemini 4 Neon · high"]
        #expect(AIScreen.antigravityStopped(screen) && !AIScreen.antigravityStopped(Self.field) && AIScreen.said(screen, by: .antigravity) == nil)
        var mirror = AIMirror(ai: .antigravity)
        _ = mirror.lines(from: step(0, "USER_INPUT", ##""content":"<USER_REQUEST>\nhi\n</USER_REQUEST>""##, source: "USER_EXPLICIT"))
        #expect(mirror.finishTurn(at: Date(), stopped: true).first?.contains("[Request interrupted by user]") == true)
    }

    // MARK: Its files

    private func step(_ n: Int, _ type: String, _ more: String, source: String = "MODEL") -> String {
        #"{"step_index":\#(n),"source":"\#(source)","type":"\#(type)","status":"DONE","created_at":"2027-01-01T11:49:\#(10 + n)Z",\#(more)}"#
    }

    @Test func aConversation() {
        var mirror = AIMirror(ai: .antigravity), conversation = Conversation()
        mirror.named(session: "one")
        let lines = [
            step(0, "USER_INPUT", ##""content":"<USER_REQUEST>\nTouch it, then ask me\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\nThe current local time is: 2027-01-01.\n</ADDITIONAL_METADATA>""##, source: "USER_EXPLICIT"),
            step(1, "PLANNER_RESPONSE", ##""model":"gemini-4-neon-high","input_tokens":120,"cache_read_tokens":30,"output_tokens":25,"thinking":"A thought.","tool_calls":[{"name":"run_command","args":{"CommandLine":"touch made.txt","toolSummary":"Make a file"}},{"name":"ask_question","args":{"questions":[{"is_multi_select":true,"options":["Small","Large"],"question":"Which sizes?"}]}}]"##),
            step(2, "GENERIC", ##""exit_code":1,"content":"Created At: 2027-01-01T12:49:23+01:00\nCompleted At: 2027-01-01T12:49:32+01:00\nNo room left.""##),
            step(3, "GENERIC", ##""content":"Created At: 2027-01-01T12:49:23+01:00\nCompleted At: 2027-01-01T12:49:32+01:00\nDuration: 19s\nA1: Small, Large""##),
            step(4, "PLANNER_RESPONSE", ##""model":"gemini-4-neon-high","input_tokens":150,"output_tokens":9,"content":"Done. **Both** sizes.""##),
        ]
        for (i, line) in lines.enumerated() {
            mirror.lines(from: line).forEach { conversation.ingest(line: $0) }
            #expect(mirror.turnOpen == (i < 4))
        }
        #expect(conversation.turns.count == 1 && mirror.sessionID == "one")
        let turn = conversation.turns[0]
        guard case .prompt("Touch it, then ask me") = turn.kind else { Issue.record("your message"); return }
        #expect(turn.answer == ["Done. **Both** sizes."])
        let calls = turn.steps.compactMap { if case .tool(let call) = $0 { call } else { nil } }
        #expect(calls.first?.name == "Bash" && calls.first?.isError == true && calls.first?.result == "No room left.")
        #expect(turn.asked.flatMap(\.answers).map { [$0.question, $0.answer] } == [["Which sizes?", "Small, Large"]])
        #expect(mirror.turnOpen == false)
    }

    /// Its service is over its limit: it tries again by itself, and says so for each try.
    @Test func troubleIsSaidOnce() {
        var mirror = AIMirror(ai: .antigravity)
        _ = mirror.lines(from: step(0, "USER_INPUT", ##""content":"<USER_REQUEST>\nhi\n</USER_REQUEST>""##, source: "USER_EXPLICIT"))
        let error = ##""error":"API error (attempt 1): Error 429, Message: Resource has been exhausted (e.g. check quota)., Status: RESOURCE_EXHAUSTED, Details: []","error_code":429"##
        let first = mirror.lines(from: step(1, "ERROR_MESSAGE", error, source: "SYSTEM")), second = mirror.lines(from: step(2, "ERROR_MESSAGE", error, source: "SYSTEM"))
        #expect(first.contains { $0.contains("Resource has been exhausted (e.g. check quota). Antigravity is trying again.") } && second.isEmpty)
        #expect(mirror.finishTurn(at: Date()).contains { $0.contains("Resource has been exhausted") })
    }

    @Test func whereItKeepsThem() {
        let file = PastChatIndex.antigravityFile("8b2d", home: URL(fileURLWithPath: "/home"))
        #expect(PastChatIndex.antigravityID(of: file) == "8b2d" && PastChatIndex.antigravityID(of: URL(fileURLWithPath: "/home/a/transcript_full.jsonl")) == nil)
        #expect(PastChatIndex.antigravityFolder(#"["file:///work/my%20shop","file:///work/two"]"#) == "/work/my shop")
    }

    /// Of the files it has open, only a conversation's database says which one is its own.
    @Test func itsOpenFiles() {
        let folder = "/Users/ana/.gemini/antigravity-cli/"
        #expect(AISessionMatch.mayBeSession(folder + "conversations/8b2d.db") && !AISessionMatch.mayBeSession(folder + "conversation_summaries.db"))
        #expect(!AISessionMatch.mayBeSession(folder + "conversations/8b2d.db-wal") && !AISessionMatch.mayBeSession("/Users/ana/shop/orders.db"))
    }

    // MARK: How it's started

    @Test func itsCommands() {
        let listed = "Fetching available models...\ngemini-4-neon-high\tGemini 4 Neon (High)\ngemini-4-neon-xhigh\tGemini 4 Neon (XHigh)\ngemini-4-neon-low\tGemini 4 Neon (Low)\nclaude-sonnet\tClaude Sonnet\n"
        let models = AIProvider.antigravityModels(listed: listed)
        #expect(models.map(\.id) == ["gemini-4-neon", "claude-sonnet"] && models[0].name == "Gemini 4 Neon" && models[0].efforts.map(\.id) == ["low", "high", "xhigh"] && models[1].efforts.isEmpty)
        #expect(AIProvider.antigravity.switchCommand(model: "gemini-4-neon", effort: "low") == "/model gemini-4-neon-low")
        let program = "/opt/homebrew/Caskroom/antigravity-cli/1.6.4/antigravity"
        #expect(AIProvider.of(command: program + " -i hi") == .antigravity && AIProvider.of(command: "/Applications/Antigravity.app/Contents/MacOS/antigravity") == nil)
        #expect(AISessionMatch.command([program, "--model", "gemini-4-neon"]) == "agy --model gemini-4-neon" && AISessionMatch.command(["antigravity", "--conversation", "8b2d"]) == "agy --conversation 8b2d")
        #expect(AIProvider.named("Google") == .antigravity && AIProvider.named("gemini") == .google)
    }
}
