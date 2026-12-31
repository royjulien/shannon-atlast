import Foundation
import Testing
@testable import ShannonCore

/// The time beside a chat on the phone. After Shannon opened again, all of them said "5 min".
@Suite struct LastWordTests {
    private func usage(_ lines: [String]) -> ClaudeUsage {
        var usage = ClaudeUsage()
        for line in lines { usage.ingest(TranscriptLine.object(line)!) }
        return usage
    }
    private func date(_ s: String) -> Date { try! Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(s) }
    private let asked = #"{"type":"user","timestamp":"2026-12-22T16:40:00.000Z","message":{"role":"user","content":"Hello"}}"#
    private let answered = #"{"type":"assistant","timestamp":"2026-12-22T16:43:12.120Z","message":{"role":"assistant","model":"m","content":[{"type":"text","text":"Hi"}],"usage":{"input_tokens":1}}}"#

    @Test func openingAgainSaysNothing() {
        var agent = AgentSnapshot(status: .idle)
        agent.resumed = true
        let opened = date("2026-12-31T20:08:34.000Z")
        // Not read yet: no time, not the one it was opened at.
        #expect(agent.lastWord(fileChanged: opened) == nil)
        agent.usage = usage([asked, answered, #"{"type":"cost-state","timestamp":"2026-12-31T20:08:34.000Z"}"#, #"{"type":"mode","mode":"normal"}"#])
        #expect(agent.lastWord(fileChanged: opened) == date("2026-12-22T16:43:12.120Z"))
    }

    @Test func yourMessageCountsToo() {
        let later = asked.replacingOccurrences(of: "16:40", with: "16:50")
        #expect(usage([asked, answered, later]).lastWordAt == date("2026-12-22T16:50:00.000Z"))
    }

    @Test func aNewOneGoesByItsFile() {
        let now = date("2026-12-31T20:08:34.000Z")
        #expect(AgentSnapshot(status: .idle).lastWord(fileChanged: now) == now)
    }
}
