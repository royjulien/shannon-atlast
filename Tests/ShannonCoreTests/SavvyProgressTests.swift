import Foundation
import Testing
@testable import ShannonCore

@Suite struct SavvyProgressTests {
    private func call(_ id: String, _ name: String, _ input: String, sidechain: Bool = false) -> String {
        #"{"type":"assistant","isSidechain":\#(sidechain),"message":{"id":"\#(id)","usage":{"output_tokens":1},"content":[{"type":"tool_use","id":"t\#(id)","name":"\#(name)","input":\#(input)}]}}"#
    }

    @Test func theFlowFollowsProgressCalls() throws {
        var u = ClaudeUsage()
        u.ingest(line: call("1", "mcp__savvy-progress__progress",
            #"{"title":"Dark mode","phase":"delegate","tasks":[{"title":"Theme tokens","tier":"medium"},{"title":"Toggle","tier":"savvy-light","after":[1]}]}"#))
        var f = try #require(u.savvyFlow)
        #expect(f.title == "Dark mode" && f.total == 2 && f.done == 0 && f.phase == .delegate)
        #expect(f.tasks.map(\.tier) == ["medium", "light"] && f.tasks[1].after == [1])
        #expect(f.label(running: 1) == "Tasks 0/2")

        u.ingest(line: call("2", "mcp__savvy-progress__progress", #"{"done":5}"#))
        f = try #require(u.savvyFlow)
        #expect(f.done == 2 && f.title == "Dark mode") // capped at total, title kept

        // A subagent's call is ignored, as the mod ignores it.
        u.ingest(line: call("3", "mcp__savvy-progress__progress", #"{"title":"Hijack"}"#, sidechain: true))
        #expect(u.savvyFlow?.title == "Dark mode")

        u.ingest(line: call("4", "mcp__savvy-progress__progress", #"{"finished":true}"#))
        #expect(u.savvyFlow?.isFinished == true && u.savvyFlow?.phase == .close && u.savvyFlow?.ratio == 1)

        // A new title starts over.
        u.ingest(line: call("5", "mcp__savvy-progress__progress", #"{"title":"Next","total":3}"#))
        #expect(u.savvyFlow?.title == "Next" && u.savvyFlow?.done == 0 && u.savvyFlow?.tasks.isEmpty == true)
        #expect(u.savvyFlow?.planned(started: []).isEmpty == true)
    }

    @Test func aWorkerStartsAFlow() {
        var u = ClaudeUsage()
        u.ingest(line: call("1", "Agent", #"{"description":"Fix it","subagent_type":"savvy-flow:savvy-careful"}"#))
        #expect(u.savvyFlow?.phase == .delegate && u.savvyFlow?.title == "savvy-flow")
        var plain = ClaudeUsage()
        plain.ingest(line: call("1", "Agent", #"{"description":"Look","subagent_type":"Explore"}"#))
        #expect(plain.savvyFlow == nil)
    }

    @Test func plannedTasksAreThoseNoRunTook() {
        let f = SavvyFlow.merge(nil, ["tasks": [["title": "A", "tier": "light"], ["title": "B", "tier": "heavy"]]])
        #expect(f.planned(started: [" a "]).map(\.number) == [2])
    }

    @Test func aWorkerReportsItsSteps() {
        var a = SubagentActivity()
        a.ingest(line: #"{"type":"assistant","message":{"usage":{"input_tokens":10,"cache_read_input_tokens":2000},"content":[{"type":"tool_use","id":"s1","name":"mcp__savvy-progress__step","input":{"done":0,"total":4}}]}}"#)
        a.ingest(line: #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"s2","name":"mcp__savvy-progress__step","input":{"done":2,"note":"tests"}}]}}"#)
        #expect(a.step == SavvyStep(done: 2, total: 4, note: "tests"))
        #expect(a.contextTokens == 2010)
    }
}
