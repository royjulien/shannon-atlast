import Testing
@testable import ShannonCore

struct ClaudeAskTests {
    @Test func aCommandToAllow() throws {
        let ask = try #require(ClaudeAsk(rows: [
            " Bash command",
            "",
            "   npm install",
            "   Install the dependencies",
            "",
            " Do you want to proceed?",
            " ❯ 1. Yes",
            "   2. Yes, and don't ask again for npm commands in /repo",
            "   3. No",
            "",
            " Esc to cancel · Tab to amend",
        ]))
        #expect(ask.isPermission)
        #expect(ask.title == "Claude wants to run" && ask.subject == "npm install")
        #expect(ask.allow?.number == 1 && ask.refuse?.number == 3 && ask.current == 1)
    }

    /// The question in plain words, and what its yes says.
    @Test func whatItAsksInPlainWords() throws {
        func ask(_ rows: [String]) throws -> ClaudeAsk { try #require(ClaudeAsk(rows: rows + [" ❯ 1. Yes", "   2. No"])) }
        let line = "╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌"
        let install = try ask([" Bash command", " Install the dependencies", "", line, " │ npm install", line, "", " Do you want to proceed?"])
        #expect(install.question == "Install the dependencies?" && install.yes == "Install the dependencies" && install.meaning == nil)
        let long = try ask([" Bash command", " Put every photo of the winter sale online", "", line, " │ ./go", line, "", " Do you want to proceed?"])
        #expect(long.question == "Put every photo of the winter sale online?" && long.yes == "Yes, do it")
        let bare = try ask([" Bash command", "", "   ./go", "", " Do you want to proceed?"])
        #expect(bare.question == "Claude wants to run a command" && bare.subject == "./go" && bare.yes == "Yes, do it")
        let boxed = try ask([" Bash command", "", line, " │ rm -rf build", line, "", " Do you want to proceed?"])
        #expect(boxed.question == "Claude wants to run a command" && boxed.subject == "rm -rf build" && boxed.reason == nil)
        let wrapped = try ask([" Bash command", " Take the old photos out of the shop's folder, then make the", " small ones again", "", line, " │ ./go", line, "", " Do you want to proceed?"])
        #expect(wrapped.reason == "Take the old photos out of the shop's folder, then make the small ones again" && wrapped.meaning == nil)
        let tool = try ask([" Tool use", "", "   shop - publish_page(page: \"winter\") (MCP)", "   Publishes a page", "", " Do you want to proceed?"])
        #expect(tool.question == "Claude wants to use shop" && tool.subject == nil && !tool.isSimple)
        let edit = try ask([" Edit file", " src/cart/total.ts", "", " Do you want to make this edit to total.ts?"])
        #expect(edit.question == "Edit total.ts?" && edit.yes == "Edit it" && edit.subject == "src/cart/total.ts")
    }

    /// As Claude Code 2.1 draws it.
    @Test func aCommandInItsBox() throws {
        let ask = try #require(ClaudeAsk(rows: [
            " Bash command",
            " Create a directory and touch a file",
            "",
            "╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌",
            " │ mkdir -p new &&",
            " │  touch new/a.txt",
            "╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌",
            "",
            " Do you want to proceed?               ents-apps/a.txt",
            " ❯ 1. Yes",
            "   2. Yes, and don’t ask again for: mkdir *",
            "   3. Yes, and switch to auto mode · auto mode handles these prompts for you",
            "   4. No",
            "",
            " tab to amend · esc to cancel",
        ]))
        #expect(ask.title == "Claude wants to run" && ask.subject == "mkdir -p new && touch new/a.txt")
        #expect(ask.allow?.number == 1 && ask.refuse?.number == 4)
        #expect(ask.reason == "Create a directory and touch a file" && ask.isSimple)
        #expect(ask.alsoAllow.map(\.number) == [2, 3])
    }

    /// Why it asks, and that it stops waiting: under the command's box, over the question.
    static let warned = [
        "────────────────────────────────────────",
        " Bash command",
        " Look at the pictures",
        "╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌",
        " │ X=$(find . -name y) node a.mjs",
        "╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌",
        "",
        " │ Claude Code can't be sure it read this command the way the shell will, so",
        " │ it can't rule out a dangerous removal.",
        "⚠ Claude Code will automatically block this request in 1:26, to avoid",
        "holding up an unattended session",
        "", "",
        "Do you want to proceed?",
        "❯ 1. Yes",
        "  2. No",
    ]

    @Test func itsWarningsShow() throws {
        let screen = Self.warned + ["tab to amend · esc to cancel"]
        let read = AIScreen.read(screen, by: .claude)
        #expect(read.state == .question && AIScreen.linesLeftOut(screen) == nil)
        let ask = try #require(ClaudeAsk(rows: Array(screen[read.rows])))
        #expect(ask.subject == "X=$(find . -name y) node a.mjs" && ask.question == "Look at the pictures?" && ask.isSimple)
        #expect(ask.note == "Claude Code can't be sure it read this command the way the shell will, so it can't rule out a dangerous removal.\n\nClaude Code will automatically block this request in 1:26, to avoid holding up an unattended session")
    }

    /// Taller than its terminal, its top is left out, with the command in it.
    @Test func aQuestionTallerThanItsTerminal() throws {
        let screen = Array(Self.warned[5...]) + ["↑ 9 more lines", "tab to amend · esc to cancel"]
        #expect(AIScreen.linesLeftOut(screen) == 9)
        let read = AIScreen.read(screen, by: .claude)
        #expect(read.state == .question)
        let ask = try #require(ClaudeAsk(rows: Array(screen[read.rows])))
        // Not a card of the app's own, which would leave out that something is missing.
        #expect(ask.isPermission && !ask.runs && !ask.isSimple)
        #expect(ask.options.map(\.label) == ["Yes", "No"])
        #expect(AIScreen.linesLeftOut(["⏺ It says:", "❯ 1. Yes", "↑ 9 more lines", "────────────────────────", "❯ ", "────────────────────────"]) == nil)
    }

    @Test func anEditToAllow() throws {
        let ask = try #require(ClaudeAsk(rows: [
            " Edit file",
            " README.md",
            "╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌",
            " 1  # Title",
            "╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌",
            " Do you want to make this edit to README.md?",
            " ❯ 1. Yes",
            "   2. Yes, allow all edits during this session (shift+tab)",
            "   3. No",
        ]))
        #expect(ask.title == "Claude wants to edit" && ask.subject == "README.md" && !ask.isSimple)
    }

    @Test func aQuestionWithAnswers() throws {
        let ask = try #require(ClaudeAsk(rows: [
            "  Color",
            "",
            "  Which color do you prefer?",
            "  ❯ 1. Red",
            "       Warm",
            "    2. Green",
            "    3. Type something else",
        ]))
        #expect(!ask.isPermission && ask.title == "Which color do you prefer?")
        #expect(ask.options.map(\.label) == ["Red", "Green", "Type something else"])
        #expect(ask.details == [1: "Warm"] && ask.ownWords?.number == 3 && ask.isSimple)
        let ticks = try #require(ClaudeAsk(rows: ["Which ones?", " ❯ 1. [ ] Red", "   2. [x] Green"]))
        #expect(!ticks.isSimple)
        // "Northern" isn't a no, nor "Yesterday" a yes.
        let names = try #require(ClaudeAsk(rows: ["Which?", " ❯ 1. Yesterday", "   2. Northern"]))
        #expect(!names.isPermission)
    }

    /// A long question has a bar down its left, and Claude moves the cursor over some of the gaps instead of writing
    /// spaces: those cells hold nothing. The phone said "│ There are … │Arethosethevideos…", with one answer of three.
    @Test func aLongQuestionDrawnWithGaps() throws {
        func row(_ text: String) -> String { AIScreen.row(text.map { (character: $0 == "_" ? Character("\0") : $0, width: 1) }) }
        let rows = ["────────────────────────────────────────", " ☐ Videos", "",
                    "│ There are no video files on GitHub. The only things that play are the demo windows",
                    "│_Are_those_the_videos_you_want_gone?", "",
                    "❯ 1. Yes, use images and GIFs", "__ __The demo windows become still pictures.",
                    "__2._No, keep the demo windows", "_____They_stay as they are.", "__3. Type something.",
                    "────────────────────────────────────────", "__4. Chat about this", "", "Enter to select · ↑/↓ to navigate · Esc to cancel"].map(row)
        let screen = AIScreen.read(rows, by: .claude)
        #expect(screen.state == .question)
        let ask = try #require(ClaudeAsk(rows: Array(rows[screen.rows])))
        #expect(ask.title == "There are no video files on GitHub. The only things that play are the demo windows Are those the videos you want gone?")
        #expect(ask.options.map(\.label) == ["Yes, use images and GIFs", "No, keep the demo windows", "Type something.", "Chat about this"])
        #expect(ask.details[1] == "The demo windows become still pictures." && ask.details[2] == "They stay as they are.")
        #expect(ask.ownWords?.number == 3 && ask.isSimple && ask.note == nil)
        // The second half of a wide character isn't a gap.
        #expect(AIScreen.row([(character: "你", width: 2), (character: "\0", width: 0), (character: "\0", width: 1), (character: "a", width: 1)]) == "你\0 a")
    }

    /// What ChatGPT asks while it goes on working: folded to a line over its field, then opened there.
    @Test func whatChatGPTAsksWhileItWorks() throws {
        let working = ["› plan the winter sale", "", "• Working (4s • esc to interrupt)", ""], field = ["", "› Ask Codex to do anything", "", "  gpt-6.3 high · ~/shop"]
        for line in ["  ? 1 question", "  ? 2 questions · 15s"] {
            #expect(AIScreen.foldsQuestions(working + [line, "    ⇧← to answer"] + field, by: .openai), "\(line)")
        }
        #expect(!AIScreen.foldsQuestions(working + ["  ? 2 questions left", "  Press a key to answer"] + field, by: .openai))
        #expect(!AIScreen.foldsQuestions(working + field, by: .openai))

        let picks = working + ["  1 of 2", "  Which size goes first?", "", "  › 1. Queen, as it sells the most every", "       winter", "    2. King", "    3. Other", "",
                               "  enter submit   ⌃] skip   ⇧→ main prompt", "  ⇧← next question"]
        let screen = AIScreen.read(picks, by: .openai)
        #expect(screen.state == .question && screen.keys.map(\.label) == ["Skip"] && screen.keys.allSatisfy(\.leaves))
        let ask = try #require(ClaudeAsk(rows: Array(picks[screen.rows]), by: .openai))
        #expect(ask.title == "Which size goes first?" && ask.note == nil && ask.isSimple && ask.takesWords)
        #expect(ask.options.map(\.label) == ["Queen, as it sells the most every winter", "King", "Other"] && ask.ownWords?.number == 3)
        // More than it can show: the last one there isn't the one for your own words.
        let part = ["  Which size?", "", "  › 2. King", "", "  enter submit   ⌃] skip", "  option 2/3   ⇧→ main prompt"]
        #expect(ClaudeAsk(rows: part, by: .openai)?.ownWords == nil && AIScreen.read(part, by: .openai).keys.map(\.label) == ["Skip"])

        // Nothing to pick.
        let words = working + ["  What should the banner say?", "", "  Type your answer", "", "  enter submit   ⌃] skip   ⇧→ main prompt"]
        let open = AIScreen.read(words, by: .openai)
        let say = try #require(ClaudeAsk(rows: Array(words[open.rows]), by: .openai))
        #expect(open.state == .question && say.title == "What should the banner say?" && say.note == nil && say.wordsOnly && say.takesWords && say.isSimple)
    }

    /// An answer and what it means, side by side, each over several lines.
    @Test func twoColumns() throws {
        let rows = ["  Question 1/1 (1 unanswered)", "  Choose one.", "",
                    "  › 1. Keep the long status words (Recommended    Keeps every state, with", "       for work that runs overnight)              room to debug.",
                    "    2. Add a short one                            Simpler words.", "", "  tab to add notes | enter to submit answer | esc to interrupt"]
        let ask = try #require(ClaudeAsk(rows: rows, by: .openai))
        #expect(ask.options.map(\.label) == ["Keep the long status words (Recommended for work that runs overnight)", "Add a short one"])
        #expect(ask.details == [1: "Keeps every state, with room to debug.", 2: "Simpler words."])
    }

    @Test func nothingToPick() { #expect(ClaudeAsk(rows: ["Loading…"]) == nil) }

    /// Two commands in a row look alike: a click meant for the first must not answer the second.
    @Test func theNextQuestionIsAnotherOne() throws {
        func box(_ command: String, cursor: Int) throws -> ClaudeAsk {
            try #require(ClaudeAsk(rows: [" Bash command", "", "   \(command)", "", " Do you want to proceed?",
                                          (cursor == 1 ? " ❯ " : "   ") + "1. Yes", (cursor == 2 ? " ❯ " : "   ") + "2. No"]))
        }
        #expect(try box("npm install", cursor: 1).isSame(as: box("npm install", cursor: 2)))
        #expect(try !box("npm install", cursor: 1).isSame(as: box("rm -rf build", cursor: 1)))
        #expect(try box("npm install", cursor: 1).takesWords)
    }
}
