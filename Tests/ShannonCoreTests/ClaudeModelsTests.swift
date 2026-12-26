import Foundation
import Testing
@testable import ShannonCore

@Suite struct ClaudeModelsTests {
    private let catalogJSON = Data(#"""
    {"version":2,"catalog":{"config":{"models":[
      {"id":"claude-opus-5-5","name":"Opus 5.5","section":"main","thinking":{"type":"effort"},"runtime":{"effort_levels":["low","medium","high","xhigh","max"],"default_effort":"medium"}},
      {"id":"claude-fable-5-2","name":"Fable 5.2","section":"main","runtime":{"effort_levels":["low","medium","high","xhigh","max"],"default_effort":"medium"}},
      {"id":"claude-haiku-4-5-20251001","name":"Haiku 4.5","section":"overflow","thinking":{"type":"none"},"runtime":{}},
      {"id":"claude-opus-4-6","name":"Opus 4.6","section":"overflow","runtime":{"effort_levels":["low","medium","high","max"],"default_effort":"high"}},
      {"id":"claude-sonnet-4-6","name":"Sonnet 4.6","section":"deprecated","disabled":true,"runtime":{}}
    ]}}}
    """#.utf8)

    @Test func readsAVersionFromAnIdOrAName() {
        #expect(ClaudeModels.parse("claude-opus-5-6")! == ("opus", [5, 6]))
        #expect(ClaudeModels.parse("Opus 5.6 (1M context)")! == ("opus", [5, 6]))
        #expect(ClaudeModels.parse("claude-haiku-4-5-20251001")! == ("haiku", [4, 5]))
        #expect(ClaudeModels.parse("claude-opus-5")! == ("opus", [5]))
        #expect(ClaudeModels.parse("opus")! == ("opus", []))
        #expect(ClaudeModels.parse("gpt-5") == nil)
        #expect(ClaudeModels.same("claude-opus-5-6", "Opus 5.6"))
        #expect(!ClaudeModels.same("claude-opus-5-6", "claude-opus-5-5"))
    }

    @Test func offersEveryVersionNewestFirstWithoutDisabledOnes() {
        let catalog = ClaudeModels.catalog(catalogJSON)
        #expect(catalog.map(\.id) == ["claude-opus-5-5", "claude-fable-5-2", "claude-haiku-4-5-20251001", "claude-opus-4-6"])
        #expect(catalog.first { $0.id.contains("haiku") }?.efforts == [])
        // The catalog is older than Claude Code: the newest known versions come in, with their family's efforts.
        let list = ClaudeModels.list(catalog: catalog, known: ["claude-opus-5-6", "claude-fable-5-2"], current: "Sonnet 5.6")
        #expect(list.map(\.name) == ["Fable 5.2", "Opus 5.6", "Opus 5.5", "Opus 4.6", "Sonnet 5.6", "Haiku 4.5"])
        #expect(list.first { $0.name == "Opus 5.6" }?.id == "claude-opus-5-6")
        #expect(list.first { $0.name == "Opus 5.6" }?.defaultEffort == "medium")
        #expect(list.first { $0.name == "Sonnet 5.6" }?.id == "claude-sonnet-5-6")
        // Nothing saved: still the newest known ones.
        #expect(ClaudeModels.list(catalog: [], known: ["claude-opus-5-6"], current: nil).map(\.id) == ["claude-opus-5-6"])
    }

    @Test func readsTheEffortSavedForAModel() {
        let settings = Data(#"{"modelSettings":{"claude-opus-5-5":{"effortLevel":"high"},"claude-opus-5-6":{"effortLevel":"medium"},"claude-haiku-5-5":{}}}"#.utf8)
        #expect(ClaudeModels.savedEffort(settingsJSON: settings, model: "Opus 5.6") == "medium")
        #expect(ClaudeModels.savedEffort(settingsJSON: settings, model: "claude-opus-5-5") == "high")
        #expect(ClaudeModels.savedEffort(settingsJSON: settings, model: "claude-haiku-5-5") == nil)
    }

    @Test func anEffortStaysWithItsModel() {
        var usage = ClaudeUsage()
        func reply(_ model: String, _ effort: String?) {
            var line: [String: Any] = ["type": "assistant", "message": ["model": model, "usage": ["input_tokens": 1]]]
            line["effort"] = effort
            usage.ingest(line)
        }
        reply("claude-opus-5-6", "max"); #expect(usage.effort == "max")
        reply("claude-opus-5-6", nil); #expect(usage.effort == "max")
        reply("<synthetic>", nil); #expect(usage.effort == "max")
        reply("claude-haiku-5-5", nil); #expect(usage.effort == nil)
    }
}
