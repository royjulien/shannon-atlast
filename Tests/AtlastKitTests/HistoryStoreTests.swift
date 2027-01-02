import Foundation
import Testing
@testable import AtlastKit

/// Looking through what you've visited. Nothing is written: the profile is forgotten before it would be.
@MainActor @Suite struct HistoryStoreTests {
    private func filled(_ pages: [(url: String, title: String)], _ look: (HistoryStore, String) -> Void) async {
        let store = HistoryStore(), profile = "test-\(UUID().uuidString)"
        await store.merge(pages.enumerated().map { Visit(url: $1.url, title: $1.title, date: Date(timeIntervalSince1970: 1_000_000 - Double($0))) }, profile: profile)
        look(store, profile)
        store.forget(profile: profile)
    }

    /// The quick look at the bytes finds what looking letter by letter finds, however it's written.
    @Test func searchFindsWhatItSays() async {
        let titles = ["Café menu", "Cafe\u{301} menu", "cafe menu", "CAFE; bar", "cafe\u{37E} bar", "\u{212A}elvin", "kelvin", "It`s", "It\u{1FEF}s", "a\r\nb", "", "Straße", "1 ≠ 2", "1 = 2"]
        await filled(titles.enumerated().map { ("https://x.com/\($0)", $1) }) { store, profile in
            for text in ["cafe", "café", "cafe\u{301}", "CAFE", "; bar", "k", "KELVIN", "t`s", "\n", "\r\n", "strasse", "ß", "=", "x.com/1", "X.COM", "nowhere"] {
                let query = text.lowercased()
                #expect(store.search(text, profile: profile).map(\.title)
                    == titles.enumerated().filter { "https://x.com/\($0)".contains(query) || $1.lowercased().contains(query) }.map(\.element), "\(text)")
            }
        }
    }

    @Test func completesToTheMostVisited() async {
        await filled([("https://www.youtube.com/", ""), ("https://yo.com/", ""), ("https://youtube.com/feed/", ""), ("http://YouTube.com/feed", ""),
                      ("https://youtube.com/watch", ""), ("not an address", "")]) { store, profile in
            #expect(store.topSites(profile: profile, limit: 5) == ["youtube.com", "yo.com"])
            #expect(store.completion(for: "yo", profile: profile) == "youtube.com")
            #expect(store.completion(for: "https://www.yo", profile: profile) == "https://www.youtube.com")
            #expect(store.completion(for: "youtube.com/", profile: profile) == "youtube.com/feed")
            store.record(URL(string: "https://yo.com/a")!, title: "", profile: profile)
            store.record(URL(string: "https://yo.com/b")!, title: "", profile: profile)
            #expect(store.topSites(profile: profile, limit: 5) == ["youtube.com", "yo.com"])
            // As many, and the last one there.
            store.record(URL(string: "https://yo.com/a")!, title: "", profile: profile)
            #expect(store.topSites(profile: profile, limit: 5) == ["yo.com", "youtube.com"])
            #expect(store.completion(for: "yo.com/", profile: profile) == "yo.com/a")
        }
    }
}
