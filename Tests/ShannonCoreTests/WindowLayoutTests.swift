import Foundation
import Testing
@testable import ShannonCore

/// Builds a window from a compact spec: "a b [G: c d] e" — letters are tabs, brackets a group.
func make(_ spec: String) -> (WindowLayout, [String: UUID], [String: UUID]) {
    var tabs: [TerminalTab] = []
    var groups: [TabGroup] = []
    var tabIDs: [String: UUID] = [:]
    var groupIDs: [String: UUID] = [:]
    var current: UUID?
    for token in spec.split(separator: " ").map(String.init) {
        var tok = token
        if tok.hasPrefix("[") {
            let name = String(tok.dropFirst().dropLast()) // "[G:" -> "G"
            let g = TabGroup(name: name, color: .blue)
            groups.append(g); groupIDs[name] = g.id; current = g.id
            continue
        }
        var closes = false
        if tok.hasSuffix("]") { closes = true; tok.removeLast() }
        let t = TerminalTab(autoTitle: tok, groupID: current)
        tabs.append(t); tabIDs[tok] = t.id
        if closes { current = nil }
    }
    return (WindowLayout(tabs: tabs, groups: groups), tabIDs, groupIDs)
}

/// Renders a window back to the compact spec (collapsed groups shown with `-`).
func render(_ w: WindowLayout) -> String {
    var out: [String] = []
    var current: UUID?
    for t in w.tabs {
        if t.groupID != current {
            if current != nil { out[out.count - 1] += "]" }
            if let g = t.groupID { out.append("[\(w.group(g)!.name)\(w.group(g)!.isCollapsed ? "-" : ""):") }
            current = t.groupID
        }
        out.append(t.displayTitle)
    }
    if current != nil { out[out.count - 1] += "]" }
    return out.joined(separator: " ")
}

@Suite struct WindowLayoutTests {
    @Test("a project's tile goes back to the chat you were on there, after a restart too") func lastUsedChat() throws {
        let work = UUID(), home = UUID()
        func tab(_ project: UUID) -> TerminalTab { var t = TerminalTab(cwd: "/x"); t.projectID = project; return t }
        let all = [tab(work), tab(work), tab(home), tab(home)]
        var w = WindowLayout(tabs: all)
        #expect(w.lastUsed(of: [all[2], all[3]])?.id == all[2].id)
        w.select(all[2].id) // on the first one until now
        #expect(w.lastUsed(of: [all[1], all[0]])?.id == all[0].id)
        for i in [1, 3, 2, 0, 1] { w.select(all[i].id) }
        #expect(w.lastUsed(of: [all[2], all[3]])?.id == all[2].id)
        w.select(all[3].id); w.select(all[0].id)
        w = try JSONDecoder().decode(WindowLayout.self, from: JSONEncoder().encode(w))
        #expect(w.lastUsed(of: [all[2], all[3]])?.id == all[3].id && w.lastUsed(of: [all[0], all[1]])?.id == all[0].id)
        w.removeTab(all[3].id)
        #expect(w.lastUsed(of: w.tabs.filter { $0.projectID == home })?.id == all[2].id && w.lastUsed(of: []) == nil)
    }

    @Test func specRoundTrip() {
        let (w, _, _) = make("a b [G: c d] e")
        #expect(render(w) == "a b [G: c d] e")
        #expect(w.violations().isEmpty)
    }

    @Test func newTabGoesNextToActiveAndJoinsItsGroup() {
        var (w, t, _) = make("a [G: b c] d")
        w.select(t["b"]!)
        w.addTab(TerminalTab(autoTitle: "x"))
        #expect(render(w) == "a [G: b x c] d")
        #expect(w.activeTab?.displayTitle == "x")
    }

    @Test func newTabAtEndIsUngrouped() {
        var (w, t, _) = make("[G: a b]")
        w.select(t["a"]!)
        w.addTab(TerminalTab(autoTitle: "x"), nextToActive: false)
        #expect(render(w) == "[G: a b] x")
    }

    @Test func dropBetweenGroupTabsJoinsGroup() {
        var (w, t, _) = make("a [G: b c] d")
        w.move(tab: t["a"]!, to: .afterTab(t["b"]!))
        #expect(render(w) == "[G: b a c] d")
    }

    @Test func dropBeforeUngroupedTabLeavesGroup() {
        var (w, t, _) = make("a [G: b c] d")
        w.move(tab: t["c"]!, to: .beforeTab(t["d"]!))
        #expect(render(w) == "a [G: b] c d")
    }

    @Test func dropOntoChipAppendsToGroup() {
        var (w, t, g) = make("a [G: b c] d")
        w.move(tab: t["d"]!, to: .intoGroup(g["G"]!))
        #expect(render(w) == "a [G: b c d]")
    }

    @Test func dropBetweenTwoGroupsUngrouped() {
        var (w, t, g) = make("[G: a b] [H: c] d")
        w.move(tab: t["d"]!, to: .beforeGroup(g["H"]!))
        #expect(render(w) == "[G: a b] d [H: c]")
    }

    @Test func movingLastTabOutDeletesGroup() {
        var (w, t, g) = make("a [G: b]")
        w.move(tab: t["b"]!, to: .beforeTab(t["a"]!))
        #expect(render(w) == "b a")
        #expect(w.group(g["G"]!) == nil)
    }

    @Test func movingOnlyTabOfGroupIntoItsOwnChipKeepsGroup() {
        var (w, t, g) = make("a [G: b]")
        w.move(tab: t["b"]!, to: .intoGroup(g["G"]!))
        #expect(render(w) == "a [G: b]")
    }

    @Test func dropOnSelfIsNoop() {
        var (w, t, _) = make("a [G: b c]")
        let before = w
        w.move(tab: t["b"]!, to: .beforeTab(t["b"]!))
        #expect(w == before)
    }

    @Test func createGroupFromTabInsideAnotherGroupMovesItOut() {
        var (w, t, _) = make("[G: a b c] d")
        let h = w.createGroup(with: t["b"]!, name: "H")!
        #expect(render(w) == "[G: a c] [H: b] d")
        #expect(h.color != .blue || w.groups.count == 2)
        #expect(w.violations().isEmpty)
    }

    @Test func nextColorAvoidsUsedColors() {
        var (w, t, _) = make("a b c")
        let g1 = w.createGroup(with: t["a"]!)!
        let g2 = w.createGroup(with: t["b"]!)!
        #expect(g1.color != g2.color)
    }

    @Test func ungroupKeepsPositions() {
        var (w, _, g) = make("a [G: b c] d")
        w.ungroup(g["G"]!)
        #expect(render(w) == "a b c d")
        #expect(w.groups.isEmpty)
    }

    @Test func removeFromGroupPlacesTabAfterGroup() {
        var (w, t, _) = make("[G: a b c] d")
        w.removeFromGroup(tab: t["a"]!)
        #expect(render(w) == "[G: b c] a d")
    }

    @Test func closeGroupClosesItsTabs() {
        var (w, t, g) = make("a [G: b c] d")
        w.select(t["b"]!)
        let closed = w.closeGroup(g["G"]!)
        #expect(closed.count == 2)
        #expect(render(w) == "a d")
        #expect(w.activeTab?.displayTitle == "d")
    }

    @Test func closingActivePicksRightThenLeft() {
        var (w, t, _) = make("a b c")
        w.select(t["b"]!)
        w.removeTab(t["b"]!)
        #expect(w.activeTab?.displayTitle == "c")
        w.removeTab(t["c"]!)
        #expect(w.activeTab?.displayTitle == "a")
        w.removeTab(t["a"]!)
        #expect(w.activeTabID == nil)
        #expect(w.violations().isEmpty)
    }

    @Test func collapsingActiveGroupMovesSelectionOut() {
        var (w, t, g) = make("a [G: b c] d")
        w.select(t["b"]!)
        w.setCollapsed(g["G"]!, true)
        #expect(w.activeTab?.displayTitle == "d")
        #expect(w.visibleTabs.map(\.displayTitle) == ["a", "d"])
    }

    @Test func selectingHiddenTabExpandsGroup() {
        var (w, t, g) = make("a [G: b c]")
        w.setCollapsed(g["G"]!, true)
        w.select(t["c"]!)
        #expect(w.group(g["G"]!)?.isCollapsed == false)
    }

    @Test func stripItemsHideCollapsedTabs() {
        var (w, _, g) = make("a [G: b c] d")
        w.setCollapsed(g["G"]!, true)
        let kinds = w.stripItems.map { item -> String in
            switch item {
            case .chip(let grp, let n): "chip:\(grp.name):\(n)"
            case .tab(let tab): tab.displayTitle
            }
        }
        #expect(kinds == ["a", "chip:G:2", "d"])
    }

    @Test func selectNumberUsesVisibleTabsAndNineIsLast() {
        var (w, _, g) = make("a [G: b c] d e")
        w.setCollapsed(g["G"]!, true)
        w.selectNumber(2)
        #expect(w.activeTab?.displayTitle == "d")
        w.selectNumber(9)
        #expect(w.activeTab?.displayTitle == "e")
    }

    @Test func renameAndClear() {
        var (w, t, _) = make("a")
        w.rename(tab: t["a"]!, to: "  api logs ")
        #expect(w.tab(t["a"]!)?.displayTitle == "api logs")
        w.rename(tab: t["a"]!, to: "   ")
        #expect(w.tab(t["a"]!)?.customTitle == nil)
        #expect(w.tab(t["a"]!)?.displayTitle == "a")
    }

    @Test func moveGroupBeforeTab() {
        var (w, t, g) = make("a b [G: c d] e")
        w.moveGroup(g["G"]!, to: .beforeTab(t["a"]!))
        #expect(render(w) == "[G: c d] a b e")
    }

    @Test func moveGroupIntoAnotherGroupSnapsToItsStart() {
        var (w, t, g) = make("[H: a b c] [G: d]")
        w.moveGroup(g["G"]!, to: .afterTab(t["a"]!))
        #expect(render(w) == "[G: d] [H: a b c]")
    }

    @Test func moveGroupToEnd() {
        var (w, _, g) = make("[G: a b] c")
        w.moveGroup(g["G"]!, to: .end)
        #expect(render(w) == "c [G: a b]")
    }

    @Test func updateTabCannotChangeGroupMembership() {
        var (w, t, _) = make("a [G: b]")
        let g = w.tabs[1].groupID
        w.updateTab(t["a"]!) { $0.groupID = g; $0.autoTitle = "z" }
        #expect(render(w) == "z [G: b]")
    }

    @Test func codableRoundTrip() throws {
        var (w, t, g) = make("a [G: b c] d")
        w.setCollapsed(g["G"]!, true)
        w.rename(tab: t["a"]!, to: "custom")
        w.frame = WindowFrame(x: 1, y: 2, width: 800, height: 600)
        let data = try JSONEncoder().encode(AppLayout(windows: [w]))
        let back = try JSONDecoder().decode(AppLayout.self, from: data)
        #expect(back.windows == [w])
    }
}

@Suite struct AppLayoutTests {
    @Test func moveTabAcrossWindows() {
        let (w1, t1, _) = make("a b")
        let (w2, t2, g2) = make("[G: x y]")
        var app = AppLayout(windows: [w1, w2])
        let emptied = app.moveTab(t1["a"]!, toWindow: w2.id, at: .afterTab(t2["x"]!))
        #expect(emptied == nil)
        #expect(render(app.windows[0]) == "b")
        #expect(render(app.windows[1]) == "[G: x a y]")
        #expect(app.windows[1].activeTabID == t1["a"]!)
        #expect(app.windows[1].tab(t1["a"]!)?.groupID == g2["G"]!)
    }

    @Test func movingLastTabReportsEmptiedWindow() {
        let (w1, t1, _) = make("a")
        let (w2, _, _) = make("x")
        var app = AppLayout(windows: [w1, w2])
        #expect(app.moveTab(t1["a"]!, toWindow: w2.id, at: .end) == w1.id)
    }

    @Test func moveGroupAcrossWindowsKeepsIdentity() {
        let (w1, _, g1) = make("a [G: b c]")
        let (w2, t2, _) = make("x")
        var app = AppLayout(windows: [w1, w2])
        app.moveGroup(g1["G"]!, toWindow: w2.id, at: .beforeTab(t2["x"]!))
        #expect(render(app.windows[0]) == "a")
        #expect(render(app.windows[1]) == "[G: b c] x")
        #expect(app.windows[1].group(g1["G"]!) != nil)
    }

    @Test func detachTabAndGroup() {
        let (w1, t1, g1) = make("a [G: b c] d")
        var app = AppLayout(windows: [w1])
        let r1 = app.detachTab(t1["a"]!)!
        #expect(app.windows.count == 2)
        #expect(render(app.windows[1]) == "a")
        #expect(r1.emptied == nil)
        let r2 = app.detachGroup(g1["G"]!)!
        #expect(render(app.window(r2.newWindow)!) == "[G: b c]")
        #expect(render(app.windows[0]) == "d")
    }

    @Test func detachOnlyTabIsRefused() {
        let (w1, t1, _) = make("a")
        var app = AppLayout(windows: [w1])
        #expect(app.detachTab(t1["a"]!) == nil)
    }

    @Test func storeRoundTripAndCorruptFileIsSetAside() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LayoutStore(url: dir.appendingPathComponent("layout.json"))
        #expect(store.load() == nil)
        let (w, _, _) = make("a [G: b]")
        let pagesOnly = WindowLayout()
        try store.save(AppLayout(windows: [w, pagesOnly]))
        #expect(store.load()?.windows.map(\.id) == [w.id, pagesOnly.id]) // a window without chats stays: it has its profile and pages
        try Data("nope".utf8).write(to: store.url)
        #expect(store.load() == nil)
        #expect(FileManager.default.fileExists(atPath: store.url.path + ".corrupt"))
    }

    @Test func closedWindowIsKeptAndReopened() {
        let (w1, _, _) = make("a b")
        let (w2, _, _) = make("c")
        var app = AppLayout(windows: [w1, w2])
        app.closeWindow(w1.id)
        app.closeWindow(w2.id)
        #expect(app.windows.isEmpty)
        #expect(app.reopenClosedWindow() == w2.id) // most recent first
        #expect(app.reopenClosedWindow() == w1.id)
        #expect(app.reopenClosedWindow() == nil)
        #expect(app.windows == [w2, w1])
    }

    @Test func closedWindowsAreCapped() {
        var app = AppLayout()
        for _ in 0..<(AppLayout.closedWindowLimit + 3) {
            let (w, _, _) = make("a")
            app.windows.append(w)
            app.closeWindow(w.id)
        }
        #expect(app.closedWindows.count == AppLayout.closedWindowLimit)
    }

    @Test func aWindowComesBackOnItsWebTabs() throws {
        // A tab pulled out: a window with web tabs alone, a set of their own.
        var w = WindowLayout()
        w.browserProfile = "me"
        w.browserTabs = "me~1a2b3c4d"
        w.view = "web"
        #expect(try JSONDecoder().decode(WindowLayout.self, from: JSONEncoder().encode(w)) == w)
        // Saved before windows had tabs of their own.
        let old = try JSONDecoder().decode(WindowLayout.self, from: Data(#"{"id":"\#(UUID().uuidString)","tabs":[],"groups":[],"browserProfile":"me"}"#.utf8))
        #expect(old.browserTabs == nil && old.browserProfile == "me")
    }

    @Test func layoutWithOnlyClosedWindowsStillLoads() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LayoutStore(url: dir.appendingPathComponent("layout.json"))
        let (w, _, _) = make("a")
        var app = AppLayout(windows: [w])
        try store.save(app)
        app.closeWindow(w.id)
        try store.save(app)
        #expect(store.load()?.closedWindows == [w])
        // The save that dropped the window left the previous file next to it.
        let prev = try JSONDecoder().decode(AppLayout.self, from: Data(contentsOf: store.backupURL))
        #expect(prev.windows == [w])
    }

    @Test func layoutWithoutClosedWindowsKeyDecodes() throws {
        let json = #"{"version":1,"windows":[]}"#
        let app = try JSONDecoder().decode(AppLayout.self, from: Data(json.utf8))
        #expect(app.closedWindows.isEmpty)
    }
}

/// Throws random operations at a multi-window layout and checks invariants after each.
@Suite struct ProjectTests {
    @Test func projectsMoveBeforeOrAfterTheOneTheyAreDroppedOn() {
        var layout = AppLayout()
        layout.projects = ["a", "b", "c", "d"].map { Project(name: $0, folder: "/\($0)") }
        let id = { (n: String) in layout.projects!.first { $0.name == n }!.id }
        let order = { layout.projects!.map(\.name).joined() }
        layout.moveProject(id("a"), nextTo: id("c"), after: true)
        #expect(order() == "bcad")
        layout.moveProject(id("d"), nextTo: id("b"), after: false)
        #expect(order() == "dbca")
        layout.moveProject(id("b"), nextTo: id("b"), after: true)
        #expect(order() == "dbca")
        layout.moveProject(id("c"), nextTo: id("a"), after: true)
        #expect(order() == "dbac")
    }

    @Test func tabsAndGroupsJoinTheProjectTheyAreDroppedIn() {
        let acme = UUID(), trading = UUID()
        var w = WindowLayout()
        let a = w.addTab(TerminalTab(), nextToActive: false)
        w.insert(TerminalTab(), at: .intoProject(trading))
        w.assignProjects { $0.id == a.id ? acme : trading }
        // A new tab next to one joins its project; one dropped into a project section joins that one.
        w.select(a.id)
        let b = w.addTab()
        #expect(w.tab(b.id)?.projectID == acme)
        w.move(tab: b.id, to: .intoProject(trading))
        #expect(w.tab(b.id)?.projectID == trading)
        #expect(w.tabs.last?.id == b.id)
        // A group moves with all its tabs.
        let g = w.createGroup(with: b.id)!
        w.moveGroup(g.id, to: .intoProject(acme))
        #expect(w.tabs(in: g.id).allSatisfy { $0.projectID == acme })
        #expect(w.stripItems(inProject: acme).count == 3) // a, the chip, b
        w.removeProject(acme)
        #expect(w.tabs(inProject: nil).count == 2)
        #expect(w.violations().isEmpty)
    }

    @Test func aGroupGoesToTheProjectMostOfItsTabsAreIn() {
        let p = UUID(), q = UUID()
        var w = WindowLayout()
        let t1 = w.addTab(TerminalTab(cwd: "/p"), nextToActive: false)
        let g = w.createGroup(with: t1.id)!
        w.insert(TerminalTab(cwd: "/p"), at: .intoGroup(g.id))
        w.insert(TerminalTab(cwd: "/q"), at: .intoGroup(g.id))
        w.assignProjects { $0.cwd == "/p" ? p : q }
        #expect(w.tabs(in: g.id).allSatisfy { $0.projectID == p })
        #expect(w.violations().isEmpty)
    }

    @Test func layoutsSavedBeforeProjectsStillLoad() throws {
        let old = #"{"version":1,"windows":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","tabs":[{"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","autoTitle":"zsh"}],"groups":[]}]}"#
        let app = try JSONDecoder().decode(AppLayout.self, from: Data(old.utf8))
        #expect(app.projects == nil)
        #expect(app.windows[0].tabs[0].projectID == nil)
    }
}

@Suite struct FuzzTests {
    struct RNG: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state
        }
    }

    @Test(arguments: 1...20)
    func randomOperationsKeepInvariants(seed: Int) {
        var rng = RNG(state: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1)
        var app = AppLayout(windows: [WindowLayout(), WindowLayout()])
        let projectA = UUID(), projectB = UUID()
        for _ in 0..<5 { app.windows[0].addTab(); app.windows[1].addTab() }

        func randomTarget(in w: WindowLayout) -> DropTarget {
            let tabIDs = w.tabs.map(\.id), groupIDs = Array(w.groups.keys)
            switch Int.random(in: 0..<7, using: &rng) {
            case 5: return .intoProject([projectA, projectB, nil].randomElement(using: &rng)!)
            case 0 where !tabIDs.isEmpty: return .beforeTab(tabIDs.randomElement(using: &rng)!)
            case 1 where !tabIDs.isEmpty: return .afterTab(tabIDs.randomElement(using: &rng)!)
            case 2 where !groupIDs.isEmpty: return .intoGroup(groupIDs.randomElement(using: &rng)!)
            case 3 where !groupIDs.isEmpty: return .beforeGroup(groupIDs.randomElement(using: &rng)!)
            case 4 where !groupIDs.isEmpty: return .afterGroup(groupIDs.randomElement(using: &rng)!)
            default: return .end
            }
        }

        let totalTabs = { app.windows.reduce(0) { $0 + $1.tabs.count } }
        var expectedTotal = totalTabs()

        for step in 0..<400 {
            let wi = Int.random(in: 0..<app.windows.count, using: &rng)
            let w = app.windows[wi]
            let anyTab = w.tabs.randomElement(using: &rng)?.id
            let anyGroup = w.groups.keys.randomElement(using: &rng)
            let other = app.windows.randomElement(using: &rng)!

            switch Int.random(in: 0..<12, using: &rng) {
            case 0: app.windows[wi].addTab(); expectedTotal += 1
            case 1: if let t = anyTab, w.tabs.count > 1 { app.windows[wi].removeTab(t); expectedTotal -= 1 }
            case 2: if let t = anyTab { app.windows[wi].move(tab: t, to: randomTarget(in: w)) }
            case 3: if let t = anyTab { app.windows[wi].createGroup(with: t) }
            case 4: if let g = anyGroup { app.windows[wi].toggleCollapsed(g) }
            case 5: if let g = anyGroup { app.windows[wi].ungroup(g) }
            case 6: if let t = anyTab { app.windows[wi].removeFromGroup(tab: t) }
            case 7: if let g = anyGroup { app.windows[wi].moveGroup(g, to: randomTarget(in: w)) }
            case 8:
                if let t = anyTab, let e = app.moveTab(t, toWindow: other.id, at: randomTarget(in: other)) {
                    app.removeWindow(e)
                }
            case 9:
                if let g = anyGroup, let e = app.moveGroup(g, toWindow: other.id, at: randomTarget(in: other)) {
                    app.removeWindow(e)
                }
            case 10: if let t = anyTab { app.windows[wi].select(t) }
            default: app.windows[wi].selectNumber(Int.random(in: 1...9, using: &rng))
            }

            for win in app.windows {
                let v = win.violations()
                #expect(v.isEmpty, "seed \(seed) step \(step): \(v) in \(render(win))")
                if !v.isEmpty { return }
            }
            #expect(totalTabs() == expectedTotal, "seed \(seed) step \(step): tab count drifted")
            if app.windows.count < 2 { app.windows.append(WindowLayout()); app.windows[app.windows.count - 1].addTab(); expectedTotal += 1 }
        }
    }
}

@Suite struct ShellTitleTests {
    let locals = ["Alexs-MacBook-Pro.local", "Alex’s MacBook Pro"]

    @Test func localPromptIsNoise() {
        #expect(ShellTitle.classify("alex@Alexs-MacBook-Pro:~", localHostNames: locals) == .localPrompt)
        #expect(ShellTitle.classify("me@localhost:/tmp", localHostNames: locals) == .localPrompt)
    }

    @Test func remotePromptKeepsHost() {
        #expect(ShellTitle.classify("root@buildbox: ~/servers", localHostNames: locals)
                == .remote(host: "buildbox", path: "~/servers"))
        #expect(ShellTitle.classify("deploy@web1.example.com:", localHostNames: locals)
                == .remote(host: "web1", path: "~"))
    }

    @Test func otherTitlesAreCustom() {
        #expect(ShellTitle.classify("vim README.md", localHostNames: locals) == .custom("vim README.md"))
        #expect(ShellTitle.classify("mail me@x.com: hi", localHostNames: locals) == .custom("mail me@x.com: hi"))
        #expect(ShellTitle.classify("  ", localHostNames: locals) == nil)
    }
}

@Suite struct ShiftTests {
    @Test func shiftsWithinGroup() {
        var (w, t, _) = make("a [G: b c d] e")
        do { let moved = w.shift(tab: t["c"]!, by: -1); #expect(moved) }
        #expect(render(w) == "a [G: c b d] e")
        do { let moved = w.shift(tab: t["c"]!, by: 1); #expect(moved) }
        #expect(render(w) == "a [G: b c d] e")
    }

    @Test func stopsAtGroupEdges() {
        var (w, t, _) = make("a [G: b c] d")
        do { let moved = w.shift(tab: t["b"]!, by: -1); #expect(!moved) }
        do { let moved = w.shift(tab: t["c"]!, by: 1); #expect(!moved) }
        #expect(render(w) == "a [G: b c] d")
    }

    @Test func ungroupedTabsDoNotJumpIntoGroups() {
        var (w, t, _) = make("a b [G: c] d")
        do { let moved = w.shift(tab: t["a"]!, by: 1); #expect(moved) }
        #expect(render(w) == "b a [G: c] d")
        do { let moved = w.shift(tab: t["a"]!, by: 1); #expect(!moved) }
        do { let moved = w.shift(tab: t["d"]!, by: -1); #expect(!moved) }
    }
}
