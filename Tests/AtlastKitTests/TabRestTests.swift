import Foundation
import Testing
@testable import AtlastKit

struct TabRestTests {
    private let now = Date(timeIntervalSince1970: 10_000)
    private func rest(over: Bool = false, calling: Double? = nil, used: Double, loading: Bool = false, asked: Bool = false) -> TabRest {
        TabRest.of(over: over, calling: calling.map { now.addingTimeInterval(-$0) }, used: now.addingTimeInterval(-used), loading: loading, asked: asked, now: now, unusedFor: 180)
    }

    @Test func onlyTheTabsInUseRunAtFullSpeed() {
        #expect(rest(used: 20) == .awake)
        #expect(rest(used: 400) == .slowed)
        #expect(rest(calling: 5, used: 400) == .slowed)
    }

    @Test func aLongStepKeepsItsTab() { #expect(rest(calling: 600, used: 590) == .awake) }
    @Test func aPageStillLoadingIsLeftAlone() { #expect(rest(used: 400, loading: true) == .awake) }
    @Test func soIsOneYouMayBeAboutToActIn() { #expect(rest(used: 400, asked: true) == .awake) }
    @Test func allRestOnceItsAIIsDone() { #expect(rest(over: true, used: 5) == .suspended) }
}
