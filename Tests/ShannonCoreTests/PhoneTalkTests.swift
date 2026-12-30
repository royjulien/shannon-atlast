import Foundation
import PhoneLink
import Testing
@testable import ShannonCore

struct PhoneTalkTests {
    private func conversation(_ lines: [String]) -> Conversation {
        var talk = Conversation()
        for line in lines { if let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] { talk.ingest(object) } }
        return talk
    }

    private func parts(_ talk: Conversation, working: Bool = false, asks: Bool = false) -> [Talk.Part] {
        PhoneTalk.parts(QuietChat.rows(talk.turns), latest: talk.turns.last?.id, working: working, asks: asks)
    }

    private let you = #"{"type":"user","timestamp":"2026-12-30T10:00:00.000Z","message":{"role":"user","content":"Run the tests [Image #1]"}}"#
    private let tool = #"{"type":"assistant","timestamp":"2026-12-30T10:00:02.000Z","message":{"role":"assistant","content":[{"type":"tool_use","id":"a","name":"Bash","input":{"command":"npm test","description":"Run the tests"}}]}}"#
    private let result = #"{"type":"user","timestamp":"2026-12-30T10:00:09.000Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"a","content":"ok"}]}}"#
    private let said = #"{"type":"assistant","timestamp":"2026-12-30T10:00:10.000Z","message":{"role":"assistant","content":[{"type":"text","text":"All passed. To publish:\n\n```bash\n$ npm publish\n```"}]}}"#
    private let ended = #"{"type":"system","subtype":"turn_duration","durationMs":10000,"timestamp":"2026-12-30T10:00:10.000Z"}"#

    @Test func aTurnReadsAsInChat() {
        let all = parts(conversation([you, tool, result, said, ended]))
        #expect(all.count == 4)
        guard case .you(let text, _, _) = all[0].kind, case .said(let answer, let commands) = all[1].kind, case .work(let words, let steps) = all[2].kind,
              case .end(let took) = all[3].kind else { Issue.record("\(all)"); return }
        #expect(text == "Run the tests" && answer.hasPrefix("All passed"))
        #expect(commands == [.init(code: "$ npm publish", command: "npm publish", asks: false)])
        #expect(words == "Ran the tests" && steps.count == 1 && !steps[0].failed && took.hasPrefix("Took "))
        #expect(Set(all.map(\.id)).count == all.count)
    }

    /// While it works its steps come first, and what's already shown keeps its place when more comes.
    @Test func partsKeepTheirNamesAsItGoesOn() {
        let before = parts(conversation([you, tool, result]), working: true), after = parts(conversation([you, tool, result, said]), working: true)
        #expect(before.map(\.id) == Array(after.map(\.id).prefix(before.count)) && after.count == before.count + 1)
    }

    @Test func aLongTalkIsCutAtItsStart() {
        let long = (0..<100).map { Talk.Part(id: "\($0)", .said(String(repeating: "x", count: 10_000), commands: [])) }
        let (kept, cut) = PhoneTalk.fitting(long, most: 200_000)
        #expect(cut && kept.count == 19 && kept.last?.id == "99")
        #expect(PhoneTalk.fitting(Array(long.prefix(3))).cut == false)
        // One that's too long alone still shows.
        #expect(PhoneTalk.fitting([Talk.Part(id: "a", .said(String(repeating: "x", count: 900_000), commands: []))]).parts.count == 1)
    }

    /// What Shannon writes for you reads as what it is.
    @Test func reportsAndFilesAreShort() throws {
        func one(_ text: String) throws -> Talk.Kind? {
            let line = try JSONSerialization.data(withJSONObject: ["type": "user", "timestamp": "2026-12-30T10:00:00.000Z", "message": ["role": "user", "content": text]])
            return parts(conversation([String(decoding: line, as: UTF8.self)])).first?.kind
        }
        #expect(try one("I ran this in a terminal and it worked (exit code 0, 5 s):\n\n```\nnpm test\n```\n\nIt printed nothing.") == .news("“npm test” worked", isTrouble: false))
        let from = "/Users/me/Library/Application Support/Shannon/From iPhone/Photo 1.jpg"
        guard case .you("Look\n\nAttached files:\n- plan.pdf", pictures: 1, _)? = try one("Look\n\nAttached files:\n- \(from)\n- /Users/me/plan.pdf") else { Issue.record("files"); return }
        guard case .you("", pictures: 1, _)? = try one("Attached files:\n- \(from)") else { Issue.record("photo alone"); return }
        guard case .you("Attached files:\nnone", pictures: 0, _)? = try one("Attached files:\nnone") else { Issue.record("words"); return }
    }
}
