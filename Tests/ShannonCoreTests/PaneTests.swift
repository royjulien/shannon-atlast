import Foundation
import Testing
@testable import ShannonCore

@Suite struct PaneTests {
    @Test func findsTheSplitHoldingAPane() {
        let a = UUID(), b = UUID(), c = UUID()
        let tree = PaneNode.leaf(id: a).splitting(a, axis: .horizontal, newPane: b).splitting(b, axis: .vertical, newPane: c)
        #expect(tree.pathToSplit(holding: c) == [1])
        #expect(tree.pathToSplit(holding: a) == [])
        #expect(PaneNode.leaf(id: a).pathToSplit(holding: a) == nil)
    }

    let a = UUID(), b = UUID(), c = UUID()

    private func tab() -> TerminalTab { TerminalTab(cwd: "/projects/demo") }

    @Test func unsplitTabIsItsOwnPane() {
        let t = tab()
        #expect(t.paneIDs == [t.id])
        #expect(t.focusedPaneID == t.id)
        #expect(t.pane(t.id)?.cwd == "/projects/demo")
        #expect(!t.isSplit)
        #expect(t.paneViolations().isEmpty)
    }

    @Test func splitAddsPaneAndFocusesIt() {
        var t = tab()
        t.splitPane(t.id, axis: .horizontal, newPane: TerminalPane(id: a, cwd: "/projects/demo"))
        #expect(t.paneIDs == [t.id, a])
        #expect(t.focusedPaneID == a)
        #expect(t.pane(a)?.cwd == "/projects/demo")
        // Splitting the first pane again nests the new one right after it.
        t.splitPane(t.id, axis: .vertical, newPane: TerminalPane(id: b))
        #expect(t.paneIDs == [t.id, b, a])
        #expect(t.paneViolations().isEmpty)
        // Unknown pane, or an id already in use: nothing happens.
        let before = t
        t.splitPane(UUID(), axis: .vertical, newPane: TerminalPane(id: c))
        t.splitPane(a, axis: .vertical, newPane: TerminalPane(id: b))
        #expect(t == before)
    }

    @Test func splitLeftAndUpPutTheNewPaneFirst() {
        var t = tab()
        let (axis, before) = PaneDirection.left.split
        t.splitPane(t.id, axis: axis, newPane: TerminalPane(id: a), before: before)
        #expect(t.paneIDs == [a, t.id])
        #expect(t.focusedPaneID == a)
        #expect(t.pane(from: a, toward: .right) == t.id)
        t.splitPane(t.id, axis: PaneDirection.up.split.axis, newPane: TerminalPane(id: b), before: PaneDirection.up.split.before)
        #expect(t.paneIDs == [a, b, t.id])
        #expect(t.pane(from: t.id, toward: .up) == b)
        #expect(t.paneViolations().isEmpty)
    }

    @Test func aFilePaneKeepsItsFileWhenItTakesOverTheTab() throws {
        var t = tab()
        t.splitPane(t.id, axis: .vertical, newPane: TerminalPane(id: a, cwd: "/projects/demo/src", filePath: "/projects/demo/src/app.swift"))
        #expect(t.pane(a)?.filePath == "/projects/demo/src/app.swift")
        #expect(t.pane(t.id)?.filePath == nil)
        // Saved and restored.
        let restored = try JSONDecoder().decode(TerminalTab.self, from: JSONEncoder().encode(t))
        #expect(restored.pane(a)?.filePath == "/projects/demo/src/app.swift")
        // The tab's own pane closes: the file pane inherits the tab's id, file included.
        #expect(t.closePane(t.id) == .promoted(pane: a))
        #expect(t.pane(t.id)?.filePath == "/projects/demo/src/app.swift")
        t.updatePane(t.id) { $0.filePath = nil }
        #expect(t.filePath == nil)
    }

    @Test func closingAPaneFocusesItsNeighbour() {
        var t = tab()
        t.splitPane(t.id, axis: .horizontal, newPane: TerminalPane(id: a))
        t.splitPane(a, axis: .horizontal, newPane: TerminalPane(id: b))
        #expect(t.closePane(b) == .removed)
        #expect(t.paneIDs == [t.id, a])
        #expect(t.focusedPaneID == a)
        #expect(t.closePane(a) == .removed)
        #expect(t.split == nil)
        #expect(t.closePane(t.id) == .closeTab)
        #expect(t.closePane(c) == .notFound)
    }

    @Test func closingTheTabsOwnPanePromotesAnother() {
        var t = tab()
        let ref = AgentSessionRef(sessionID: "s1", title: "Invented", arguments: [], cwd: "/projects/other")
        t.splitPane(t.id, axis: .horizontal, newPane: TerminalPane(id: a, cwd: "/projects/other", agentSession: ref))
        t.splitPane(a, axis: .vertical, newPane: TerminalPane(id: b, cwd: "/projects/third"))
        t.focusPane(a)
        #expect(t.closePane(t.id) == .promoted(pane: a))
        // `a` now lives on as the tab's own pane, with its folder and Claude session.
        #expect(t.paneIDs == [t.id, b])
        #expect(t.cwd == "/projects/other")
        #expect(t.agentSession == ref)
        #expect(t.focusedPaneID == t.id)
        #expect(t.paneViolations().isEmpty)
        // Last two: the survivor takes over and the split goes away.
        t.focusPane(b)
        #expect(t.closePane(t.id) == .promoted(pane: b))
        #expect(t.split == nil)
        #expect(t.cwd == "/projects/third")
        #expect(t.agentSession == nil)
    }

    @Test func updatePaneWritesTheRightRecord() {
        var t = tab()
        t.splitPane(t.id, axis: .horizontal, newPane: TerminalPane(id: a))
        t.updatePane(t.id) { $0.cwd = "/projects/x" }
        t.updatePane(a) { $0.cwd = "/projects/y" }
        #expect(t.cwd == "/projects/x")
        #expect(t.pane(a)?.cwd == "/projects/y")
    }

    @Test("what you haven't read stays unread: saved, moved, split and closed with its chat") func unreadIsKept() throws {
        let ref = AgentSessionRef(sessionID: "s", title: "T", arguments: ["claude"])
        var t = tab()
        t.agentSession = ref
        #expect(t.unreadChats.isEmpty)
        t.updatePane(t.id) { $0.unread = true }
        #expect(t.unread == true && t.unreadChats == [t.id])
        // Beside another chat, and a terminal that rang, whose shell is new the next time.
        t.splitPane(t.id, axis: .horizontal, newPane: TerminalPane(id: a, agentSession: ref))
        t.splitPane(a, axis: .vertical, newPane: TerminalPane(id: b))
        t.updatePane(b) { $0.unread = true }
        #expect(t.unreadChats == [t.id])
        t.updatePane(a) { $0.unread = true }
        #expect(t.unreadChats == [t.id, a])

        var app = AppLayout(windows: [WindowLayout(tabs: [t]), WindowLayout(tabs: [tab()])])
        app = try JSONDecoder().decode(AppLayout.self, from: JSONEncoder().encode(app))
        #expect(app.windows[0].tabs[0].unreadChats == [t.id, a])
        // To another window, and with a window that's closed and opened again.
        app.move(.tab(t.id), toWindow: app.windows[1].id, at: .atEnd)
        let moved = try #require(app.location(ofPane: a))
        #expect(moved.tab.unreadChats == [t.id, a])
        app.removeWindow(moved.windowID, keep: true)
        #expect(app.reopenClosedWindow() == moved.windowID)
        #expect(app.location(ofPane: a)?.tab.unreadChats == [t.id, a])

        // The pane that takes the tab over keeps its own.
        t.updatePane(t.id) { $0.unread = nil }
        #expect(t.unreadChats == [a])
        t.focusPane(a)
        #expect(t.closePane(t.id) == .promoted(pane: a))
        #expect(t.unread == true && t.unreadChats == [t.id])
        t.updatePane(t.id) { $0.unread = nil }
        // Read, it isn't in the file at all.
        #expect(!String(decoding: try JSONEncoder().encode(TerminalPane(id: a)), as: UTF8.self).contains("unread"))
    }

    @Test func layoutAndRatios() {
        var t = tab()
        t.splitPane(t.id, axis: .horizontal, newPane: TerminalPane(id: a))
        t.splitPane(a, axis: .vertical, newPane: TerminalPane(id: b))
        let rect = PaneRect(x: 0, y: 0, width: 201, height: 101)
        let l = t.paneTree.layout(in: rect, divider: 1)
        #expect(l.panes.map(\.frame) == [PaneRect(x: 0, y: 0, width: 100, height: 101),
                                         PaneRect(x: 101, y: 0, width: 100, height: 50),
                                         PaneRect(x: 101, y: 51, width: 100, height: 50)])
        #expect(l.dividers.map(\.path) == [[], [1]])
        // Dragging the main divider to x = 50.5 gives the left pane a quarter.
        let r = l.dividers[0].ratio(at: 50.5, divider: 1)
        #expect(r == 0.25)
        t.setPaneRatio(r, at: [])
        #expect(t.paneTree.layout(in: rect, divider: 1).panes[0].frame.width == 50)
        // Ratios are clamped so no pane can be dragged shut.
        t.setPaneRatio(0, at: [1])
        guard case .split(_, _, _, let second) = t.paneTree, case .split(_, let ratio, _, _) = second else {
            Issue.record("expected nested split"); return
        }
        #expect(ratio == PaneNode.minRatio)
    }

    @Test func navigation() {
        // [own | a]   with a split into a over b
        //        [b]
        var t = tab()
        t.splitPane(t.id, axis: .horizontal, newPane: TerminalPane(id: a))
        t.splitPane(a, axis: .vertical, newPane: TerminalPane(id: b))
        #expect(t.pane(from: t.id, toward: .right) == a) // both touch it; a is better lined up? equal gap, tie on alignment
        #expect(t.pane(from: b, toward: .left) == t.id)
        #expect(t.pane(from: a, toward: .down) == b)
        #expect(t.pane(from: b, toward: .up) == a)
        #expect(t.pane(from: t.id, toward: .left) == nil)
        #expect(t.pane(from: a, toward: .up) == nil)
        #expect(t.pane(after: b, by: 1) == t.id)
        #expect(t.pane(after: t.id, by: -1) == b)
    }

    @Test func splitSurvivesJSON() throws {
        var t = tab()
        t.splitPane(t.id, axis: .horizontal, newPane: TerminalPane(id: a, cwd: "/projects/demo"))
        t.setPaneRatio(0.3, at: [])
        let w = WindowLayout(tabs: [t])
        let back = try JSONDecoder().decode(WindowLayout.self, from: JSONEncoder().encode(w))
        #expect(back == w)
        #expect(back.faults.isEmpty)
        #expect(back.tab(containingPane: a)?.id == t.id)
        // Layouts saved before panes existed still load.
        let old = #"{"id":"\#(t.id.uuidString)","autoTitle":"zsh"}"#
        #expect(try JSONDecoder().decode(TerminalTab.self, from: Data(old.utf8)).split == nil)
    }
}
