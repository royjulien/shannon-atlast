import Foundation
import Testing
@testable import AtlastKit

@Suite struct CardEntryTests {
    @Test func aNumberIsSpacedAsOnTheCard() {
        #expect(CardEntry.spaced("4242424242424242") == "4242 4242 4242 4242")
        #expect(CardEntry.spaced("4242 42") == "4242 42")
        #expect(CardEntry.spaced("378282246310005") == "3782 822463 10005")
        #expect(CardEntry.spaced("42-42x4") == "4242 4")
    }

    @Test func aDateGetsItsSlash() {
        #expect(CardEntry.date("0", was: "") == "0")
        #expect(CardEntry.date("08", was: "0") == "08/")
        #expect(CardEntry.date("08", was: "08/") == "0") // deleting the slash takes the digit before it
        #expect(CardEntry.date("8", was: "") == "08/")
        #expect(CardEntry.date("0829", was: "082") == "08/29")
    }

    @Test func aCardThatRanOutIsNotOne() throws {
        let now = try #require(DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 23).date)
        #expect(CardEntry.month("12/26", now: now)?.year == 2026)
        #expect(CardEntry.month("11/26", now: now) == nil)
        #expect(CardEntry.month("13/29", now: now) == nil)
        #expect(CardEntry.month("08/", now: now) == nil)
    }

    @Test("a card typed on a page, its fields in one place or in frames of their own") func aCardTypedOnAPage() throws {
        let now = try #require(DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 23).date)
        var card = TypedCard()
        card.take(["number": "4242 4242 4242 4242"])
        #expect(card.isWhole) // a page that asks for no code
        card.take(["coded": false])
        #expect(!card.isWhole)
        card.take(["exp": "08 / 29", "coded": true])
        card.take(["given-name": "Ana", "family-name": "Costa"])
        card.take(["number": "4242 4242 4242 4242", "coded": false]) // another box, with an empty field for the code
        #expect(card.isWhole && card.name == "Ana Costa")
        #expect(card.date(now: now).map { [$0.month, $0.year] } == [8, 2029])
        // The page hides the number once you've left it, then empties its fields.
        card.take(["number": "•••• •••• •••• 4242"])
        card.take(["number": "ending in 4242"])
        card.take(["number": "", "exp": " "])
        #expect(card.number == "4242424242424242" && card.ends == "08 / 29")
        // A digit changed: not that card any more.
        card.take(["number": "4242 4242 4242 4241"])
        #expect(!card.isWhole)
    }

    @Test("the date as pages write it", arguments: [
        ("08/29", "", "", 8, 2029), ("8 / 2029", "", "", 8, 2029), ("0829", "", "", 8, 2029), ("082029", "", "", 8, 2029), ("2029-08", "", "", 8, 2029),
        ("", "08", "2029", 8, 2029), ("", "8", "29", 8, 2029), ("", "08 - August", "2029", 8, 2029), ("", "Août", "2029", 8, 2029),
        ("", "juin", "29", 6, 2029), ("", "Juil", "29", 7, 2029), ("", "December", "2026", 12, 2026),
    ]) func aDateIsRead(ends: String, month: String, year: String, m: Int, y: Int) throws {
        let now = try #require(DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 23).date)
        let date = TypedCard(ends: ends, month: month, year: year).date(now: now)
        #expect(date?.month == m && date?.year == y)
    }

    @Test func aDateThatIsNotOneIsAskedFor() throws {
        let now = try #require(DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 23).date)
        for typed in [TypedCard(), TypedCard(ends: "11/26"), TypedCard(ends: "13/29"), TypedCard(ends: "MM / YY"), TypedCard(month: "Month", year: "Year"), TypedCard(month: "08")] {
            #expect(typed.date(now: now) == nil)
        }
    }

    @Test func aNumberIsChecked() {
        #expect(CardEntry.valid("4242424242424242") && CardEntry.valid("378282246310005"))
        #expect(!CardEntry.valid("4242424242424241") && !CardEntry.valid("4242"))
        #expect(CardEntry.card(number: "4242 4242 4242 4242", expires: "08/99", name: " Ana Costa ", nickname: "")?.name == "Ana Costa")
        #expect(CardEntry.card(number: "4242 4242 4242 4241", expires: "08/99", name: "Ana", nickname: "") == nil)
    }
}
