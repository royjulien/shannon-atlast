import Foundation
import Testing
@testable import ShannonCore

@Suite("A profile's panel, by hovering") struct HoverPeekTests {
    typealias Peek = HoverPeek<String>

    /// The pointer stays at a place for a while, looked at every 30 ms.
    private func stay(_ peek: inout Peek, _ place: Peek.Place, _ seconds: Double, nearer: Bool = false, may: Bool = true, _ clock: inout Double) {
        let end = clock + seconds
        while clock < end { peek.look(at: place, nearer: nearer, may: may, time: clock); clock += 0.03 }
        clock = end
        peek.look(at: place, nearer: nearer, may: may, time: clock)
    }

    @Test("passing over a picture opens nothing; resting on it does") func opens() {
        var peek = Peek(), t = 0.0
        stay(&peek, .spot("A"), 0.15, &t); stay(&peek, .away, 1, &t)
        #expect(peek.open == nil && peek.isIdle)
        stay(&peek, .spot("A"), 0.21, &t)
        #expect(peek.open == "A" && !peek.isIdle)
    }

    @Test("it stays while the pointer crosses the gap, and on the panel; gone for a moment, it closes") func closes() {
        var peek = Peek(), t = 0.0
        stay(&peek, .spot("A"), 0.3, &t); stay(&peek, .away, 0.2, &t); stay(&peek, .panel, 20, &t)
        #expect(peek.open == "A")
        stay(&peek, .away, 0.25, &t); #expect(peek.open == "A")
        stay(&peek, .away, 0.1, &t); #expect(peek.open == nil && peek.isIdle)
    }

    @Test("another picture on the way to the panel isn't one you point at; resting there is") func switches() {
        var peek = Peek(), t = 0.0
        stay(&peek, .spot("A"), 0.3, &t); stay(&peek, .spot("B"), 0.5, nearer: true, &t)
        #expect(peek.open == "A")
        stay(&peek, .spot("B"), 0.12, &t); #expect(peek.open == "B")
    }

    @Test("with a button down, a drag or another app in front, nothing opens") func mayNot() {
        var peek = Peek(), t = 0.0
        stay(&peek, .spot("A"), 2, may: false, &t); #expect(peek.open == nil)
        stay(&peek, .spot("A"), 0.15, &t); #expect(peek.open == nil)
        stay(&peek, .spot("A"), 0.1, &t); #expect(peek.open == "A")
    }

    @Test("after a click on the picture it opens again only once the pointer has left") func spent() {
        var peek = Peek(), t = 0.0
        stay(&peek, .spot("A"), 0.3, &t); peek.close()
        stay(&peek, .spot("A"), 3, &t); #expect(peek.open == nil)
        stay(&peek, .away, 0.03, &t); stay(&peek, .spot("A"), 0.25, &t); #expect(peek.open == "A")
    }

    @Test("writing in it, it stays; answered, it goes a moment later, or when the pointer leaves it") func held() {
        var peek = Peek(), t = 0.0
        stay(&peek, .spot("A"), 0.3, &t); stay(&peek, .panel, 0.3, &t); peek.hold()
        stay(&peek, .away, 60, &t); stay(&peek, .spot("B"), 5, &t); stay(&peek, .away, 5, &t); #expect(peek.open == "A")
        peek.letGo(time: t); stay(&peek, .away, 1.5, &t); #expect(peek.open == "A")
        stay(&peek, .away, 0.2, &t); #expect(peek.open == nil)
        peek.show("A"); stay(&peek, .panel, 1, &t); peek.letGo(time: t)
        stay(&peek, .panel, 9, &t); #expect(peek.open == "A")
        stay(&peek, .away, 0.35, &t); #expect(peek.open == nil)
    }

    @Test("whatever the pointer does: nothing opens unless it's on that picture, and nothing stays once it's gone") func anything() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<400 {
            var peek = Peek(), t = 0.0
            for _ in 0..<120 {
                let before = peek.open, place: Peek.Place = [.spot("A"), .spot("B"), .panel, .away].randomElement(using: &random)!
                let may = Int.random(in: 0..<4) > 0
                switch Int.random(in: 0..<12) { case 0: peek.hold(); case 1: peek.letGo(time: t); case 2: peek.close(); default: break }
                let was = peek.open, held = peek.held
                for _ in 0..<Int.random(in: 1...15) {
                    t += 0.03
                    peek.look(at: place, nearer: Bool.random(), may: may, time: t)
                    if let open = peek.open, open != was { #expect(place == .spot(open) && may && !held) }
                }
                if held { #expect(peek.open == was && before != nil) }
            }
            if peek.held { peek.letGo(time: t) }
            stay(&peek, .away, 2, &t)
            #expect(peek.isIdle)
        }
    }
}
