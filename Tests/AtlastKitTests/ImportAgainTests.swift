import Foundation
import Testing
@testable import AtlastKit

/// Bringing a Chrome profile over a second time adds what's new and leaves what's here.
@Suite struct ImportAgainTests {
    private func page(_ name: String) -> Bookmark { Bookmark(title: name, url: "https://\(name).com/") }
    private func outline(_ list: [Bookmark]) -> [String] {
        list.flatMap { item in item.url != nil ? [item.title] : outline(item.children ?? []).map { item.title + "/" + $0 } }
    }

    @Test func theFirstTimeEverythingComesAsItIs() {
        let chrome = [Bookmark(title: "Bar", children: [page("a"), page("a")]), Bookmark(title: "Empty", children: [])]
        #expect(Bookmark.merging(chrome, into: []) == chrome)
    }

    @Test func bookmarksKeptHereStay() {
        let here = [Bookmark(title: "Bar", children: [page("a"), Bookmark(title: "Work", children: [page("mine")])]), page("starred")]
        let chrome = [Bookmark(title: "Bar", children: [page("a"), page("b"), Bookmark(title: "Work", children: [page("c")]), page("starred")]),
                      Bookmark(title: "Other", children: [page("d")])]
        let merged = Bookmark.merging(chrome, into: here)
        #expect(outline(merged) == ["Bar/a", "Bar/Work/mine", "Bar/Work/c", "Bar/b", "starred", "Other/d"])
        // A third time changes nothing.
        #expect(Bookmark.merging(chrome, into: merged) == merged)
        #expect(merged[0].id == here[0].id)
    }

    @Test func cardsKeptHereStay() {
        func card(_ number: String, _ year: Int) -> SavedCard { SavedCard(name: "Ana", number: number, month: 1, year: year, nickname: "", lastUsed: nil) }
        let merged = CardVault.merge([card("4111111111111111", 2030), card("5555555555554444", 2028)], into: [card("4111 1111 1111 1111", 2026), card("340000000000009", 2027)])
        #expect(merged.map(\.year) == [2030, 2028, 2027])
    }
}
