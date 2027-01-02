import Foundation
import Testing
@testable import AtlastKit

@MainActor @Suite struct AdBlockingTests {
    @Test func theListIsReadLineByLine() {
        let hosts = AdBlocking.hosts(in: "# comment\n\ndoubleclick.net\n  Ads.Example.com \nnot a host\nlocalhost\n")
        #expect(hosts == ["doubleclick.net", "ads.example.com"])
    }

    /// Banks, shops and sign-in pages ask these who you are.
    @Test func whatTellsYouFromAThiefIsNeverBlocked() {
        #expect(AdBlocking.hosts(in: "h.online-metrix.net\nonline-metrix.net\niesnare.com\nfpjs.io\nads.sift.co.uk") == ["ads.sift.co.uk"])
    }

    private func rules(_ enabled: Bool, _ choices: [String: Bool]) throws -> [(does: String, sites: [String]?)] {
        let json = AdBlocking.ruleList(hosts: ["ads.example.com"], enabled: enabled, choices: choices)
        let list = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: [String: Any]]])
        return list.map { ($0["action"]?["type"] as? String ?? "", $0["trigger"]?["if-domain"] as? [String]) }
    }

    @Test func onlyOtherSitesCallsAreBlockedAndWorkSitesAreLeftAlone() throws {
        let json = AdBlocking.ruleList(hosts: ["ads.example.com"], enabled: true, choices: [:])
        #expect(json.contains("third-party") && json.contains("ads\\\\.example"))
        let list = try rules(true, [:])
        #expect(list.map(\.does) == ["block", "ignore-previous-rules"])
        #expect(list[0].sites == nil && list[1].sites?.contains("*shopify.com") == true)
    }

    /// The last rule counts: a site's own choice comes after what goes for every site, and a subdomain's after its site's.
    @Test func yourChoicesComeLast() throws {
        let list = try rules(true, ["live.com": true, "news.com": false, "login.live.com": false])
        #expect(list.map(\.does) == ["block", "ignore-previous-rules", "ignore-previous-rules", "block", "ignore-previous-rules"])
        #expect(list.suffix(3).map(\.sites) == [["*news.com"], ["*live.com"], ["*login.live.com"]])
        #expect(try rules(false, [:]).isEmpty)
        #expect(try rules(false, ["news.com": true]).map(\.sites) == [["*news.com"]])
    }

    /// Its text says whether it's compiled already: another one at each launch, and it's compiled again each time.
    @Test func theSameListIsTheSameText() {
        let hosts = (0..<50).map { "ads\($0).example.com" }
        let texts = (0..<5).map { _ in AdBlocking.ruleList(hosts: hosts, enabled: true, choices: ["a.com": true, "b.com": false, "c.com": true, "x.c.com": false]) }
        #expect(Set(texts).count == 1)
    }

    @Test func aSiteCoversItsSubdomains() {
        #expect(AdBlocking.covers(AdBlocking.neverOn, "ads.google.com"))
        #expect(AdBlocking.covers(AdBlocking.neverOn, "admin.shopify.com"))
        #expect(!AdBlocking.covers(AdBlocking.neverOn, "notgoogle.com"))
        #expect(AdBlocking.site(URL(string: "https://www.weather.com/x")) == "weather.com")
    }

    /// On for one site while it's off for another, whatever goes for every site.
    @Test func eachSiteHasItsOwnShield() {
        func blocks(_ site: String, _ enabled: Bool, _ choices: [String: Bool] = [:]) -> Bool { AdBlocking.blocks(on: site, enabled: enabled, choices: choices) }
        #expect(blocks("weather.com", true) && !blocks("weather.com", false) && !blocks("login.live.com", true))
        let choices = ["weather.com": false, "maps.weather.com": true, "live.com": true]
        #expect(!blocks("weather.com", true, choices) && !blocks("m.weather.com", true, choices) && blocks("maps.weather.com", true, choices))
        #expect(blocks("login.live.com", false, choices) && !blocks("news.com", false, choices) && !blocks("notweather.com", false, choices))
    }

    @Test func aChoiceIsKeptOnlyWhileItChangesSomething() {
        var choices = AdBlocking.choosing(false, for: "weather.com", in: [:], enabled: true)
        #expect(choices == ["weather.com": false])
        choices = AdBlocking.choosing(true, for: "m.weather.com", in: choices, enabled: true)
        #expect(choices == ["weather.com": false, "m.weather.com": true])
        choices = AdBlocking.choosing(true, for: "weather.com", in: choices, enabled: true)
        #expect(choices["weather.com"] == nil && AdBlocking.blocks(on: "weather.com", enabled: true, choices: choices))
        // In a private tab: only what's different there.
        #expect(AdBlocking.choosing(true, for: "a.com", in: [:], over: ["a.com": false], enabled: true) == ["a.com": true])
        #expect(AdBlocking.choosing(false, for: "a.com", in: ["a.com": true], over: ["a.com": false], enabled: true) == [:])
    }
}
