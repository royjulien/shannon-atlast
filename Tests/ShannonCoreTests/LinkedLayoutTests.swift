import Foundation
import Testing
@testable import ShannonCore

/// Linked chats in a window: a chat, and those that help it right under it.
struct LinkedLayoutTests {
    private func names(_ w: WindowLayout) -> String {
        w.tabs.map { ($0.helps == nil ? "" : "·") + $0.autoTitle }.joined(separator: " ")
    }

    @Test func aHelperGoesUnderTheChatItHelps() {
        var (w, t, _) = make("a b c d")
        let did1 = w.link(t["d"]!, to: t["a"]!)
        #expect(did1)
        #expect(names(w) == "a ·d b c")
        let did2 = w.link(t["b"]!, to: t["a"]!)
        #expect(did2)
        #expect(names(w) == "a ·d ·b c")
        #expect(w.violations().isEmpty)
        #expect(w.thread(of: t["b"]!).map(\.id) == [t["a"]!, t["d"]!, t["b"]!])
    }

    @Test func linkingToAHelperLinksToTheOneItHelps() {
        var (w, t, _) = make("a b c")
        w.link(t["b"]!, to: t["a"]!)
        let did3 = w.link(t["c"]!, to: t["b"]!)
        #expect(did3)
        #expect(names(w) == "a ·b ·c")
        let did4 = w.link(t["c"]!, to: t["a"]!) // already is
        #expect(!did4)
        let did5 = w.link(t["a"]!, to: t["c"]!)
        #expect(!did5)
        let did6 = w.link(t["a"]!, to: t["a"]!)
        #expect(!did6)
    }

    @Test func aChatWithHelpersBringsThem() {
        var (w, t, _) = make("a b c d")
        w.link(t["d"]!, to: t["c"]!)
        let did7 = w.link(t["c"]!, to: t["a"]!)
        #expect(did7)
        #expect(names(w) == "a ·c ·d b")
        #expect(w.violations().isEmpty)
    }

    @Test func theyShareTheGroupAndTheProject() {
        var (w, t, g) = make("a b [G: c d] e")
        w.link(t["a"]!, to: t["c"]!)
        #expect(names(w) == "b c ·a d e")
        #expect(w.tab(t["a"]!)?.groupID == g["G"])
        #expect(w.violations().isEmpty)
        let p = UUID()
        w.moveGroup(g["G"]!, to: .intoProject(p))
        #expect(w.tab(t["a"]!)?.projectID == p)
        #expect(w.violations().isEmpty)
    }

    @Test func draggingTheChatBringsItsHelpers() {
        var (w, t, _) = make("a b c d")
        w.link(t["b"]!, to: t["a"]!)
        w.move(tab: t["a"]!, to: .afterTab(t["c"]!))
        #expect(names(w) == "c a ·b d")
        w.move(tab: t["a"]!, to: .afterTab(t["b"]!)) // onto its own helper: nothing
        #expect(names(w) == "c a ·b d")
        w.move(tab: t["c"]!, to: .afterTab(t["a"]!)) // never between them
        #expect(names(w) == "a ·b c d")
        #expect(w.violations().isEmpty)
    }

    @Test func aHelperDraggedOutIsOnItsOwn() {
        var (w, t, _) = make("a b c d")
        w.link(t["b"]!, to: t["a"]!)
        w.link(t["c"]!, to: t["a"]!)
        w.move(tab: t["c"]!, to: .beforeTab(t["b"]!))
        #expect(names(w) == "a ·c ·b d")
        w.move(tab: t["b"]!, to: .afterTab(t["a"]!))
        #expect(names(w) == "a ·b ·c d")
        w.move(tab: t["b"]!, to: .afterTab(t["d"]!))
        #expect(names(w) == "a ·c d b")
        w.move(tab: t["c"]!, to: .beforeTab(t["a"]!))
        #expect(names(w) == "c a d b")
        #expect(w.violations().isEmpty)
    }

    @Test func unlinkingAndClosing() {
        var (w, t, _) = make("a b c d")
        for n in ["b", "c"] { w.link(t[n]!, to: t["a"]!) }
        w.unlink(t["b"]!)
        #expect(names(w) == "a ·c b d")
        w.link(t["b"]!, to: t["a"]!)
        w.select(t["b"]!)
        w.removeTab(t["b"]!) // back to the one it helped
        #expect(w.activeTabID == t["a"])
        w.removeTab(t["a"]!)
        #expect(names(w) == "c d")
        #expect(w.violations().isEmpty)
    }

    @Test func folding() {
        var (w, t, _) = make("a b c")
        w.link(t["b"]!, to: t["a"]!)
        w.select(t["b"]!)
        w.setHelpersFolded(t["a"]!, true)
        #expect(w.activeTabID == t["a"])
        #expect(w.isFolded(w.tab(t["b"]!)!))
        w.select(t["b"]!)
        #expect(!w.isFolded(w.tab(t["b"]!)!))
        w.setHelpersFolded(t["a"]!, true)
        w.unlink(t["b"]!)
        #expect(w.tab(t["a"]!)?.foldsHelpers == nil)
        w.setHelpersFolded(t["c"]!, true) // nothing to fold
        #expect(w.tab(t["c"]!)?.foldsHelpers == nil)
    }

    @Test func shiftingMovesThemTogether() {
        var (w, t, _) = make("a b c d")
        w.link(t["b"]!, to: t["a"]!)
        let did8 = w.shift(tab: t["a"]!, by: 1)
        #expect(did8)
        #expect(names(w) == "c a ·b d")
        let did9 = w.shift(tab: t["d"]!, by: -1)
        #expect(did9)
        #expect(names(w) == "c d a ·b")
        let did10 = w.shift(tab: t["b"]!, by: -1)
        #expect(!did10)
        #expect(w.violations().isEmpty)
    }

    @Test func groupingAHelperGroupsThemAll() {
        var (w, t, _) = make("a b c")
        w.link(t["b"]!, to: t["a"]!)
        let g = w.createGroup(with: t["b"]!)
        #expect(w.tabs(in: g!.id).map(\.id) == [t["a"]!, t["b"]!])
        #expect(w.violations().isEmpty)
    }

    @Test func toAnotherWindowAndBack() throws {
        let (first, t, _) = make("a b c")
        let (second, _, _) = make("x")
        var all = AppLayout(windows: [first, second])
        all.update(first.id) { $0.link(t["b"]!, to: t["a"]!) }
        let did11 = all.moveTab(t["a"]!, toWindow: second.id, at: .end)
        #expect(did11 == nil)
        #expect(names(all.windows[1]) == "x a ·b")
        #expect(names(all.windows[0]) == "c")
        let detached = all.detachTab(t["a"]!)
        let made = try #require(detached)
        #expect(names(all.window(made.newWindow)!) == "a ·b")
        let did12 = all.detachTab(t["a"]!) // the window is all theirs already
        #expect(did12 == nil)
        all.moveTab(t["b"]!, toWindow: first.id, at: .end) // a helper alone leaves
        #expect(names(all.window(first.id)!) == "c b")
        #expect(all.windows.allSatisfy { $0.violations().isEmpty })
    }

    @Test func savedAndReadBack() throws {
        var (w, t, _) = make("a b c")
        w.link(t["c"]!, to: t["a"]!)
        w.setHelpersFolded(t["a"]!, true)
        let back = try JSONDecoder().decode(WindowLayout.self, from: JSONEncoder().encode(w))
        #expect(names(back) == "a ·c b")
        #expect(back.tab(t["a"]!)?.foldsHelpers == true)
    }

    @Test func notARunNorACloudChat() {
        var (w, t, _) = make("a b")
        w.updateTab(t["b"]!) { $0.routineID = UUID() }
        let did13 = w.link(t["b"]!, to: t["a"]!)
        #expect(!did13)
        let did14 = w.link(t["a"]!, to: t["b"]!)
        #expect(!did14)
    }

    /// Whatever you do, in any order, a window keeps its rules.
    @Test func anyOrder() {
        var dice = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            var (w, t, g) = make("a b [G: c d] e [H: f] h i")
            let ids = Array(t.values), groups = Array(g.values), projects: [UUID?] = [nil, UUID()]
            for _ in 0..<25 {
                let one = ids.randomElement(using: &dice)!, two = ids.randomElement(using: &dice)!, group = groups.randomElement(using: &dice)!
                switch Int.random(in: 0..<14, using: &dice) {
                case 0, 1, 2: w.link(one, to: two)
                case 3: w.unlink(one)
                case 4: w.move(tab: one, to: .beforeTab(two))
                case 5: w.move(tab: one, to: .afterTab(two))
                case 6: w.move(tab: one, to: .intoGroup(group))
                case 7: w.move(tab: one, to: .intoProject(projects.randomElement(using: &dice)!))
                case 8: w.setHelpersFolded(one, true)
                case 9: w.select(one)
                case 10: w.shift(tab: one, by: Bool.random(using: &dice) ? 1 : -1)
                case 11: w.moveGroup(group, to: .beforeTab(two))
                case 12: w.addTab()
                default: if Int.random(in: 0..<3, using: &dice) == 0 { w.removeTab(one) }
                }
                #expect(w.violations().isEmpty)
            }
        }
    }
}
