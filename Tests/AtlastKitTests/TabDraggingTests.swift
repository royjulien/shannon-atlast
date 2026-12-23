import Foundation
import Testing
@testable import AtlastKit

@Suite struct TabDraggingTests {
    // MARK: Along a row

    @Test func aRowMakesRoomWhereTheTabWouldLand() {
        // Six tabs, the second in hand, over the place after the fourth: 3 and 4 move back one, 5 and 6 stay.
        let shift = TabShift(from: 1, to: 3)
        #expect([0, 2, 3, 4, 5].map(shift.slot) == [0, 1, 2, 4, 5])
        #expect(shift.extra == 0)
    }

    @Test func aRowClosesUpBehindATabThatsOutAndOpensForOneFromElsewhere() {
        let out = TabShift(from: 1, to: nil)
        #expect([0, 2, 3].map(out.slot) == [0, 1, 2])
        #expect(out.extra == -1)
        let visitor = TabShift(from: nil, to: 1)
        #expect([0, 1, 2].map(visitor.slot) == [0, 2, 3])
        #expect(visitor.extra == 1)
        #expect([0, 1, 2].map(TabShift().slot) == [0, 1, 2])
    }

    @Test func everyPlaceIsTakenOnceWhereverTheTabIsHeld() {
        for count in 1...7 { for from in 0..<count { for to in 0..<count {
            let shift = TabShift(from: from, to: to)
            let slots = (0..<count).filter { $0 != from }.map(shift.slot) + [to]
            #expect(slots.sorted() == Array(0..<count))
        } } }
    }

    @Test func aHeldTabTakesThePlaceItsMiddleIsOver() {
        let row = TabRowPlace(frame: CGRect(x: 80, y: 6, width: 600, height: 36), pitch: 100, size: CGSize(width: 100, height: 36))
        #expect(row.index(at: 81, others: 5) == 0)
        #expect(row.index(at: 179, others: 5) == 0)
        #expect(row.index(at: 181, others: 5) == 1)
        #expect(row.index(at: -500, others: 5) == 0)
        #expect(row.index(at: 5000, others: 5) == 5)
        #expect(row.index(at: 5000, others: 0) == 0)
        #expect(row.origin(2) == CGPoint(x: 280, y: 6))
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
