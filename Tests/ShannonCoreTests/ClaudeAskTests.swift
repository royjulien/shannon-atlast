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
