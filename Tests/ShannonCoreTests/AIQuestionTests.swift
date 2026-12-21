import Testing
@testable import ShannonCore

@Suite struct AIQuestionTests {
    /// Codex asking to let Shannon's browser run a tool: an MCP elicitation, which no phrase listed before.
    let codexTool = [
        "  ▸ Calling atlast.tab_open",
        "",
        "  Field 1/1",
        "  Allow the atlast MCP server to run tool \"tab_open\"?",
        "",
        "  url: file:///Users/someone/Documents/page.html",
        "",
        "› 1. Allow                    Run the tool and continue",
        "  2. Allow for this session   Run the tool and remember this choice",
        "                              for this session",
        "  3. Always allow             Run the tool and remember this choice",
        "                              for future tool calls",
        "  4. Cancel                   Cancel this tool call",
        "  enter to submit | esc to cancel",
    ]

    @Test func codexToolPermission() {
        #expect(AIProvider.openai.question(onScreen: codexTool) == "Allow the atlast MCP server to run tool \"tab_open\"?")
    }

    @Test func atTheTopOfATallScreen() {
        #expect(AIProvider.openai.question(onScreen: codexTool + Array(repeating: "", count: 40)) != nil)
    }

    @Test func anyChoiceListWithKeys() {
        var rows = codexTool
        rows[3] = "  Pick a color for the theme?"
        #expect(AIProvider.openai.question(onScreen: rows) == "Pick a color for the theme?")
        #expect(AIProvider.google.question(onScreen: rows) == "Pick a color for the theme?")
    }

    @Test func notWhileWorkingOrTyping() {
        let working = ["• Reading files", "", "◦ Working (12s • esc to interrupt)", "", "› 1. fix the bug in the parser", "  2. then the tests"]
        #expect(AIProvider.openai.question(onScreen: working) == nil)
        let typing = ["› 1. one thing", "", "  ⏎ send   ⌃J newline"]
        #expect(AIProvider.openai.question(onScreen: typing) == nil)
    }
}
