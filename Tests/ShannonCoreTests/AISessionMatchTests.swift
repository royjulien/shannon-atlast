import Foundation
import Testing
@testable import ShannonCore

@Suite struct AISessionMatchTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func resumedIDs() {
        let mcp = ["-c", "mcp_servers.atlast.command=/x/atlast-mcp"]
        #expect(AISessionMatch.resumed(.openai, arguments: ["node", "/bin/codex"] + mcp + ["resume", "01a294fa-c75c"]) == "01a294fa-c75c")
        #expect(AISessionMatch.resumed(.openai, arguments: ["codex", "resume", "-c", "a=b", "abc"]) == "abc")
        #expect(AISessionMatch.resumed(.openai, arguments: ["codex", "resume", "--last"]) == nil)
        #expect(AISessionMatch.resumed(.openai, arguments: ["codex"] + mcp) == nil)
        #expect(AISessionMatch.resumed(.grok, arguments: ["grok", "-r", "s1"]) == "s1")
        #expect(AISessionMatch.resumed(.google, arguments: ["gemini", "--resume", "latest"]) == nil)
    }

    @Test func codexNameTime() {
        let utc = TimeZone(identifier: "UTC")!
        let d = AISessionMatch.codexStarted(fileName: "rollout-2026-12-20T18-58-57-01a29689.jsonl", timeZone: utc)
        #expect(d == ISO8601DateFormatter().date(from: "2026-12-20T18:58:57Z"))
    }

    /// What happened: Echo resumed at 18:57:59 with nothing new to write, a new ChatGPT tab started at
    /// 18:58:55 in the same folder and wrote its file at its first message. Echo took it; the new tab's
    /// chat stayed empty and its effort never updated.
    @Test func aResumedSessionNeverTakesANewFile() {
        let echoStart = t0, newStart = t0.addingTimeInterval(56)
        let echo = AISessionMatch.Candidate(path: "/s/rollout-2026-12-20T11-43-12-01a294fa.jsonl", made: t0.addingTimeInterval(-26000),
                                           written: t0.addingTimeInterval(-8800), mine: true)
        let fresh = AISessionMatch.Candidate(path: "/s/rollout-2026-12-20T18-58-57-01a29689.jsonl", made: newStart.addingTimeInterval(2),
                                            written: newStart.addingTimeInterval(19), mine: true)
        #expect(AISessionMatch.pick([echo, fresh], start: echoStart, resumed: "01a294fa")?.path == echo.path)
        #expect(AISessionMatch.pick([fresh], start: echoStart, resumed: "01a294fa") == nil)
        #expect(AISessionMatch.pick([fresh], start: newStart, resumed: nil)! == (fresh.path, true))
    }

    /// Two new sessions in one folder: the later one's file, written first, isn't the earlier one's.
    @Test func aFileBegunAfterAnotherStartedIsTheOthers() {
        let a = t0, b = t0.addingTimeInterval(60)
        let bFile = AISessionMatch.Candidate(path: "/s/b.jsonl", made: b.addingTimeInterval(2), written: b.addingTimeInterval(30), mine: true)
        #expect(AISessionMatch.pick([bFile], start: a, resumed: nil, rivals: [b]) == nil)
        #expect(AISessionMatch.pick([bFile], start: b, resumed: nil, rivals: [a])?.path == bFile.path)
        let aFile = AISessionMatch.Candidate(path: "/s/a.jsonl", made: a.addingTimeInterval(2), written: b.addingTimeInterval(90), mine: true)
        #expect(AISessionMatch.pick([bFile, aFile], start: a, resumed: nil, rivals: [b])?.path == aFile.path)
    }

    /// A new session never follows a file only written to since it started: that's another tab's (the model,
    /// specs/AISessions.tla, found a new tab showing Echo's conversation this way). A resume without an id may.
    @Test func onlyAnUnnamedResumeFollowsAWrittenFile() {
        let echo = AISessionMatch.Candidate(path: "/s/rollout-2026-12-20T11-43-12-01a294fa.jsonl", made: t0.addingTimeInterval(-9000),
                                           written: t0.addingTimeInterval(10), mine: true)
        #expect(AISessionMatch.pick([echo], start: t0, resumed: nil) == nil)
        #expect(AISessionMatch.pick([echo], start: t0, resumed: nil, followWritten: true)! == (echo.path, false))
        #expect(AISessionMatch.pick([echo], start: t0, resumed: nil, followWritten: true, othersResumed: ["01a294fa"]) == nil)
        #expect(AISessionMatch.resumesUnnamed(.openai, arguments: ["codex", "resume", "--last"]))
        #expect(!AISessionMatch.resumesUnnamed(.openai, arguments: ["codex", "resume", "abc"]))
        #expect(!AISessionMatch.resumesUnnamed(.openai, arguments: ["codex"]))
    }

    /// A chat from days ago: its folder is the day it began, told by its id.
    @Test func whereAnOldCodexChatIs() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let ms = UInt64(1_766_230_000_000) // 2025-12-20 11:26:40 UTC
        let hex = String(ms, radix: 16)
        let digits = String(repeating: "0", count: 12 - hex.count) + hex
        let id = "\(digits.prefix(8))-\(digits.suffix(4))-7abc-8def-0123456789ab"
        #expect(AISessionMatch.codexFolders(id: id, timeZone: utc) == ["2025/12/20", "2025/12/19", "2025/12/21"])
        #expect(AISessionMatch.codexFolders(id: "not-an-id", timeZone: utc).isEmpty)
        #expect(AISessionMatch.codexFolders(id: "9b4e0c1a-1111-4222-8333-444455556666", timeZone: utc).isEmpty) // not a time
    }

    @Test func aProcessAsACommand() {
        #expect(AISessionMatch.command(["node", "/opt/homebrew/bin/codex", "resume", "01a2"]) == "/opt/homebrew/bin/codex resume 01a2")
        #expect(AISessionMatch.command(["codex", "-m", "a b"]) == "codex -m 'a b'")
        #expect(AISessionMatch.command(["/usr/local/bin/node", "--no-warnings", "/opt/homebrew/bin/codex"]) == "/opt/homebrew/bin/codex")
        #expect(AISessionMatch.command(["node", "/x/bin/codex.js", "-m", "a"]) == "/x/bin/codex.js -m a")
        #expect(AISessionMatch.command([]) == nil && AISessionMatch.command(["node"]) == nil)
    }
}
