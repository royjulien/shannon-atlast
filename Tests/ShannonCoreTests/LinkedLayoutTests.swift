import Foundation
import Testing
@testable import ShannonCore

/// Linked chats in a window: a chat, and those that help it right under it.
struct LinkedLayoutTests {
    private func names(_ w: WindowLayout) -> String {
        w.tabs.map { ($0.helps == nil ? "" : "·") + $0.autoTitle }.joined(separator: " ")
    }

    @Test func aHelperGoesUnderTheChatItHelps() {
        let d = Drawing("a b c d")
        var w = d.window
        let did1 = w.link(d["d"], to: d["a"])
        #expect(did1)
        #expect(names(w) == "a ·d b c")
        let did2 = w.link(d["b"], to: d["a"])
        #expect(did2)
        #expect(names(w) == "a ·d ·b c")
        #expect(w.faults.isEmpty)
        #expect(w.thread(of: d["b"]).map(\.id) == [d["a"], d["d"], d["b"]])
    }

    @Test func linkingToAHelperLinksToTheOneItHelps() {
        let d = Drawing("a b c")
        var w = d.window
        w.link(d["b"], to: d["a"])
        let did3 = w.link(d["c"], to: d["b"])
        #expect(did3)
        #expect(names(w) == "a ·b ·c")
        let did4 = w.link(d["c"], to: d["a"]) // already is
        #expect(!did4)
        let did5 = w.link(d["a"], to: d["c"])
        #expect(!did5)
        let did6 = w.link(d["a"], to: d["a"])
        #expect(!did6)
    }

    @Test func aChatWithHelpersBringsThem() {
        let d = Drawing("a b c d")
        var w = d.window
        w.link(d["d"], to: d["c"])
        let did7 = w.link(d["c"], to: d["a"])
        #expect(did7)
        #expect(names(w) == "a ·c ·d b")
        #expect(w.faults.isEmpty)
    }

    @Test func theyShareTheGroupAndTheProject() {
        let d = Drawing("a b G(c d) e")
        var w = d.window
        w.link(d["a"], to: d["c"])
        #expect(names(w) == "b c ·a d e")
        #expect(w.tab(d["a"])?.groupID == d["G"])
        #expect(w.faults.isEmpty)
        let p = UUID()
        w.moveGroup(d["G"], to: .inProject(p))
        #expect(w.tab(d["a"])?.projectID == p)
        #expect(w.faults.isEmpty)
    }

    @Test func draggingTheChatBringsItsHelpers() {
        let d = Drawing("a b c d")
        var w = d.window
        w.link(d["b"], to: d["a"])
        w.move(tab: d["a"], to: .beside(d["c"], .after))
        #expect(names(w) == "c a ·b d")
        w.move(tab: d["a"], to: .beside(d["b"], .after)) // onto its own helper: nothing
        #expect(names(w) == "c a ·b d")
        w.move(tab: d["c"], to: .beside(d["a"], .after)) // never between them
        #expect(names(w) == "a ·b c d")
        #expect(w.faults.isEmpty)
    }

    @Test func aHelperDraggedOutIsOnItsOwn() {
        let d = Drawing("a b c d")
        var w = d.window
        w.link(d["b"], to: d["a"])
        w.link(d["c"], to: d["a"])
        w.move(tab: d["c"], to: .beside(d["b"], .before))
        #expect(names(w) == "a ·c ·b d")
        w.move(tab: d["b"], to: .beside(d["a"], .after))
        #expect(names(w) == "a ·b ·c d")
        w.move(tab: d["b"], to: .beside(d["d"], .after))
        #expect(names(w) == "a ·c d b")
        w.move(tab: d["c"], to: .beside(d["a"], .before))
        #expect(names(w) == "c a d b")
        #expect(w.faults.isEmpty)
    }

    @Test func unlinkingAndClosing() {
        let d = Drawing("a b c d")
        var w = d.window
        for n in ["b", "c"] { w.link(d[n], to: d["a"]) }
        w.unlink(d["b"])
        #expect(names(w) == "a ·c b d")
        w.link(d["b"], to: d["a"])
        w.select(d["b"])
        w.removeTab(d["b"]) // back to the one it helped
        #expect(w.activeTabID == d["a"])
        w.removeTab(d["a"])
        #expect(names(w) == "c d")
        #expect(w.faults.isEmpty)
    }

    @Test func folding() {
        let d = Drawing("a b c")
        var w = d.window
        w.link(d["b"], to: d["a"])
        w.select(d["b"])
        w.setHelpersFolded(d["a"], true)
        #expect(w.activeTabID == d["a"])
        #expect(w.isFolded(w.tab(d["b"])!))
        w.select(d["b"])
        #expect(!w.isFolded(w.tab(d["b"])!))
        w.setHelpersFolded(d["a"], true)
        w.unlink(d["b"])
        #expect(w.tab(d["a"])?.foldsHelpers == nil)
        w.setHelpersFolded(d["c"], true) // nothing to fold
        #expect(w.tab(d["c"])?.foldsHelpers == nil)
    }

    @Test func shiftingMovesThemTogether() {
        let d = Drawing("a b c d")
        var w = d.window
        w.link(d["b"], to: d["a"])
        let did8 = w.nudge(tab: d["a"], by: 1)
        #expect(did8)
        #expect(names(w) == "c a ·b d")
        let did9 = w.nudge(tab: d["d"], by: -1)
        #expect(did9)
        #expect(names(w) == "c d a ·b")
        let did10 = w.nudge(tab: d["b"], by: -1)
        #expect(!did10)
        #expect(w.faults.isEmpty)
    }

    @Test("past a chat of another project, they stay in their own") func shiftingKeepsTheProject() throws {
        let d = Drawing("a b c"), home = UUID(), work = UUID()
        var w = d.window
        w.move(tab: d["a"], to: .inProject(home))
        w.move(tab: d["b"], to: .inProject(home))
        w.move(tab: d["c"], to: .inProject(work))
        w.link(d["b"], to: d["a"])
        for (step, order) in [(1, "c a ·b"), (-1, "a ·b c")] {
            let did = w.nudge(tab: d["a"], by: step)
            #expect(did && names(w) == order)
            #expect(w.tabs.filter { $0.projectID == home }.map(\.id) == [d["a"], d["b"]] && w.tab(d["c"])?.projectID == work)
        }
        #expect(w.faults.isEmpty)
    }

    @Test("a helper that goes to another window leaves you on the one it helped") func takenOutGoesBack() {
        let d = Drawing("a b c x")
        var all = AppLayout(windows: [d.window])
        all.update(d.window.id) { w in
            for n in ["b", "c"] { w.link(d[n], to: d["a"]) }
            w.select(d["b"])
        }
        _ = all.detach(.tab(d["b"]))
        #expect(all.windows[0].activeTabID == d["a"])
    }

    @Test func groupingAHelperGroupsThemAll() {
        let d = Drawing("a b c")
        var w = d.window
        w.link(d["b"], to: d["a"])
        let g = w.createGroup(with: d["b"])
        #expect(w.tabs(in: g!.id).map(\.id) == [d["a"], d["b"]])
        #expect(w.faults.isEmpty)
    }

    @Test func toAnotherWindowAndBack() throws {
        let d = Drawing("a b c"), first = d.window, second = Drawing("x").window
        var all = AppLayout(windows: [first, second])
        all.update(first.id) { $0.link(d["b"], to: d["a"]) }
        let did11 = all.move(.tab(d["a"]), toWindow: second.id, at: .atEnd)
        #expect(did11 == nil)
        #expect(names(all.windows[1]) == "x a ·b")
        #expect(names(all.windows[0]) == "c")
        let detached = all.detach(.tab(d["a"]))
        let made = try #require(detached)
        #expect(names(all.window(made.window)!) == "a ·b")
        let did12 = all.detach(.tab(d["a"])) // the window is all theirs already
        #expect(did12 == nil)
        _ = all.move(.tab(d["b"]), toWindow: first.id, at: .atEnd) // a helper alone leaves
        #expect(names(all.window(first.id)!) == "c b")
        #expect(all.windows.allSatisfy { $0.faults.isEmpty })
    }

    @Test func savedAndReadBack() throws {
        let d = Drawing("a b c")
        var w = d.window
        w.link(d["c"], to: d["a"])
        w.setHelpersFolded(d["a"], true)
        let back = try JSONDecoder().decode(WindowLayout.self, from: JSONEncoder().encode(w))
        #expect(names(back) == "a ·c b")
        #expect(back.tab(d["a"])?.foldsHelpers == true)
    }

    @Test func notARunNorACloudChat() {
        let d = Drawing("a b")
        var w = d.window
        w.updateTab(d["b"]) { $0.routineID = UUID() }
        let did13 = w.link(d["b"], to: d["a"])
        #expect(!did13)
        let did14 = w.link(d["a"], to: d["b"])
        #expect(!did14)
    }

    /// Whatever you do, in any order, a window keeps its rules.
    @Test func anyOrder() {
        var dice = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            let d = Drawing("a b G(c d) e H(f) h i")
            var w = d.window
            let ids = "abcdefhi".map { d[String($0)] }, groups = [d["G"], d["H"]], projects: [UUID?] = [nil, UUID()]
            for _ in 0..<25 {
                let one = ids.randomElement(using: &dice)!, two = ids.randomElement(using: &dice)!, group = groups.randomElement(using: &dice)!
                switch Int.random(in: 0..<14, using: &dice) {
                case 0, 1, 2: w.link(one, to: two)
                case 3: w.unlink(one)
                case 4: w.move(tab: one, to: .beside(two, .before))
                case 5: w.move(tab: one, to: .beside(two, .after))
                case 6: w.move(tab: one, to: .inGroup(group))
                case 7: w.move(tab: one, to: .inProject(projects.randomElement(using: &dice)!))
                case 8: w.setHelpersFolded(one, true)
                case 9: w.select(one)
                case 10: w.nudge(tab: one, by: Bool.random(using: &dice) ? 1 : -1)
                case 11: w.moveGroup(group, to: .beside(two, .before))
                case 12: w.add()
                default: if Int.random(in: 0..<3, using: &dice) == 0 { w.removeTab(one) }
                }
                #expect(w.faults.isEmpty)
            }
        }
    }
}
