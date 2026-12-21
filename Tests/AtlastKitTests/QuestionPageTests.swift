import Testing
import WebKit
@testable import AtlastKit

@MainActor @Suite struct QuestionPageTests {
    private func tab(_ address: String, _ title: String = "") -> BrowserTab {
        let tab = BrowserTab(webView: WKWebView())
        tab.url = URL(string: address)
        tab.title = title
        return tab
    }

    @Test func theQuestionsOwnPageWinsOverTheLastTabClaudeTouched() {
        let artifact = tab("https://claude.ai/artifact/PCYQ3Q", "Google Ads control room")
        let reviews = tab("https://dash.reviews.io/", "REVIEWS.io Dashboard")
        let text = "reviews.io needs a login. Please sign in at dash.reviews.io in the Shannon tab I opened (REVIEWS.io Dashboard), then pick Done."
        #expect(BrowserQuestion.mentioned(in: text, among: [reviews, artifact]).map(\.id) == [reviews.id])
    }

    @Test func severalTasksGetAPageEachInTheOrderAsked() {
        let merchant = tab("https://merchants.google.com/mc/overview", "Merchant Center")
        let reviews = tab("https://dash.reviews.io/", "Dashboard")
        let other = tab("https://www.shopify.com/admin", "Shopify")
        let text = "Two things: sign in to reviews.io, then accept the terms in merchants.google.com."
        #expect(BrowserQuestion.mentioned(in: text, among: [merchant, other, reviews]).map(\.id) == [reviews.id, merchant.id])
    }

    @Test func aSiteNamedOnceIsOnePageEvenWithSeveralTabs() {
        let older = tab("https://ads.google.com/aw/overview")
        let newer = tab("https://ads.google.com/aw/campaigns")
        let found = BrowserQuestion.mentioned(in: "Approve the change in ads.google.com", among: [older, newer])
        #expect(found.map(\.id) == [newer.id])
    }

    @Test func registrableDomains() {
        #expect(BrowserQuestion.registrable("dash.reviews.io") == "reviews.io")
        #expect(BrowserQuestion.registrable("shop.example.co.uk") == "example.co.uk")
        #expect(BrowserQuestion.registrable("github.com") == "github.com")
    }
}
