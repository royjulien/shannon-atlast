import Foundation
import Testing
import WebKit
@testable import AtlastKit

/// When an AI is said to be using the browser: while something it asked for runs, and no longer.
@Suite(.serialized) @MainActor struct BrowserWorkTests {
    private func soon(_ what: () -> Bool) async -> Bool {
        for _ in 0..<150 { if what() { return true }; try? await Task.sleep(for: .milliseconds(20)) }
        return what()
    }

    @Test func aQuestionAnsweredAfterItsProgramIsOverLeavesNothingAtWork() async {
        let session = Session()
        // Its call ended while the question waited: a program whose time was up.
        let asked = Task { await session.ask("Open this file?", choices: ["Allow"]) }
        #expect(await soon { session.question != nil })
        #expect(session.state == .needsYou && !session.isDone)
        session.answer("Allow")
        #expect(await asked.value == "Allow")
        #expect(session.state == .idle && session.isDone)
    }

    @Test func answeredWhileItsCallRunsItGoesOn() async {
        let session = Session()
        session.calls = 1
        let asked = Task { await session.ask("Which one?", choices: ["A"]) }
        #expect(await soon { session.question != nil })
        session.answer("A")
        _ = await asked.value
        #expect(session.state == .working)
    }

    @Test func aStoppedCallTakesItsQuestionBack() async {
        let session = Session()
        let first = Task { await session.ask("First?", choices: []) }
        #expect(await soon { session.question != nil })
        let second = Task { await session.ask("Second?", choices: []) }
        second.cancel() // still waiting for its turn
        #expect(await second.value != "")
        #expect(session.question?.text == "First?")
        first.cancel()
        _ = await first.value
        #expect(session.question == nil && session.state == .idle)
    }

    @Test func aPageThatNeverAnswersIsGivenUpOn() async throws {
        #expect(try await PageAnswer.wait(upTo: 5) { 7 } as? Int == 7)
        await #expect(throws: ToolError.self) {
            _ = try await PageAnswer.wait(upTo: 0.1) { try await Task.sleep(for: .seconds(3)); return nil }
        }
        let stuck = Task { () -> Bool in
            do { _ = try await PageAnswer.wait(upTo: 60) { try await Task.sleep(for: .seconds(3)); return nil }; return false } catch { return true }
        }
        try await Task.sleep(for: .milliseconds(50))
        stuck.cancel()
        let began = Date.now
        #expect(await stuck.value)
        #expect(Date.now.timeIntervalSince(began) < 1)
    }
}
