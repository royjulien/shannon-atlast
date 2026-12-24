import Foundation
import Testing
@testable import ShannonCore

@Suite struct AIProviderTests {
    @Test func aCommandLineSaysWhichAI() {
        #expect(AIProvider.of(command: "grok -m grok-4.7") == .grok)
        #expect(AIProvider.of(command: "/opt/homebrew/bin/codex") == .openai)
        #expect(AIProvider.of(command: "claude --resume abc") == .claude)
        #expect(AIProvider.of(command: "gemini -i 'hi'") == .google)
        #expect(AIProvider.of(command: "ls -la") == nil)
    }

    @Test func startingWithAModelAndEffort() {
        #expect(AIProvider.grok.startCommand(model: "grok-4.7", effort: "high") == "grok -m grok-4.7 --effort high")
        #expect(AIProvider.openai.startCommand(model: "", effort: "low") == "codex -c model_reasoning_effort=low")
        #expect(AIProvider.claude.startCommand(model: "opus", effort: nil) == "claude --model opus")
        #expect(AIProvider.google.startCommand() == "gemini")
        // Where Shannon installs them there's a space in the way: quoted once, or no terminal finds it.
        #expect(AIProvider.openai.startCommand(program: "/Users/me/Library/Application Support/Shannon/ai/bin/codex") == "'/Users/me/Library/Application Support/Shannon/ai/bin/codex'")
    }

    @Test func grokModelsComeFromItsOwnList() throws {
        let json = #"{"models":{"grok-4.7":{"info":{"id":"grok-4.7","name":"Grok 4.7","hidden":false,"reasoning_efforts":[{"value":"xhigh","label":"Extra High"},{"value":"high","label":"High","default":true},{"value":"low","label":"Low"}]}},"old":{"info":{"id":"old","name":"Old","hidden":true}}}}"#
        let models = try #require(AIProvider.grokModels(Data(json.utf8)))
        #expect(models.map(\.id) == ["grok-4.7"])
        #expect(models[0].efforts.map(\.id) == ["low", "high", "xhigh"])
        #expect(models[0].defaultEffort == "high")
    }
}

@Suite struct PaneAITests {
    @Test func aTabRemembersTheAIStartedInIt() throws {
        var tab = TerminalTab(cwd: "/tmp")
        tab.updatePane(tab.id) { $0.ai = .grok }
        #expect(tab.pane(tab.id)?.ai == .grok)
        let back = try JSONDecoder().decode(TerminalTab.self, from: JSONEncoder().encode(tab))
        #expect(back.pane(back.id)?.ai == .grok)
    }
}
