import Testing
@testable import ShannonCore

@Suite struct LookGateTests {
    @Test func oneLookAtATimeAndNoneForgotten() {
        var gate = LookGate()
        // One is out, asked for twice more meanwhile: one more look, not two.
        let said = [gate.ask(), gate.ask(), gate.ask(), gate.back(), gate.back(), gate.ask()]
        #expect(said == [true, false, false, true, false, true])
    }

    /// Whatever the order, the last look began after the last time it was asked for.
    @Test func theLastLookIsNewerThanTheLastAsk() {
        for _ in 0..<500 {
            var gate = LookGate(), clock = 0, asked = 0, began: Int?, seen = -1
            func start() { clock += 1; began = clock }
            func back() {
                seen = began!; began = nil
                if gate.back() { start() }
            }
            for _ in 0..<40 {
                clock += 1
                if Bool.random() {
                    asked = clock
                    if gate.ask() { #expect(began == nil); start() }
                } else if began != nil { back() }
            }
            while began != nil { back() }
            #expect(asked == 0 || seen > asked)
        }
    }
}
