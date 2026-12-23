import Foundation
import Testing
@testable import ShannonCore

@Suite struct StackPeekTests {
    @Test func usuallyATwentiethShowsOfTheCardUnderneath() {
        let wide = StackPeek.points(chat: StackPeek.usual, page: StackPeek.usual, total: 1200)
        #expect(wide.chat == 60 && wide.page == 60)
        // A small window still shows enough to go to.
        let small = StackPeek.points(chat: StackPeek.usual, page: StackPeek.usual, total: 500)
        #expect(small.chat == StackPeek.least && small.page == StackPeek.least)
    }

    @Test func draggingACardsEdgeChangesOnlyThatCard() {
        // The chat on top, its right edge dragged to 700: 500 of the page shows, and the page keeps its width.
        var s = StackPeek.dragged(to: 700, pageOnTop: false, chat: 0.05, page: 0.05, total: 1200)
        #expect(StackPeek.points(chat: s.chat, page: s.page, total: 1200) == (60, 500))
        // The page on top, its left edge dragged to 300: 300 of the chat shows, and the chat keeps its 700.
        s = StackPeek.dragged(to: 300, pageOnTop: true, chat: s.chat, page: s.page, total: 1200)
        #expect(StackPeek.points(chat: s.chat, page: s.page, total: 1200) == (300, 500))
    }

    @Test func cardsNeverGetTooSmallNorLeaveAGap() {
        for total in stride(from: CGFloat(560), through: 2600, by: 85) {
            for x in stride(from: CGFloat(-200), through: total + 200, by: 60) {
                for (a, b) in [(0.05, 0.05), (0.4, 0.05), (0.05, 0.6), (0.7, 0.7)] {
                    for pageOnTop in [true, false] {
                        let s = StackPeek.dragged(to: x, pageOnTop: pageOnTop, chat: a, page: b, total: total)
                        let p = StackPeek.points(chat: s.chat, page: s.page, total: total)
                        #expect(p.chat >= StackPeek.least && p.page >= StackPeek.least)
                        #expect(total - p.page >= min(340, total - StackPeek.least)) // the chat's width
                        #expect(p.chat + p.page < total) // the cards overlap
                    }
                }
            }
        }
    }
}
