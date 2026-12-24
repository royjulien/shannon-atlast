import Foundation
import Testing
@testable import AtlastKit

@MainActor @Suite struct AdBlockingTests {
    @Test func theListIsReadLineByLine() {
        let hosts = AdBlocking.hosts(in: "# comment\n\ndoubleclick.net\n  Ads.Example.com \nnot a host\nlocalhost\n")
        #expect(hosts == ["doubleclick.net", "ads.example.com"])
    }

    @Test func onlyOtherSitesCallsAreBlockedAndWorkSitesAreLeftAlone() throws {
        let json = AdBlocking.ruleList(hosts: ["ads.example.com"], leftAlone: ["shopify.com"])
        let rules = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: [String: Any]]])
        #expect(rules.count == 2)
        #expect(rules[0]["trigger"]?["load-type"] as? [String] == ["third-party"])
        #expect((rules[0]["trigger"]?["url-filter"] as? String)?.contains("ads\\.example\\.com") == true)
        #expect(rules[1]["action"]?["type"] as? String == "ignore-previous-rules")
        #expect(rules[1]["trigger"]?["if-domain"] as? [String] == ["*shopify.com"])
    }

    /// Its text says whether it's compiled already: another one at each launch, and it's compiled again each time.
    @Test func theSameListIsTheSameText() {
        let hosts = (0..<50).map { "ads\($0).example.com" }
        let texts = (0..<5).map { _ in AdBlocking.ruleList(hosts: hosts, leftAlone: AdBlocking.neverOn) }
        #expect(Set(texts).count == 1)
    }

    @Test func aSiteCoversItsSubdomains() {
        #expect(AdBlocking.covers(AdBlocking.neverOn, "ads.google.com"))
        #expect(AdBlocking.covers(AdBlocking.neverOn, "admin.shopify.com"))
        #expect(!AdBlocking.covers(AdBlocking.neverOn, "notgoogle.com"))
        #expect(AdBlocking.site(URL(string: "https://www.weather.com/x")) == "weather.com")
    }

    @Test func theShieldTurnsWhatCoversTheSite() {
        #expect(AdBlocking.toChange(for: "weather.com", allowed: []) == ["weather.com"])
        #expect(AdBlocking.toChange(for: "weather.com", allowed: ["weather.com", "news.com"]) == ["weather.com"])
        // Let through as weather.com, blocked again from one of its pages.
        #expect(AdBlocking.toChange(for: "m.weather.com", allowed: ["weather.com"]) == ["weather.com"])
    }
}
