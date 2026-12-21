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

    @Test func aSiteCoversItsSubdomains() {
        #expect(AdBlocking.covers(AdBlocking.neverOn, "ads.google.com"))
        #expect(AdBlocking.covers(AdBlocking.neverOn, "admin.shopify.com"))
        #expect(!AdBlocking.covers(AdBlocking.neverOn, "notgoogle.com"))
        #expect(AdBlocking.site(URL(string: "https://www.weather.com/x")) == "weather.com")
    }
}
