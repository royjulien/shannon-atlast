import Foundation
import Testing
@testable import ShannonCore

@Suite struct StaysBehindTests {
    private let t = Date(timeIntervalSince1970: 1_000_000)

    /// The link and the change of app come in either order.
    @Test func aChatsPageDoesntKeepShannonInFront() {
        var a = StaysBehind()
        #expect(a.cameForward(byHand: false, now: t) == false)
        #expect(a.pageFromChat(now: t + 0.2) == true)
        #expect(a.pageFromChat(now: t + 0.3) == false) // once
        var b = StaysBehind()
        #expect(b.pageFromChat(now: t) == false)
        #expect(b.cameForward(byHand: false, now: t + 0.4) == true)
        // The next page does it again.
        #expect(b.pageFromChat(now: t + 60) == false)
        #expect(b.cameForward(byHand: false, now: t + 60.1) == true)
    }

    @Test func whereYouWentYourselfYouStay() {
        var a = StaysBehind() // in Shannon already
        #expect(a.pageFromChat(now: t) == false)
        #expect(a.cameForward(byHand: false, now: t + 5) == false)
        var b = StaysBehind()
        #expect(b.pageFromChat(now: t) == false)
        #expect(b.cameForward(byHand: true, now: t + 0.3) == false)
        #expect(b.pageFromChat(now: t + 0.5) == false)
        var c = StaysBehind()
        #expect(c.cameForward(byHand: false, now: t) == false)
        c.used()
        #expect(c.pageFromChat(now: t + 0.5) == false)
        var d = StaysBehind()
        #expect(d.cameForward(byHand: false, now: t) == false)
        d.wentBehind()
        #expect(d.pageFromChat(now: t + 0.5) == false)
        // A link of another app's isn't a chat's: nothing says to go back.
        var e = StaysBehind()
        #expect(e.cameForward(byHand: false, now: t) == false)
    }
}
