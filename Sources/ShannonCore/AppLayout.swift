import Foundation

/// Everything that comes back when Shannon opens again: its windows, those you closed lately, and your projects.
public struct AppLayout: Hashable, Sendable {
    /// How many closed windows can be opened again.
    public static let closedWindowsKept = 10

    public var windows: [WindowLayout]
    /// The last one closed is last.
    public private(set) var closedWindows: [WindowLayout]
    /// In the sidebar's order. Nil when saved before there were projects: the app makes them from the chats' folders.
    public var projects: [Project]?

    public init(windows: [WindowLayout] = []) {
        self.windows = windows
        closedWindows = []
    }

    // MARK: - Finding

    private func place(of id: UUID) -> Int? { windows.firstIndex { $0.id == id } }

    public func window(_ id: UUID) -> WindowLayout? { place(of: id).map { windows[$0] } }

    /// The window that has a chat or a group.
    public func window(with thing: Movable) -> WindowLayout? {
        windows.first {
            switch thing {
            case .tab(let id): $0.tab(id) != nil
            case .group(let id): $0.group(id) != nil
            }
        }
    }

    /// The window and the chat a pane is in (a chat's own pane has the chat's id).
    public func location(ofPane pane: UUID) -> (windowID: UUID, tab: TerminalTab)? {
        windows.lazy.compactMap { window in window.tab(containingPane: pane).map { (window.id, $0) } }.first
    }

    // MARK: - Windows

    public mutating func update(_ window: UUID, _ change: (inout WindowLayout) -> Void) {
        if let i = place(of: window) { change(&windows[i]) }
    }

    /// Closed ones too: for what happens to a project.
    public mutating func updateAllWindows(_ change: (inout WindowLayout) -> Void) {
        windows.indices.forEach { change(&windows[$0]) }
        closedWindows.indices.forEach { change(&closedWindows[$0]) }
    }

    /// Takes a window away. `keep`: you closed it, and may want it back; one without chats has nothing to bring back.
    public mutating func removeWindow(_ id: UUID, keep: Bool = false) {
        guard let i = place(of: id) else { return }
        let gone = windows.remove(at: i)
        if keep, !gone.isEmpty { closedWindows = (closedWindows + [gone]).suffix(Self.closedWindowsKept) }
    }

    /// Opens the window closed last, and says which it is.
    public mutating func reopenClosedWindow() -> UUID? {
        guard let window = closedWindows.popLast() else { return nil }
        windows.append(window)
        return window.id
    }

    /// Without the closed windows that have no chats: what's worth writing down.
    var withoutEmptyClosed: AppLayout {
        var kept = self
        kept.closedWindows.removeAll(where: \.isEmpty)
        return kept
    }

    // MARK: - From one window to another

    /// Moves a chat or a group, in its window or to another. The window it left, if that has no chats any more: it
    /// should close.
    @discardableResult
    public mutating func move(_ thing: Movable, toWindow target: UUID, at spot: DropSpot) -> UUID? {
        guard let source = window(with: thing)?.id, place(of: target) != nil else { return nil }
        guard source == target else { return handOver(thing, from: source, to: target, at: spot) }
        update(target) {
            switch thing {
            case .tab(let id): $0.move(tab: id, to: spot); $0.select(id)
            case .group(let id): $0.moveGroup(id, to: spot)
            }
        }
        return nil
    }

    /// Gives a chat or a group a window of its own, with the chats linked under it. Not a window's only one: it has one.
    public mutating func detach(_ thing: Movable, frame: WindowFrame? = nil) -> (window: UUID, emptied: UUID?)? {
        guard let source = window(with: thing) else { return nil }
        if case .tab(let id) = thing, source.tabs.count == 1 + source.helpers(of: id).count { return nil }
        let new = WindowLayout(frame: frame)
        windows.append(new)
        return (new.id, handOver(thing, from: source.id, to: new.id, at: .atEnd))
    }

    private mutating func handOver(_ thing: Movable, from source: UUID, to target: UUID, at spot: DropSpot) -> UUID? {
        guard let from = place(of: source), let to = place(of: target) else { return nil }
        switch thing {
        case .tab(let id):
            guard let (tab, helpers) = windows[from].takeOut(thread: id) else { return nil }
            windows[to].insert(tab, with: helpers, at: spot)
        case .group(let id):
            guard let (group, tabs) = windows[from].takeOut(group: id) else { return nil }
            windows[to].insert(group, with: tabs, at: spot)
        }
        return windows[from].isEmpty ? source : nil
    }

    // MARK: - Projects

    public func project(_ id: UUID) -> Project? { projects?.first { $0.id == id } }

    /// Puts a project before another in the sidebar, or after it.
    public mutating func moveProject(_ id: UUID, nextTo other: UUID, after: Bool) {
        guard id != other, let moved = project(id), var rest = projects?.filter({ $0.id != id }),
              let at = rest.firstIndex(where: { $0.id == other }) else { return }
        rest.insert(moved, at: after ? at + 1 : at)
        projects = rest
    }
}

extension AppLayout: Codable {
    private enum Key: CodingKey { case version, windows, closedWindows, projects }
    /// How the file is laid out, for a later Shannon that lays it out otherwise.
    private static let format = 1

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: Key.self)
        _ = try saved.decode(Int.self, forKey: .version)
        windows = try saved.decode([WindowLayout].self, forKey: .windows)
        closedWindows = try saved.decodeIfPresent([WindowLayout].self, forKey: .closedWindows) ?? [] // not in the oldest files
        projects = try saved.decodeIfPresent([Project].self, forKey: .projects)
    }

    public func encode(to encoder: Encoder) throws {
        var out = encoder.container(keyedBy: Key.self)
        try out.encode(Self.format, forKey: .version)
        try out.encode(windows, forKey: .windows)
        try out.encode(closedWindows, forKey: .closedWindows)
        try out.encodeIfPresent(projects, forKey: .projects)
    }
}
