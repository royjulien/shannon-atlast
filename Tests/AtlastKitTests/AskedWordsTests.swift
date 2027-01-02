import Testing
@testable import AtlastKit

/// How a question's words are set out on its card.
struct AskedWordsTests {
    @Test func stepsItGave() {
        let words = AskedWords("Shopify wants to confirm it's you.", steps: ["Click Verify", " ", "Use your fingerprint "])
        #expect(words.title == "Shopify wants to confirm it's you.")
        #expect(words.rest == nil)
        #expect(words.steps == ["Click Verify", "Use your fingerprint"])
    }

    @Test func aLongQuestionKeepsEveryWord() {
        let words = AskedWords("Shopify wants to confirm it's you before it saves Stock Sync for the Support OSC role. Please open the page, click Verify and use your fingerprint or passkey. Then choose Done.")
        #expect(words.title == "Shopify wants to confirm it's you before it saves Stock Sync for the Support OSC role.")
        #expect(words.rest == "Please open the page, click Verify and use your fingerprint or passkey. Then choose Done.")
        #expect(words.steps.isEmpty)
    }

    @Test func aShortQuestionStaysWhole() {
        #expect(AskedWords("Ready? Which address?") == AskedWords("Ready? Which address?", steps: []))
        #expect(AskedWords("Ready? Which address?").title == "Ready? Which address?")
    }

    @Test func aListIsSteps() {
        let words = AskedWords("Please sign in to QuickBooks:\n1. Type the code\n2) Click Trust\nThen say Done.")
        #expect(words.steps == ["Type the code", "Click Trust"])
        #expect(words.title == "Please sign in to QuickBooks: Then say Done.")
        // Nothing but a list: there'd be no title.
        #expect(AskedWords("1. One\n2. Two").steps.isEmpty)
        #expect(AskedWords("").title == "")
    }
}
