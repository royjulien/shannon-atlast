import Testing
@testable import AtlastKit

@MainActor struct WebAITests {
    @Test func aProgramIsNamedAsPeopleKnowIt() {
        #expect(WebAI(client: "claude-code")?.name == "Claude")
        #expect(WebAI(client: "codex-mcp-client")?.id == "openai")
        #expect(WebAI(client: "Grok CLI")?.name == "Grok")
        #expect(WebAI(client: "gemini-cli-mcp-client")?.name == "Gemini")
        #expect(WebAI(client: "") == nil)
        #expect(WebAI(client: "some-editor") == nil)
    }

    @Test func severalAreSaidTogether() {
        let one = Session(), other = Session(), third = Session()
        one.client = "claude-code"; other.client = "codex-mcp-client"; third.client = "claude-code"
        #expect([one, third].has == "Claude has")
        #expect([one, other, third].has.hasSuffix(" have"))
        #expect(Session().who == "AI")
    }
}
