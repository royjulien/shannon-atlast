import Foundation
import Testing
@testable import PhoneLink

struct SightTests {
    @Test func eachTouchIsDoneOnceHoweverOftenItsSaid() {
        var phone = Sight.Touches(), mac = Sight.Hand()
        _ = (phone.add(.tap(x: 1, y: 2), on: 7), phone.add(.back, on: 7))
        let first = mac.next(of: phone.all, on: 7), second = mac.next(of: phone.all.reversed(), on: 7), third = mac.next(of: phone.all, on: 7)
        #expect(first?.what == .tap(x: 1, y: 2))
        #expect(second?.what == .back)
        #expect(third == nil)
        phone.heard(1)
        #expect(phone.all.map(\.number) == [2])
    }

    @Test func aTouchOnAPageThatsGonePressesNothing() {
        var phone = Sight.Touches(), mac = Sight.Hand()
        _ = phone.add(.tap(x: 1, y: 2), on: 7)
        let gone = mac.next(of: phone.all, on: 8)
        #expect(gone == nil && mac.done == 1)
        _ = phone.add(.reload, on: 8)
        let next = mac.next(of: phone.all, on: 8)
        #expect(next?.what == .reload)
    }

    @Test func theyDontPileUpWhenNobodyAnswers() {
        var phone = Sight.Touches()
        for _ in 0..<Sight.Touches.most { let taken = phone.add(.back, on: 1); #expect(taken) }
        let more = phone.add(.back, on: 1)
        #expect(!more)
    }

    @Test(arguments: ["/Users/ana/shop/a.html", "~/a.html", "notes.md", "http://localhost:3000", "http://127.0.0.1:8080/x", "http://192.168.1.4", "http://10.0.0.2", "http://172.20.1.1", "http://studio.local:5173", "http://[::1]:3000"])
    func whatOnlyTheMacCanShow(_ address: String) { #expect(Sight.isOnMac(address) && Sight.isBetterOnMac(address)) }

    @Test(arguments: ["https://example.com", "http://172.40.1.1", "https://1.1.1.1", "https://local.example.com"])
    func whatThePhoneCanOpen(_ address: String) { #expect(!Sight.isOnMac(address) && !Sight.isBetterOnMac(address)) }

    @Test func claudeIsBetterOnTheMac() {
        #expect(Sight.isBetterOnMac("https://claude.ai/artifact/abc") && !Sight.isOnMac("https://claude.ai/artifact/abc"))
        #expect(!Sight.isBetterOnMac("https://notclaude.ai/x"))
    }

    @Test func aSignInAtTheSameAddress() throws {
        let page = try #require(URL(string: "https://claude.ai/artifact/abc")), door = try #require(URL(string: "https://claude.ai/login"))
        #expect(Sight.isSignIn(page, title: "Sign in – Claude", from: page))
        #expect(!Sight.isSignIn(page, title: "Winter plan", from: page) && !Sight.isSignIn(page, title: "Design a sign in page", from: page))
        #expect(!Sight.isSignIn(door, title: "Sign in – Claude", from: door)) // it's what you opened
    }

    @Test func aSignInInsteadOfThePage() throws {
        let page = try #require(URL(string: "https://shop.example.com/orders"))
        func says(_ s: String) -> Bool { URL(string: s).map { Sight.isSignIn($0, from: page) } ?? false }
        #expect(says("https://accounts.example.com/x") && says("https://shop.example.com/login?next=1"))
        #expect(!says("https://shop.example.com/orders") && !says("https://shop.example.com/orders/2"))
        #expect(!says("https://shop.example.com/loginform-colors"))
    }

    @Test func aPhonesSizeIsKeptWithinReason() {
        #expect(Sight.Wanted(id: UUID(), address: "x", chat: nil, width: 5, height: 90_000).size == (280, 1400))
        #expect(Sight.Wanted(id: UUID(), address: "x", chat: nil, width: 390, height: 700, isWide: true).size.width == 1180)
    }
}
