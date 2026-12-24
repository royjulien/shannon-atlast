import CoreGraphics
import Testing
@testable import ShannonCore

struct FirstStepsTests {
    @Test func whatsDoneStaysDone() {
        var steps = FirstSteps()
        let first = steps.look([.ai, .project]), again = steps.look([.ai])
        #expect(first && !again)
        #expect(steps.done == [.ai, .project])
        #expect(FirstSteps(saved: steps.saved) == steps)
        #expect(FirstSteps(saved: ["ai", "from a later version"]).done == [.ai])
        steps.look(Set(FirstSteps.Step.allCases))
        #expect(steps.all(of: FirstSteps.Step.allCases))
    }

    /// Gemini can't use the browser: its list has no such step, and ends without it.
    @Test func anAIThatOpensNoSitesIsntAskedTo() {
        let list = FirstSteps.listed(opensSites: false)
        #expect(list == [.ai, .browser, .project, .two])
        #expect(FirstSteps.listed(opensSites: true) == FirstSteps.Step.allCases)
        var steps = FirstSteps(done: [.ai, .page])
        #expect(steps.count(of: list) == 1 && !steps.all(of: list))
        steps.look([.browser, .project, .two])
        #expect(steps.count(of: list) == 4 && steps.all(of: list))
    }

    @Test func theAISuggestedIsOneYouHave() {
        #expect(FirstSteps.suggested(ready: [], installed: []) == .claude)
        #expect(FirstSteps.suggested(ready: [.openai], installed: [.claude, .openai]) == .openai)
        #expect(FirstSteps.suggested(ready: [], installed: [.grok]) == .grok)
        #expect(FirstSteps.suggested(ready: [.claude, .openai], installed: [.claude, .openai]) == .claude)
    }

    let card = CGSize(width: 320, height: 160), window = CGSize(width: 1360, height: 860)

    @Test func theCardPointsAtTheMiddleOfItsTarget() {
        let place = TourPlacement.place(card, at: CGRect(x: 600, y: 10, width: 190, height: 34), in: window)
        #expect(place.side == .below)
        #expect(place.frame.minY == 58)
        #expect(place.frame.minX + place.pointer == 695)
    }

    @Test func inACornerTheCardMovesAndThePointerDoesnt() {
        let badge = CGRect(x: 1300, y: 10, width: 28, height: 28)
        let place = TourPlacement.place(card, at: badge, in: window)
        #expect(place.frame.maxX == 1348)
        #expect(place.frame.minX + place.pointer == badge.midX)
    }

    @Test func besideTheSidebarAndOverTheMessageField() {
        let row = TourPlacement.place(card, at: CGRect(x: 12, y: 180, width: 220, height: 32), in: window, first: .right)
        #expect(row.side == .right && row.frame.minX == 246 && row.frame.minY + row.pointer == 196)
        let field = TourPlacement.place(card, at: CGRect(x: 300, y: 790, width: 700, height: 48), in: window)
        #expect(field.side == .right || field.side == .above)
        #expect(TourPlacement.place(card, at: CGRect(x: 300, y: 790, width: 700, height: 48), in: window, first: .above).side == .above)
    }

    @Test func itNeverLeavesTheWindow() {
        for w in stride(from: 560.0, through: 1600, by: 130) {
            for h in stride(from: 420.0, through: 1000, by: 145) {
                let room = CGSize(width: w, height: h)
                for x in stride(from: 0.0, through: w - 28, by: 53) {
                    for y in stride(from: 0.0, through: h - 28, by: 47) {
                        for side in TourPlacement.Side.allCases {
                            let place = TourPlacement.place(card, at: CGRect(x: x, y: y, width: 28, height: 28), in: room, first: side)
                            #expect(CGRect(origin: .zero, size: room).contains(place.frame))
                        }
                    }
                }
            }
        }
    }
}
