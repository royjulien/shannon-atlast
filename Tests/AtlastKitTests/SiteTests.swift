import Foundation
import Testing
@testable import AtlastKit

/// Which addresses are one place with one account.
@Suite struct SiteTests {
    @Test(arguments: [("accounts.google.com", "google.com"), ("www.google.com", "google.com"), ("google.com", "google.com"),
                      ("Shop.Example.co.uk", "example.co.uk"), ("dash.reviews.io", "reviews.io"),
                      // A short name before a short ending is a site, not an ending.
                      ("app.fly.io", "fly.io"), ("login.x.ai", "x.ai")])
    func partsOfASiteAreOne(host: String, site: String) { #expect(host.site == site) }

    @Test(arguments: ["alice.github.io", "alice.vercel.app", "shop.myshopify.com", "alice.pages.dev", "alice.netlify.app"])
    func onlyTheEndingIsShared(host: String) {
        #expect(host.site == host)
        #expect("www.\(host)".site == host)
        #expect(host.replacing("alice", with: "bob").replacing("shop.", with: "other.").site != host.site)
    }

    @Test(arguments: ["192.168.0.1", "10.0.0.1", "127.0.0.1", "::1", "localhost", "github.io", "com", ""])
    func theseAreWhole(host: String) { #expect(host.site == host) }

    @Test func theWaysToWriteAnAddress() {
        #expect("[::1]".site == "::1") // as a page says it
        #expect("google.com.".site == "google.com")
        #expect("a.nas.local".site == "nas.local") // an ending nobody knows
    }

    @Test func aPasswordIsOfferedOnItsOwnSite() {
        let logins = ["https://alice.github.io/", "https://bob.github.io/", "http://192.168.0.1/", "http://10.0.0.1:8080/",
                      "https://accounts.google.com/", "https://google.com/"].map { SavedLogin(site: $0, username: "me", lastUsed: nil) }
        func offered(on host: String) -> [String] { logins.on(host.site).map(\.host) }
        #expect(offered(on: "bob.github.io") == ["bob.github.io"])
        #expect(offered(on: "carol.github.io").isEmpty)
        #expect(offered(on: "10.0.0.1") == ["10.0.0.1"])
        #expect(offered(on: "172.16.0.1").isEmpty)
        #expect(Set(offered(on: "mail.google.com")) == ["accounts.google.com", "google.com"])
    }
}
