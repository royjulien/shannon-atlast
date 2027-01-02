import Foundation
import Testing
@testable import ShannonCore

struct ClaudeAccountTests {
    private let failed = #"{"type":"assistant","isApiErrorMessage":true,"error":"authentication_failed","timestamp":"2026-12-15T11:17:52.487Z","message":{"role":"assistant","model":"<synthetic>","content":[{"type":"text","text":"Login expired · Please run /login"}],"usage":{"input_tokens":0,"output_tokens":0}}}"#
    private let answered = #"{"type":"assistant","timestamp":"2026-12-15T12:59:38.000Z","message":{"id":"m1","role":"assistant","model":"claude-opus-5-5","content":[{"type":"text","text":"Done"}],"usage":{"input_tokens":5,"output_tokens":5}}}"#
    private let limited = #"{"type":"assistant","isApiErrorMessage":true,"error":"rate_limit","timestamp":"2026-12-15T12:59:39.000Z","message":{"role":"assistant","content":[{"type":"text","text":"Limit reached"}],"usage":{"input_tokens":0,"output_tokens":0}}}"#

    @Test func readsAuthStatus() throws {
        let json = #"{"loggedIn":true,"authMethod":"claude.ai","loginExpiresAt":"2027-01-13T01:12:48.083Z","email":"a@b.c","subscriptionType":"max"}"#
        let status = try #require(ClaudeAccountStatus(json: Data(json.utf8)))
        #expect(status.signedIn && status.plan == "max" && status.email == "a@b.c")
        let expires = try #require(status.expires)
        #expect(!status.endsSoon(now: expires.addingTimeInterval(-10 * 86_400)))
        #expect(status.endsSoon(now: expires.addingTimeInterval(-2 * 86_400)))
        let out = try #require(ClaudeAccountStatus(json: Data(#"{"loggedIn":false,"loginExpiresAt":null}"#.utf8)))
        #expect(!out.signedIn && out.expires == nil && !out.endsSoon())
        #expect(ClaudeAccountStatus(json: Data("unknown command".utf8)) == nil)
    }

    @Test func noticesAnUnansweredMessageAndItsRecovery() {
        var usage = ClaudeUsage()
        usage.ingest(line: failed)
        #expect(usage.signedOut && usage.lastReplyAt != nil)
        usage.ingest(line: answered)
        #expect(!usage.signedOut)
        usage.ingest(line: limited) // another kind of error isn't a sign-in problem
        #expect(!usage.signedOut)
    }

    @Test func chatNeverSaysLogin() {
        var chat = Conversation()
        chat.ingest(line: #"{"type":"user","message":{"role":"user","content":"<command-name>/focus</command-name><command-args></command-args>"}}"#)
        #expect(chat.turns.isEmpty)
        chat.ingest(line: #"{"type":"user","message":{"role":"user","content":"hello"}}"#)
        chat.ingest(line: failed)
        #expect(chat.turns.last?.answer == [ClaudeAccountStatus.signedOutText])
    }
}
