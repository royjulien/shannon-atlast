import XCTest
@testable import ShannonCore

final class LookGateTests: XCTestCase {
    func testOneLookAtATimeAndNoneForgotten() {
        var gate = LookGate()
        XCTAssertTrue(gate.ask())
        XCTAssertFalse(gate.ask(), "one is out")
        XCTAssertFalse(gate.ask())
        XCTAssertTrue(gate.back(), "asked for again meanwhile: one more, not two")
        XCTAssertFalse(gate.back())
        XCTAssertTrue(gate.ask())
    }

    /// Whatever the order, the last look began after the last time it was asked for.
    func testTheLastLookIsNewerThanTheLastAsk() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            var gate = LookGate(), clock = 0, asked = 0, began: Int?, seen = -1
            func start() { clock += 1; began = clock }
            for _ in 0..<40 {
                clock += 1
                if Bool.random(using: &random) {
                    asked = clock
                    if gate.ask() { XCTAssertNil(began); start() }
                } else if let look = began {
                    seen = look; began = nil
                    if gate.back() { start() }
                }
            }
            while let look = began { seen = look; began = nil; if gate.back() { start() } }
            XCTAssertTrue(asked == 0 || seen > asked)
        }
    }
}
