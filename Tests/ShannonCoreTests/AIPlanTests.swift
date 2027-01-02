import Foundation
import Testing
@testable import ShannonCore

@Suite("The plan an AI runs on") struct AIPlanTests {
    private func claude(_ plan: String?, email: String = "ana@home.example", account: String?) -> AIPlan? {
        AIPlan(claude: .init(signedIn: true, email: email, plan: plan), state: account.map { Data(#"{"oauthAccount":{\#($0)}}"#.utf8) })
    }

    @Test("Claude's, by the name the company gives it") func claudeName() {
        let mine = #""emailAddress":"ana@home.example","organizationType":"claude_max","planDisplayName":"Ultra","billingType":"stripe_subscription","organizationRole":"admin""#
        #expect(claude("max", account: mine) == AIPlan(name: "Ultra", email: "ana@home.example", kind: .own))
        // Nothing known but what the command says.
        #expect(claude("pro", account: nil)?.name == "Pro")
        #expect(claude("max", account: nil) == AIPlan(name: nil, email: "ana@home.example")) // Max or Ultra: it can't tell
        #expect(claude("free", account: nil)?.kind == .free)
        #expect(claude(nil, account: nil) == nil)
        #expect(AIPlan(claude: .init(signedIn: false, plan: "max"), state: nil) == nil)
    }

    @Test("another account's file says nothing of this one") func claudeOtherAccount() {
        let other = #""emailAddress":"work@shop.example","organizationType":"claude_team","planDisplayName":"Team","billingType":"apple_subscription""#
        #expect(claude("pro", account: other) == AIPlan(name: "Pro", email: "ana@home.example", kind: .own))
    }

    @Test("who can change Claude's") func claudeKinds() {
        let mine = #""emailAddress":"ana@home.example""#
        #expect(claude("team", account: mine + #","organizationRole":"user""#)?.kind == .team(canChange: false))
        #expect(claude("team", account: mine + #","organizationRole":"owner""#)?.kind == .team(canChange: true))
        #expect(claude("pro", account: mine + #","billingType":"apple_subscription""#)?.kind == .store("Apple"))
    }

    private static let codexPlans: [(String, String?, AIPlan.Kind)] = [
        ("plus", "Plus", .own), ("prolite", "Pro", .own), ("free", "Free", .free), ("go", "Go", .own),
        ("self_serve_business_prolite", "Business", .team(canChange: false)), ("team", "Business", .team(canChange: false)),
        ("ent26", "Enterprise", .team(canChange: false)), ("edu_plus", "Edu", .team(canChange: false)),
        ("brand_new", "Brand New", .own), ("unknown", nil, .own),
    ]

    @Test("Codex's, among what else its app writes", arguments: codexPlans)
    func codex(word: String, name: String?, kind: AIPlan.Kind) {
        let text = """
        {"id":0,"result":{"userAgent":"x"}}
        {"method":"account/updated","params":{"authMode":"chatgpt"}}
        {"id":1,"result":{"account":{"type":"chatgpt","email":"ana@home.example","planType":"\(word)"},"requiresOpenaiAuth":true}}
        """
        #expect(AIPlan(codex: text) == AIPlan(name: name, email: "ana@home.example", kind: kind))
    }

    @Test("an API key has no plan, and no answer is none") func codexWithout() {
        #expect(AIPlan(codex: #"{"id":1,"result":{"account":{"type":"apiKey"}}}"#) == nil)
        #expect(AIPlan(codex: #"{"id":1,"result":{"account":null,"requiresOpenaiAuth":true}}"#) == nil)
        #expect(AIPlan(codex: "not JSON\n") == nil)
        #expect(AIPlan.codexAnswer(in: #"{"id":0,"result":{}}"#) == nil)
        #expect(AIPlan.codexQuestion.split(separator: "\n").allSatisfy { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) != nil })
    }

    @Test("Grok's, with what's used of it") func grok() throws {
        let json = Data(#"{"status":"ok","plan":"Premium","period":"weekly","usedPercent":42.5,"resetsAt":"2027-01-05T00:00:00Z","payAsYouGo":{"mode":"limited","usedCents":250,"limitCents":2000},"partialFailure":null}"#.utf8)
        #expect(AIPlan(grok: json) == AIPlan(name: "Premium"))
        let usage = try #require(PlanUsage(grok: json, at: .distantPast))
        #expect(usage.limits.map(\.kind) == [.week] && usage.limits[0].percent == 42.5 && usage.limits[0].resetsAt != nil)
        #expect(usage.credits.on && usage.credits.spent?.contains("2.50") == true)
        #expect(AIPlan(grok: Data(#"{"status":"ok","plan":"Free","period":null,"usedPercent":null}"#.utf8))?.kind == .free)
        #expect(PlanUsage(grok: Data(#"{"status":"ok","plan":"Free","usedPercent":null}"#.utf8), at: .now) == nil)
        #expect(AIPlan(grok: Data(#"{"status":"ok","plan":null}"#.utf8)) == AIPlan(name: nil))
        #expect(AIPlan(grok: Data(#"{"status":"managedByTeam"}"#.utf8))?.kind == .team(canChange: false))
        for none in [#"{"status":"apiKey"}"#, #"{"status":"noBillingData"}"#, "Error"] { #expect(AIPlan(grok: Data(none.utf8)) == nil) }
    }

    private static let said: [(AIProvider, AIPlan, String, String)] = [
        (.claude, AIPlan(name: "Max", email: "ana@home.example"), "Max plan, ana@home.example", "You can move to a bigger or smaller plan. You confirm it on claude.ai."),
        (.claude, AIPlan(name: "Ultra"), "Ultra plan", "You can move to a smaller plan. You confirm it on claude.ai."),
        (.openai, AIPlan(name: "Free", kind: .free), "ChatGPT Free plan", "You can move to a bigger plan. You confirm it on chatgpt.com."),
        (.openai, AIPlan(name: "Orbit"), "ChatGPT Orbit plan", "You can change your plan on chatgpt.com. Nothing changes until you confirm it there."),
        (.openai, AIPlan(name: "Business", kind: .team(canChange: false)), "ChatGPT Business plan", "This is a team plan. Only its admin can change it, on chatgpt.com."),
        (.claude, AIPlan(name: "Pro", kind: .store("Apple")), "Pro plan", "You pay for this plan through Apple, so you change it there, in your subscriptions."),
        (.antigravity, AIPlan(name: nil), "Signed in with your Google account", "You can change your plan on Google One. Nothing changes until you confirm it there."),
        (.grok, AIPlan(name: nil, email: "ana@home.example"), "Signed in with your plan, ana@home.example", "You can change your plan on grok.com. Nothing changes until you confirm it there."),
    ]

    @Test("what Settings says of it", arguments: said) func saying(ai: AIProvider, plan: AIPlan, line: String, how: String) {
        #expect(plan.line(ai) == line)
        #expect(plan.how(ai) == how)
    }

    @Test("every AI with plans has a page of its own company") func pages() {
        for ai in AIProvider.allCases where ai != .google {
            for free in [true, false] { #expect(AIPlan.page(ai, free: free)?.scheme == "https") }
        }
        #expect(AIPlan.page(.google, free: true) == nil)
    }
}
