import Foundation
import Testing
@testable import ShannonCore

@Suite struct StayAwakeTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ s: Double) -> Date { start.addingTimeInterval(s) }

    @Test func whileAnAIWorks() {
        var s = StayAwake()
        s.note(working: false, choice: .working, at: at(0))
        #expect(!s.holds)
        s.note(working: true, choice: .working, at: at(15))
        #expect(s.holds)
        // Between two turns it isn't let go.
        s.note(working: false, choice: .working, at: at(60))
        #expect(s.holds)
        s.note(working: true, choice: .working, at: at(90))
        s.note(working: false, choice: .working, at: at(200))
        #expect(s.holds)
        s.note(working: false, choice: .working, at: at(215))
        #expect(!s.holds)
    }

    @Test func alwaysAndNever() {
        var s = StayAwake()
        s.note(working: false, choice: .always, at: at(0))
        #expect(s.holds)
        s.note(working: true, choice: .never, at: at(1))
        #expect(!s.holds)
        s.note(working: false, choice: .working, at: at(500))
        #expect(!s.holds)
    }

    @Test func whatCountsAsWork() {
        var busy = AgentSnapshot(status: .busy)
        #expect(busy.works() && !busy.hasOnlyShells)
        busy.status = .idle
        #expect(!busy.works())
        // It waits for you: nothing would stop.
        #expect(!AgentSnapshot(status: .waiting).works())
        // Shells left running: a build counts, a server on its own doesn't.
        var shells = AgentSnapshot(status: .idle)
        shells.backgroundWork = true
        #expect(shells.works() && shells.hasOnlyShells && !shells.works(onlyServes: true))
    }

    @Test func agentsLeftRunning() {
        var u = ClaudeUsage()
        u.ingest(line: #"{"type":"assistant","timestamp":"2026-12-23T01:00:00.000Z","message":{"id":"m1","role":"assistant","content":[{"type":"tool_use","id":"w1","name":"Workflow","input":{"script":"x"}}],"usage":{}}}"#)
        var a = AgentSnapshot(status: .idle)
        a.usage = u
        a.backgroundWork = true
        #expect(a.works(onlyServes: true) && !a.hasOnlyShells)
        a.status = .waiting
        #expect(a.works())
    }

    /// A /loop sleeps between its rounds: the Mac must not.
    @Test func aLoopBetweenRounds() throws {
        var u = ClaudeUsage()
        func wake(_ input: String, _ time: String) {
            u.ingest(line: #"{"type":"assistant","timestamp":"\#(time)","message":{"id":"\#(time)","role":"assistant","content":[{"type":"tool_use","id":"\#(time)","name":"ScheduleWakeup","input":\#(input)}],"usage":{}}}"#)
        }
        wake(#"{"delaySeconds":1200,"reason":"x","prompt":"y"}"#, "2026-12-23T01:00:00.000Z")
        let set = try #require(u.wakesAt)
        var a = AgentSnapshot(status: .idle)
        a.usage = u
        #expect(a.works(at: set.addingTimeInterval(-1)) && !a.works(at: set.addingTimeInterval(1)))
        #expect(!a.hasOnlyShells)
        wake(#"{"stop":true}"#, "2026-12-23T01:10:00.000Z")
        #expect(u.wakesAt == nil)
    }
}
