import Foundation
import Testing
@testable import AtlastKit

@Suite struct TabDraggingTests {
    // MARK: Along a row

    /// Where tabs one wide, none apart, are drawn meanwhile, and how many more the row has room for.
    private let ones = [CGFloat](repeating: 1, count: 7)
    private func place(_ index: Int, _ shift: TabShift) -> Int { index + Int(shift.offset(index, ones, gap: 0, held: 1)) }
    private func extra(_ shift: TabShift) -> Int { Int(shift.extraWidth(ones, gap: 0, held: 1)) }

    @Test func aRowMakesRoomWhereTheTabWouldLand() {
        // Six tabs, the second in hand, over the place after the fourth: 3 and 4 move back one, 5 and 6 stay.
        let shift = TabShift(from: 1, to: 3)
        #expect([0, 2, 3, 4, 5].map { place($0, shift) } == [0, 1, 2, 4, 5])
        #expect(extra(shift) == 0)
    }

    @Test func aRowClosesUpBehindATabThatsOutAndOpensForOneFromElsewhere() {
        let out = TabShift(from: 1, to: nil)
        #expect([0, 2, 3].map { place($0, out) } == [0, 1, 2])
        #expect(extra(out) == -1)
        let visitor = TabShift(from: nil, to: 1)
        #expect([0, 1, 2].map { place($0, visitor) } == [0, 2, 3])
        #expect(extra(visitor) == 1)
        #expect([0, 1, 2].map { place($0, TabShift()) } == [0, 1, 2])
    }

    @Test func everyPlaceIsTakenOnceWhereverTheTabIsHeld() {
        for count in 1...7 { for from in 0..<count { for to in 0..<count {
            let shift = TabShift(from: from, to: to)
            let slots = (0..<count).filter { $0 != from }.map { place($0, shift) } + [to]
            #expect(slots.sorted() == Array(0..<count))
        } } }
    }

    @Test func aHeldTabTakesTheNearestPlace() {
        // Tabs of 100, one of them narrow, 4 apart.
        let row = TabRowPlace(frame: CGRect(x: 80, y: 6, width: 600, height: 32), ids: ["a", "b", "c", "d"], widths: [100, 60, 100, 100], gap: 4, visitor: 90)
        #expect(row.origin(0, of: "a") == CGPoint(x: 80, y: 6))
        #expect(row.origin(2, of: "a") == CGPoint(x: 80 + 60 + 4 + 100 + 4, y: 6)) // after b and c, counted without it
        #expect(row.origin(9, of: "z") == CGPoint(x: 80 + 360 + 16, y: 6))
        #expect(row.size(of: "b") == CGSize(width: 60, height: 32) && row.size(of: "z").width == 90)
        #expect(row.index(at: 80 + 50, of: "a") == 0)
        #expect(row.index(at: 80 + 50 + 31, of: "a") == 0) // less than half of b past its own place
        #expect(row.index(at: 80 + 50 + 33, of: "a") == 1)
        #expect(row.index(at: -500, of: "c") == 0)
        #expect(row.index(at: 5000, of: "c") == 3)
        #expect(row.index(at: 5000, of: "z") == 4)
        // What a press is on: a tab, or the gap between two.
        #expect(row.item(at: CGPoint(x: 190, y: 20))?.id == "b" && row.item(at: CGPoint(x: 190, y: 20))?.frame == CGRect(x: 184, y: 6, width: 60, height: 32))
        #expect(row.item(at: CGPoint(x: 182, y: 20)) == nil && row.item(at: CGPoint(x: 190, y: 40)) == nil && row.item(at: CGPoint(x: 460, y: 20)) == nil)
        // Put where a place is, it's that place.
        for id in ["a", "b", "c", "d", "z"] {
            for place in 0...(id == "z" ? 4 : 3) {
                #expect(row.index(at: row.origin(place, of: id).x + row.size(of: id).width / 2, of: id) == place)
            }
        }
    }

    @Test func aHeldGroupIsCountedWithoutItsTabsAndStaysOutOfOtherGroups() {
        // A label of 60 with two tabs of its own, then a tab, then another open group's label and two tabs.
        let row = TabRowPlace(frame: CGRect(x: 0, y: 0, width: 700, height: 32), ids: ["g-1", "a", "b", "c", "g-2", "d", "e"],
                              widths: [60, 100, 100, 100, 60, 100, 100], gap: 0, visitor: 60).without(["a", "b"])
        #expect(row.ids == ["g-1", "c", "g-2", "d", "e"])
        // Between the others (c, g-2, d, e): not after g-2 or after d.
        #expect((0...4).map { row.index(at: row.origin($0, of: "g-1").x + 30, of: "g-1", closed: [2, 3]) } == [0, 1, 1, 4, 4])
        #expect(row.index(at: 100 + 60 + 100 + 30, of: "g-1") == 3)
    }

    // MARK: How wide

    private func want(_ least: CGFloat, _ most: CGFloat) -> TabWidths.Want { .init(least: least, most: most) }

    @Test func tabsShareTheRoomBetweenTheirLeastAndMost() {
        #expect(TabWidths.fit([want(60, 200), want(60, 200)], gap: 4, in: 1000) == [200, 200])
        #expect(TabWidths.fit([want(60, 200), want(60, 200)], gap: 4, in: 304) == [150, 150])
        // One that stops at its most leaves the rest to the others.
        #expect(TabWidths.fit([want(60, 80), want(60, 200)], gap: 4, in: 264) == [80, 180])
        // Past everyone's least, the row is wider than its room, and scrolls.
        #expect(TabWidths.fit([want(60, 200), want(90, 200)], gap: 4, in: 40) == [60, 90])
        #expect(TabWidths.fit([], gap: 4, in: 40) == [])
        for room in stride(from: CGFloat(250), through: 900, by: 37) {
            let widths = TabWidths.fit([want(40, 40), want(60, 220), want(60, 220), want(60, 120)], gap: 4, in: room)
            #expect(widths.reduce(0, +) + 12 <= room + 0.001)
            #expect(widths[0] == 40 && widths[1] == widths[2])
        }
    }

    @Test func aRowStaysAsWideWhileATabMovesInIt() {
        let wants = [want(60, 200), want(60, 120), want(60, 200)], ids = ["a", "b", "c"]
        func row(_ shift: TabShift) -> TabRowLayout { TabRowLayout(ids: ids, wants: wants, visitor: want(60, 200), gap: 4, shift: shift, in: 400) }
        let still = row(TabShift())
        for to in 0...2 {
            let moved = row(TabShift(from: 0, to: to))
            #expect(moved.widths == still.widths && moved.width == still.width && moved.held == still.widths[0])
        }
        // Moved to the end, the others close up behind it by its own width.
        let last = row(TabShift(from: 0, to: 2))
        #expect(last.offset(1) == -(still.widths[0] + 4) && last.offset(2) == -(still.widths[0] + 4))
        // Out of the row, the others take its room; from another window, one more shares it.
        let out = row(TabShift(from: 0, to: nil))
        #expect(out.widths[2] == 200 && out.width == 200 + 120 + 4)
        let visited = row(TabShift(from: nil, to: 1))
        #expect(visited.widths.count == 3 && visited.held > 0 && visited.width <= 400)
        #expect(visited.offset(0) == 0 && visited.offset(1) == visited.held + 4)
    }

    // MARK: Between windows

    private let screen = CGRect(x: 0, y: 0, width: 1728, height: 1083)
    /// Two windows of a profile, the second lower right, over a corner of the first.
    private let places = [
        TabBand.Place(id: "a", window: CGRect(x: 0, y: 400, width: 1000, height: 600), band: CGRect(x: 0, y: 958, width: 1000, height: 42)),
        TabBand.Place(id: "b", window: CGRect(x: 600, y: 200, width: 1000, height: 600), band: CGRect(x: 600, y: 758, width: 1000, height: 42)),
    ]

    @Test func aTabComesOutOverItsOwnWindowsPage() {
        // Windows can fill the screen: there's nowhere else to pull it to.
        #expect(TabBand.at(CGPoint(x: 300, y: 980), places: places, top: "a", over: "a") == "a")
        #expect(TabBand.at(CGPoint(x: 300, y: 950), places: places, top: "a", over: "a") == "a") // a little off
        #expect(TabBand.at(CGPoint(x: 300, y: 900), places: places, top: "a", over: "a") == nil)
        #expect(TabBand.at(CGPoint(x: 300, y: 950), places: places, top: "a", over: nil) == nil) // out, it takes the row itself
        #expect(TabBand.at(CGPoint(x: 300, y: 1010), places: places, top: nil, over: "a") == "a") // past the top edge
        #expect(TabBand.at(CGPoint(x: 300, y: 1050), places: places, top: nil, over: "a") == nil)
    }

    @Test func aTabGoesToTheRowOfTheWindowUnderThePointer() {
        #expect(TabBand.at(CGPoint(x: 1200, y: 780), places: places, top: "b", over: "a") == "b")
        #expect(TabBand.at(CGPoint(x: 800, y: 780), places: places, top: "b", over: nil) == "b")
        #expect(TabBand.at(CGPoint(x: 800, y: 780), places: places, top: "a", over: nil) == nil) // under the first one: not seen
        #expect(TabBand.at(CGPoint(x: 800, y: 780), places: places, top: nil, over: nil) == nil) // another app's window over it
        #expect(TabBand.at(CGPoint(x: 1200, y: 780), places: [places[0]], top: "b", over: nil) == nil) // another profile's
        #expect(TabBand.at(CGPoint(x: 800, y: 750), places: places, top: "a", over: "b") == nil) // just off a row, on a window over it
    }

    @Test func theNewWindowIsAllOnTheScreenWithTheTabUnderThePointer() {
        let size = CGSize(width: 900, height: 600), grab = CGPoint(x: 120, y: 20)
        #expect(TabBand.window(at: CGPoint(x: 500, y: 900), grab: grab, from: size, screen: screen) == CGRect(x: 380, y: 320, width: 900, height: 600))
        for point in [CGPoint(x: 0, y: 0), CGPoint(x: 1727, y: 1082), CGPoint(x: 1727, y: 0), CGPoint(x: 0, y: 1082)] {
            #expect(screen.contains(TabBand.window(at: point, grab: grab, from: size, screen: screen)))
        }
        // Held far right on a wide row, still inside the smaller window it gets.
        let far = TabBand.window(at: CGPoint(x: 1500, y: 600), grab: CGPoint(x: 1600, y: 20), from: screen.size, screen: screen)
        #expect(screen.contains(far) && far.contains(CGPoint(x: 1500, y: 600)))
    }

    @Test func aWindowThatFillsTheScreenGivesASmallerOne() {
        let made = TabBand.window(at: CGPoint(x: 800, y: 700), grab: CGPoint(x: 200, y: 20), from: screen.size, screen: screen)
        #expect(made.size == CGSize(width: 1296, height: 866))
        #expect(!TabBand.fills(made.size, screen))
        #expect(TabBand.window(at: CGPoint(x: 800, y: 700), grab: .zero, from: CGSize(width: 3000, height: 2000), screen: screen).size == made.size)
    }
}

@Suite @MainActor struct FilesToKeepTests {
    private func sent(_ header: String?) -> Bool {
        let url = URL(string: "https://shop.example/orders.csv")!
        return TabDelegate.isAttachment(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                        headerFields: header.map { ["content-disposition": $0] })!)
    }

    @Test func aFileTheSiteSendsToKeepIsDownloaded() {
        #expect(sent("attachment; filename=\"orders.csv\""))
        #expect(sent(" Attachment"))
        #expect(!sent("inline; filename=\"attachment.pdf\""))
        #expect(!sent(nil))
    }
}
