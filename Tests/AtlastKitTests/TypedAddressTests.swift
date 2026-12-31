import Foundation
import Testing
@testable import AtlastKit

/// What's typed in the address bar or a new tab goes to a site, or to a Google search.
@MainActor @Suite struct TypedAddressTests {
    @Test(arguments: [
        ("shop.com", "https://shop.com"), ("www.shop.co.uk/a?b=c d".replacing(" ", with: "+"), "https://www.shop.co.uk/a?b=c+d"),
        ("Shop.COM", "https://Shop.COM"), ("shop.com.", "https://shop.com."), ("shop.com:8443/x", "https://shop.com:8443/x"), ("shop.com#top", "https://shop.com#top"),
        ("https://anything", "https://anything"), ("http://10.0.0.1/", "http://10.0.0.1/"), ("about:blank", "about:blank"), ("file:///tmp/a.html", "file:///tmp/a.html"),
        ("localhost", "http://localhost"), ("localhost:3000/a", "http://localhost:3000/a"), ("127.0.0.1:8080", "http://127.0.0.1:8080"), ("192.168.1.1", "http://192.168.1.1"),
        ("app.localhost:3000", "http://app.localhost:3000"), ("printer.local", "https://printer.local"), ("nas:5000", "http://nas:5000"), ("intranet/", "https://intranet/"), ("  shop.com ", "https://shop.com"),
        ("münchen.de", "https://xn--mnchen-3ya.de"), ("президент.рф", "https://xn--d1abbgf6aiiy.xn--p1ai"),
    ]) func aSite(typed: String, goes: String) { #expect(Atlast.url(from: typed)?.absoluteString == goes) }

    @Test(arguments: ["shoes", "red shoes", "node.js", "www.google.comshoes", "3.5", "1.2.3", "v2.0", "U.S.", "hello.", "...", "what is shop.com", "yes/no", "ana@shop.com", "site:shop.com",
                      "define: love", "about: love", "3:16", "todo:5", "localhosting", "either.or/not", "999.1.1.1", "a..com", "что.это", "ü"])
    func words(typed: String) throws {
        #expect(!Atlast.isAddress(typed))
        let url = try #require(Atlast.url(from: typed)), parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(url.host() == "www.google.com" && parts.path == "/search")
        #expect(parts.queryItems?.first?.value == typed)
    }

    @Test func plus() { #expect(Atlast.url(from: "c++ books")?.absoluteString == "https://www.google.com/search?q=c%2B%2B%20books") }
    @Test func nothing() { #expect(Atlast.url(from: "  ") == nil) }
}
