import Foundation
import Testing
@testable import ShannonCore

@Suite struct EffortTests {
    private func reply(_ id: String, effort: String?, sidechain: Bool = false) -> String {
        let e = effort.map { #","effort":"\#($0)""# } ?? ""
        return #"{"type":"assistant","isSidechain":\#(sidechain)\#(e),"message":{"id":"\#(id)","model":"claude-opus-5-5","usage":{"output_tokens":1},"content":[]}}"#
    }

    @Test func theLatestReplySaysTheEffort() {
        var u = ClaudeUsage()
        #expect(u.effort == nil)
        u.ingest(line: reply("1", effort: "high"))
        #expect(u.effort == "high")
        u.ingest(line: reply("2", effort: "max"))
        #expect(u.effort == "max")
        // A subagent's reply is its own: the chat's effort stays.
        u.ingest(line: reply("3", effort: "low", sidechain: true))
        #expect(u.effort == "max")
        // A reply that doesn't say keeps what was known.
        u.ingest(line: reply("4", effort: nil))
        #expect(u.effort == "max")
    }
}
