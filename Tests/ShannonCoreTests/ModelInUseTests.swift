import Foundation
import Testing
@testable import ShannonCore

/// Which model a chat answers with, and at which effort, before it has answered anything.
struct ModelInUseTests {
    private let started = [
        " ▐▛███▜▌   Claude Code v2.1.358",
        "▝▜█████▛▘  Opus 5.6 with medium effort · Claude Max",
        "  ▘▘ ▝▝    ~/shop",
        "", "────────────────────────", "❯ ", "────────────────────────", "  ? for shortcuts",
    ]

    @Test func claudeSaysItAsItStarts() {
        #expect(ModelInUse.claude(onScreen: started) == ModelInUse(model: "Opus 5.6", effort: "medium"))
        func beside(_ words: String) -> ModelInUse? { ModelInUse.claude(onScreen: ["▝▜█████▛▘  " + words]) }
        #expect(beside("Opus 5.6 · Claude Max") == ModelInUse(model: "Opus 5.6"))
        #expect(beside("Fable 5.2 (1M context) with xhigh effort · API Usage Billing") == ModelInUse(model: "Fable 5.2", effort: "xhigh"))
        // Too narrow for both: the plan is on the next row.
        #expect(beside("Sonnet 5") == ModelInUse(model: "Sonnet 5"))
        #expect(ModelInUse.claude(onScreen: ["│   Haiku 5.5 · Claude Pro   │ Tips"]) == ModelInUse(model: "Haiku 5.5"))
    }

    @Test func nothingElseIsTakenForIt() {
        for row in ["Opus 5.6 is out", "  Opus 5.6 · Deep work", "❯ 1. Opus 5.6 · Claude Max", "Set model to Opus 5.6", "> Opus 5.6", "", "▝▜█████▛▘  ~/Opus 5"] {
            #expect(ModelInUse.claude(onScreen: [row]) == nil, "\(row)")
        }
    }

    @Test func whatYouChangeInTheTerminalCounts() {
        func then(_ rows: String...) -> ModelInUse? { ModelInUse.claude(onScreen: started + rows) }
        #expect(then("❯ /effort high", "  ⎿  Set effort level to high (saved as your default for new sessions): Comprehensive") == ModelInUse(model: "Opus 5.6", effort: "high"))
        #expect(then("  ⎿  Set effort to max") == ModelInUse(model: "Opus 5.6", effort: "max"))
        #expect(then("  ⎿  Set model to Opus 5.5 and saved as your default for new sessions") == ModelInUse(model: "Opus 5.5"))
        #expect(then("  ⎿  Set model to claude-fable-5", "  ⎿  Set effort level to low (this session only)") == ModelInUse(model: "claude-fable-5", effort: "low"))
        #expect(then("  ⎿  Kept model as `Opus 5.6`") == ModelInUse(model: "Opus 5.6"))
        // Over its message box it says the effort as it is now.
        #expect(then("                    ● high · /effort", "────────────") == ModelInUse(model: "Opus 5.6", effort: "high"))
        #expect(then("❯ low · /effort") == ModelInUse(model: "Opus 5.6", effort: "medium"))
        // Scrolled off the screen, the start still stands.
        #expect(ModelInUse.claude(onScreen: ["  ⎿  Set effort to high"], before: ModelInUse(model: "Opus 5.6", effort: "low")) == ModelInUse(model: "Opus 5.6", effort: "high"))
        #expect(ModelInUse.claude(onScreen: ["❯ "], before: ModelInUse(model: "Opus 5.6")) == ModelInUse(model: "Opus 5.6"))
    }

    @Test func itsCommandSaysIt() {
        func asked(_ ai: AIProvider, _ line: String) -> ModelInUse? { ModelInUse.asked(ai, arguments: line.split(separator: " ").map(String.init)) }
        #expect(asked(.claude, "claude --model opus --effort high") == ModelInUse(model: "opus", effort: "high"))
        #expect(asked(.claude, "claude --model=claude-opus-5-6") == ModelInUse(model: "claude-opus-5-6"))
        #expect(asked(.claude, "claude --resume abc") == nil)
        #expect(asked(.openai, "node codex -c mcp_servers.atlast.command=\"x\" -m gpt-6.3 -c model_reasoning_effort=low") == ModelInUse(model: "gpt-6.3", effort: "low"))
        #expect(asked(.openai, "codex -c model=\"gpt-6.3\"") == ModelInUse(model: "gpt-6.3"))
        #expect(asked(.grok, "grok -m grok-4.7 --effort high") == ModelInUse(model: "grok-4.7", effort: "high"))
        #expect(asked(.google, "gemini -m gemini-3-pro") == ModelInUse(model: "gemini-3-pro"))
    }

    @Test func claudesSettingsSayIt() {
        func saved(_ json: String) -> String? { ClaudeModels.savedModel(settingsJSON: Data(json.utf8)) }
        #expect(saved(#"{"model": "claude-opus-5-6"}"#) == "claude-opus-5-6")
        #expect(saved(#"{"model": "default"}"#) == nil)
        #expect(saved("{}") == nil)
        let options = ClaudeModels.list(catalog: [], known: ["claude-opus-5-5", "claude-opus-5-6", "claude-sonnet-5-6"], current: nil)
        #expect(ClaudeModels.version(of: "opus[1m]", in: options) == "claude-opus-5-6")
        #expect(ClaudeModels.version(of: "claude-opus-5-5", in: options) == "claude-opus-5-5")
        #expect(ClaudeModels.version(of: "haiku", in: options) == "haiku")
    }

    @Test func anAnswerSaysItBetter() {
        var chat = AgentSnapshot(status: .idle)
        chat.starts = ModelInUse(model: "Opus 5.6", effort: "high")
        #expect(chat.model == "Opus 5.6" && chat.effort == "high")
        var said = ClaudeUsage()
        chat.usage = said
        #expect(chat.model == "Opus 5.6" && chat.effort == "high")
        said.model = "claude-sonnet-5-6"
        said.effort = "low"
        chat.usage = said
        #expect(chat.model == "claude-sonnet-5-6" && chat.effort == "low")
    }
}
