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

    @Test func aNumberIsChecked() {
        #expect(CardEntry.valid("4242424242424242") && CardEntry.valid("378282246310005"))
        #expect(!CardEntry.valid("4242424242424241") && !CardEntry.valid("4242"))
        #expect(CardEntry.card(number: "4242 4242 4242 4242", expires: "08/99", name: " Ana Costa ", nickname: "")?.name == "Ana Costa")
        #expect(CardEntry.card(number: "4242 4242 4242 4241", expires: "08/99", name: "Ana", nickname: "") == nil)
    }
}
