import Foundation

/// Every window in the app. Owns cross-window moves.
public struct AppLayout: Codable, Hashable, Sendable {
    public static let currentVersion = 1

    /// Windows kept after the user closed them, most recent last, so they can be
    /// reopened (and closing the last window doesn't throw the layout away).
    public static let closedWindowLimit = 10

    public var version: Int
    public var windows: [WindowLayout]
    public var closedWindows: [WindowLayout]
    /// Projects, in sidebar order. Nil in a layout saved before projects existed (the app
    /// then makes them from the tabs' folders).
    public var projects: [Project]?

    public init(windows: [WindowLayout] = [], closedWindows: [WindowLayout] = []) {
        self.version = Self.currentVersion
        self.windows = windows
        self.closedWindows = closedWindows
    }

    private enum CodingKeys: String, CodingKey { case version, windows, closedWindows, projects }

    // `closedWindows` is optional so layouts saved before it existed still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try c.decode(Int.self, forKey: .version)
        self.windows = try c.decode([WindowLayout].self, forKey: .windows)
        self.closedWindows = try c.decodeIfPresent([WindowLayout].self, forKey: .closedWindows) ?? []
        self.projects = try c.decodeIfPresent([Project].self, forKey: .projects)
    }

    public func project(_ id: UUID) -> Project? { projects?.first { $0.id == id } }

    /// Moves a project next to another in the sidebar's order: before it, or after it.
    public mutating func moveProject(_ id: UUID, nextTo target: UUID, after: Bool) {
        guard id != target, var list = projects, let from = list.firstIndex(where: { $0.id == id }) else { return }
        let project = list.remove(at: from)
        guard let to = list.firstIndex(where: { $0.id == target }) else { return }
        list.insert(project, at: after ? to + 1 : to)
        projects = list
    }

    /// Every window, open or closed: for changes to projects.
    public mutating func updateAllWindows(_ change: (inout WindowLayout) -> Void) {
        for i in windows.indices { change(&windows[i]) }
        for i in closedWindows.indices { change(&closedWindows[i]) }
    }

    public func windowIndex(_ id: UUID) -> Int? { windows.firstIndex { $0.id == id } }
    public func window(_ id: UUID) -> WindowLayout? { windows.first { $0.id == id } }

    public func windowID(containingTab tabID: UUID) -> UUID? {
        windows.first { $0.tab(tabID) != nil }?.id
    }

    /// The window and tab a pane is in (a tab's own pane has the tab's id).
    public func location(ofPane paneID: UUID) -> (windowID: UUID, tab: TerminalTab)? {
        for w in windows { if let t = w.tab(containingPane: paneID) { return (w.id, t) } }
        return nil
    }

    public func windowID(containingGroup groupID: UUID) -> UUID? {
        windows.first { $0.group(groupID) != nil }?.id
    }

    public mutating func update(_ windowID: UUID, _ change: (inout WindowLayout) -> Void) {
        guard let i = windowIndex(windowID) else { return }
        change(&windows[i])
    }

    /// Moves a tab anywhere: same window or another. Returns the source window id
    /// when that window became empty (the caller should close it).
    @discardableResult
    public mutating func moveTab(_ tabID: UUID, toWindow dest: UUID, at target: DropTarget) -> UUID? {
        guard let src = windowID(containingTab: tabID), let di = windowIndex(dest) else { return nil }
        if src == dest {
            windows[di].move(tab: tabID, to: target)
            windows[di].select(tabID)
            return nil
        }
        guard let si = windowIndex(src), let (tab, helpers) = windows[si].extractThread(tabID) else { return nil }
        windows[di].insert(tab, with: helpers, at: target, select: true)
        return windows[si].isEmpty ? src : nil
    }

    /// Moves a whole group anywhere. Returns the emptied source window id, if any.
    @discardableResult
    public mutating func moveGroup(_ groupID: UUID, toWindow dest: UUID, at target: DropTarget) -> UUID? {
        guard let src = windowID(containingGroup: groupID), let di = windowIndex(dest) else { return nil }
        if src == dest {
            windows[di].moveGroup(groupID, to: target)
            return nil
        }
        guard let si = windowIndex(src), let (g, members) = windows[si].extractGroup(groupID) else { return nil }
        windows[di].insertGroup(g, tabs: members, at: target, select: true)
        return windows[si].isEmpty ? src : nil
    }

    /// Detaches a tab into a new window (appended to `windows`). Returns the new
    /// window id and, if the source became empty, its id.
    public mutating func detachTab(_ tabID: UUID, frame: WindowFrame? = nil) -> (newWindow: UUID, emptied: UUID?)? {
        guard let src = windowID(containingTab: tabID), let si = windowIndex(src),
              windows[si].tabs.count > 1 + windows[si].helpers(of: tabID).count,
              let (tab, helpers) = windows[si].extractThread(tabID) else { return nil }
        var w = WindowLayout(frame: frame)
        w.insert(tab, with: helpers, at: .end)
        windows.append(w)
        return (w.id, windows[si].isEmpty ? src : nil)
    }

    /// Detaches a whole group into a new window.
    public mutating func detachGroup(_ groupID: UUID, frame: WindowFrame? = nil) -> (newWindow: UUID, emptied: UUID?)? {
        guard let src = windowID(containingGroup: groupID), let si = windowIndex(src),
              let (g, members) = windows[si].extractGroup(groupID) else { return nil }
        var w = WindowLayout(frame: frame)
        w.insertGroup(g, tabs: members, at: .end, select: true)
        windows.append(w)
        return (w.id, windows[si].isEmpty ? src : nil)
    }

    public mutating func removeWindow(_ id: UUID) {
        windows.removeAll { $0.id == id }
    }

    /// Removes a window the user closed, keeping it for `reopenClosedWindow()`.
    public mutating func closeWindow(_ id: UUID) {
        guard let i = windowIndex(id) else { return }
        let w = windows.remove(at: i)
        guard !w.isEmpty else { return }
        closedWindows.append(w)
        if closedWindows.count > Self.closedWindowLimit { closedWindows.removeFirst() }
    }

    /// Brings back the most recently closed window. Returns its id.
    public mutating func reopenClosedWindow() -> UUID? {
        guard let w = closedWindows.popLast() else { return nil }
        windows.append(w)
        return w.id
    }
}
