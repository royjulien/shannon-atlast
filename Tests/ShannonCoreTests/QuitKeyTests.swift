import Foundation
import Testing
@testable import ShannonCore

@Suite struct QuitKeyTests {
    @Test func holdingItQuitsOnceTheKeyIsUp() {
        var key = QuitKey()
        #expect(key.pressed(at: 0, repeating: false) == .explain)
        #expect(key.pressed(at: 0.5, repeating: true) == .nothing)
        #expect(key.looked(at: 1.4, isDown: true) == .nothing)
        #expect(key.progress(at: 0.75) == 0.5)
        #expect(key.looked(at: 1.5, isDown: true) == .quit)
        #expect(key.pressed(at: 1.6, repeating: true) == .nothing)
        #expect(key.looked(at: 1.7, isDown: true) == .nothing)
        #expect(key.looked(at: 1.8, isDown: false) == .released)
        #expect(key.phase == .idle)
    }

    @Test func pressedOnceItOnlySaysSo() {
        var key = QuitKey()
        #expect(key.pressed(at: 0, repeating: false) == .explain)
        #expect(key.looked(at: 0.1, isDown: false) == .nothing)
        #expect(key.progress(at: 0.1) == 0)
        #expect(key.looked(at: 1.6, isDown: false) == .nothing)
        #expect(key.looked(at: 1.7, isDown: false) == .forget)
        // Later is a first press again.
        #expect(key.pressed(at: 5, repeating: false) == .explain)
    }

    @Test func pressedTwiceItQuits() {
        var key = QuitKey()
        _ = key.pressed(at: 0, repeating: false)
        _ = key.looked(at: 0.1, isDown: false)
        #expect(key.pressed(at: 1.5, repeating: false) == .quit)
        #expect(key.looked(at: 1.6, isDown: false) == .released)
        // Too quick for anyone to have seen it up in between.
        #expect(key.pressed(at: 9, repeating: false) == .explain)
        #expect(key.pressed(at: 9.02, repeating: false) == .quit)
    }

    @Test func aKeyHeldSinceAnotherAppNeverStartsIt() {
        var key = QuitKey()
        #expect(key.pressed(at: 0, repeating: true) == .nothing)
        #expect(key.looked(at: 9, isDown: true) == .nothing)
        #expect(key.phase == .idle)
    }

    @Test func goingToAnotherAppForgetsIt() {
        var key = QuitKey()
        _ = key.pressed(at: 0, repeating: false)
        #expect(key.forget() == .forget)
        #expect(key.looked(at: 3, isDown: true) == .nothing)
        #expect(key.forget() == .nothing)
        // But not once it's settled: it has yet to see the key up.
        _ = key.pressed(at: 4, repeating: false)
        _ = key.pressed(at: 4.1, repeating: false)
        #expect(key.forget() == .nothing)
        #expect(key.looked(at: 4.2, isDown: false) == .released)
    }

    /// Every way five things can follow each other, a quarter of a second or two seconds apart.
    @Test func noOrderOfEventsQuitsByMistake() {
        enum Event: CaseIterable { case press, repeated, down, up, leave }
        struct Told { var pressed = false, heldSince: TimeInterval?, upAt: TimeInterval?, quit = false, shown = false }
        var paths = 0

        func go(_ key: QuitKey, _ told: Told, _ now: TimeInterval, _ left: Int) {
            guard left > 0 else { paths += 1; return }
            for event in Event.allCases {
                for wait in [0.25, 2] {
                    var key = key, told = told
                    let at = now + wait, before = key.phase
                    let step: QuitKey.Step
                    switch event {
                    case .press: step = key.pressed(at: at, repeating: false)
                    case .repeated: step = key.pressed(at: at, repeating: true)
                    case .down: step = key.looked(at: at, isDown: true)
                    case .up: step = key.looked(at: at, isDown: false)
                    case .leave: step = key.forget()
                    }
                    switch step {
                    case .quit:
                        let held = event == .down && told.heldSince.map { at - $0 >= QuitKey.hold } == true
                        let twice = event == .press && told.pressed && (told.upAt.map { at - $0 <= QuitKey.again } ?? true)
                        #expect(held || twice)
                        #expect(told.shown, "it quit before it said what it takes")
                        #expect(!told.quit, "it quit twice")
                        told.quit = true
                    case .released:
                        #expect(event == .up && told.quit, "it left with the key down, or without being asked")
                        told = Told()
                    case .explain:
                        #expect(event == .press)
                        told = Told(pressed: true, heldSince: at, shown: true)
                    case .forget: #expect(told.shown); told = Told()
                    case .nothing:
                        if event == .up, told.heldSince != nil { told.heldSince = nil; told.upAt = at }
                    }
                    if event == .up { #expect(key.phase != .settled) }
                    if before == .idle, event != .press { #expect(key.phase == .idle) }
                    go(key, told, at, left - 1)
                }
            }
        }
        go(QuitKey(), Told(), 0, 5)
        #expect(paths == 100_000)
    }
}
