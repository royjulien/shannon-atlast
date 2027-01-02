import Foundation

/// How a split arranges its two children.
public enum SplitAxis: String, Codable, Sendable {
    /// Side by side, divider vertical (Split Right).
    case horizontal
    /// One above the other, divider horizontal (Split Down).
    case vertical
}

/// One terminal inside a tab. The tab's own pane has the tab's id and keeps its
/// fields on `TerminalTab`; the others are stored in `PaneSplit.panes`.
public struct TerminalPane: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var cwd: String?
    public var agentSession: AgentSessionRef?
    public var tmuxSession: TmuxSessionRef?
    /// A file shown in the pane, in an editor over its terminal; nil for a plain terminal.
    public var filePath: String?
    /// The AI started in it by Shannon, when it isn't Claude (Claude is known from its own session).
    public var ai: AIProvider?
    /// Its chat runs in the cloud, not in the terminal.
    public var cloud: CloudChat?
    /// Its chat finished, or asked something, and you haven't looked at it yet: kept, so it's still unread after
    /// Shannon was quit. Nil otherwise.
    public var unread: Bool?

    public init(id: UUID = UUID(), cwd: String? = nil, agentSession: AgentSessionRef? = nil,
                tmuxSession: TmuxSessionRef? = nil, filePath: String? = nil) {
        self.id = id
        self.cwd = cwd
        self.agentSession = agentSession
        self.tmuxSession = tmuxSession
        self.filePath = filePath
    }
}

/// A binary tree of panes. Leaves hold pane ids.
public indirect enum PaneNode: Codable, Hashable, Sendable {
    case leaf(id: UUID)
    /// `ratio` is the first child's share of the space, 0…1.
    case split(axis: SplitAxis, ratio: Double, first: PaneNode, second: PaneNode)

    public static let minRatio = 0.1

    /// Leaf ids, left to right / top to bottom.
    public var paneIDs: [UUID] {
        switch self {
        case .leaf(let id): [id]
        case .split(_, _, let a, let b): a.paneIDs + b.paneIDs
        }
    }

    /// Replaces the leaf `target` with a split of it and `newPane`: the new one second
    /// (right or below), or first (left or above) when `before`.
    func splitting(_ target: UUID, axis: SplitAxis, newPane: UUID, before: Bool = false) -> PaneNode {
        switch self {
        case .leaf(let id):
            guard id == target else { return self }
            let new = PaneNode.leaf(id: newPane)
            return .split(axis: axis, ratio: 0.5, first: before ? new : self, second: before ? self : new)
        case .split(let ax, let r, let a, let b):
            return .split(axis: ax, ratio: r, first: a.splitting(target, axis: axis, newPane: newPane, before: before),
                          second: b.splitting(target, axis: axis, newPane: newPane, before: before))
        }
    }

    /// The tree without leaf `target` (its sibling takes the parent's place); nil if it was the only leaf.
    func removing(_ target: UUID) -> PaneNode? {
        switch self {
        case .leaf(let id):
            return id == target ? nil : self
        case .split(let ax, let r, let a, let b):
            guard let a2 = a.removing(target) else { return b }
            guard let b2 = b.removing(target) else { return a2 }
            return .split(axis: ax, ratio: r, first: a2, second: b2)
        }
    }

    func renaming(_ old: UUID, to new: UUID) -> PaneNode {
        switch self {
        case .leaf(let id): .leaf(id: id == old ? new : id)
        case .split(let ax, let r, let a, let b):
            .split(axis: ax, ratio: r, first: a.renaming(old, to: new), second: b.renaming(old, to: new))
        }
    }

    /// The path of the split that holds the leaf `id` as one of its two children.
    public func pathToSplit(holding id: UUID) -> [Int]? {
        guard case .split(_, _, let a, let b) = self else { return nil }
        if a == .leaf(id: id) || b == .leaf(id: id) { return [] }
        if let p = a.pathToSplit(holding: id) { return [0] + p }
        if let p = b.pathToSplit(holding: id) { return [1] + p }
        return nil
    }

    /// Sets the ratio of the split at `path` (0 = first child, 1 = second, from the root).
    func settingRatio(_ ratio: Double, at path: [Int]) -> PaneNode {
        guard case .split(let ax, let r, let a, let b) = self else { return self }
        guard let step = path.first else {
            return .split(axis: ax, ratio: min(max(ratio, Self.minRatio), 1 - Self.minRatio), first: a, second: b)
        }
        let rest = Array(path.dropFirst())
        return step == 0
            ? .split(axis: ax, ratio: r, first: a.settingRatio(ratio, at: rest), second: b)
            : .split(axis: ax, ratio: r, first: a, second: b.settingRatio(ratio, at: rest))
    }

    // MARK: - Geometry

    /// Pane frames and the dividers between them, in `rect` (y grows downwards).
    public func layout(in rect: PaneRect, divider: Double) -> PaneLayout {
        var out = PaneLayout()
        place(in: rect, divider: divider, path: [], into: &out)
        return out
    }

    private func place(in rect: PaneRect, divider: Double, path: [Int], into out: inout PaneLayout) {
        switch self {
        case .leaf(let id):
            out.panes.append(.init(id: id, frame: rect))
        case .split(let axis, let ratio, let a, let b):
            let (r1, gap, r2) = rect.divided(axis: axis, ratio: ratio, divider: divider)
            out.dividers.append(.init(path: path, axis: axis, frame: gap, container: rect))
            a.place(in: r1, divider: divider, path: path + [0], into: &out)
            b.place(in: r2, divider: divider, path: path + [1], into: &out)
        }
    }
}

/// A plain rect (Core stays free of CoreGraphics). y grows downwards.
public struct PaneRect: Codable, Hashable, Sendable {
    public var x, y: Double
    public var width, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        (self.x, self.y) = (x, y)
        (self.width, self.height) = (width, height)
    }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    func divided(axis: SplitAxis, ratio: Double, divider: Double) -> (PaneRect, PaneRect, PaneRect) {
        switch axis {
        case .horizontal:
            let w1 = ((width - divider) * ratio).rounded()
            let w2 = max(0, width - divider - w1)
            return (PaneRect(x: x, y: y, width: max(0, w1), height: height),
                    PaneRect(x: x + w1, y: y, width: divider, height: height),
                    PaneRect(x: x + w1 + divider, y: y, width: w2, height: height))
        case .vertical:
            let h1 = ((height - divider) * ratio).rounded()
            let h2 = max(0, height - divider - h1)
            return (PaneRect(x: x, y: y, width: width, height: max(0, h1)),
                    PaneRect(x: x, y: y + h1, width: width, height: divider),
                    PaneRect(x: x, y: y + h1 + divider, width: width, height: h2))
        }
    }
}

public struct PaneLayout: Hashable, Sendable {
    public struct Pane: Hashable, Sendable {
        public let id: UUID
        public let frame: PaneRect
    }
    public struct Divider: Hashable, Sendable {
        /// Which split this divider resizes (see `PaneNode.settingRatio`).
        public let path: [Int]
        public let axis: SplitAxis
        public let frame: PaneRect
        /// The split's whole area, to turn a drag position into a ratio.
        public let container: PaneRect

        /// The ratio that puts the divider's middle at `point` (along the split's axis).
        public func ratio(at point: Double, divider: Double) -> Double {
            let (start, length) = axis == .horizontal ? (container.x, container.width) : (container.y, container.height)
            guard length > divider else { return 0.5 }
            return (point - start - divider / 2) / (length - divider)
        }
    }
    public var panes: [Pane] = []
    public var dividers: [Divider] = []
    public init() {}
}

public enum PaneDirection: Sendable {
    case left, right, up, down

    /// Splitting toward this side: the axis, and whether the new pane comes first.
    public var split: (axis: SplitAxis, before: Bool) {
        switch self {
        case .left: (.horizontal, true)
        case .right: (.horizontal, false)
        case .up: (.vertical, true)
        case .down: (.vertical, false)
        }
    }
}

/// A tab's split panes, beyond the tab's own.
public struct PaneSplit: Codable, Hashable, Sendable {
    public var root: PaneNode
    /// Every pane but the tab's own (whose id is the tab's).
    public var panes: [TerminalPane]
    public var focusedPaneID: UUID

    public init(root: PaneNode, panes: [TerminalPane], focusedPaneID: UUID) {
        self.root = root
        self.panes = panes
        self.focusedPaneID = focusedPaneID
    }
}

/// What closing a pane did to its tab.
public enum PaneClosing: Equatable, Sendable {
    /// It was the tab's only pane: close the tab instead.
    case closeTab
    case removed
    /// The tab's own pane closed and `pane` took over the tab's id (re-key its session).
    case promoted(pane: UUID)
    case notFound
}

extension TerminalTab {
    public var isSplit: Bool { split != nil }

    /// Panes in reading order. Just the tab's own when it isn't split.
    public var paneIDs: [UUID] { split?.root.paneIDs ?? [id] }

    public var focusedPaneID: UUID { split?.focusedPaneID ?? id }

    public var paneTree: PaneNode { split?.root ?? .leaf(id: id) }

    public func pane(_ paneID: UUID) -> TerminalPane? {
        if paneID == id {
            var own = TerminalPane(id: id, cwd: cwd, agentSession: agentSession, tmuxSession: tmuxSession, filePath: filePath)
            own.ai = ai
            own.cloud = cloud
            own.unread = unread
            return own
        }
        return split?.panes.first { $0.id == paneID }
    }

    public var panes: [TerminalPane] { paneIDs.compactMap(pane) }

    /// The chats in it that were unread when it was saved. A bell in a plain terminal isn't one: its shell is new.
    public var unreadChats: [UUID] {
        panes.filter { $0.unread == true && ($0.agentSession != nil || $0.tmuxSession != nil || $0.cloud != nil) }.map(\.id)
    }

    public mutating func updatePane(_ paneID: UUID, _ change: (inout TerminalPane) -> Void) {
        guard var p = pane(paneID) else { return }
        change(&p)
        if paneID == id {
            cwd = p.cwd; agentSession = p.agentSession; tmuxSession = p.tmuxSession; filePath = p.filePath; ai = p.ai; cloud = p.cloud; unread = p.unread
        } else if let i = split?.panes.firstIndex(where: { $0.id == paneID }) {
            split?.panes[i] = p
        }
    }

    /// Splits `paneID` in two; the new pane goes right of (or below) it, or left of (above)
    /// it when `before`, and takes focus.
    public mutating func splitPane(_ paneID: UUID, axis: SplitAxis, newPane: TerminalPane, before: Bool = false) {
        guard paneIDs.contains(paneID), pane(newPane.id) == nil else { return }
        let root = paneTree.splitting(paneID, axis: axis, newPane: newPane.id, before: before)
        split = PaneSplit(root: root, panes: (split?.panes ?? []) + [newPane], focusedPaneID: newPane.id)
    }

    /// Removes a pane. Focus moves to the pane that took its place.
    public mutating func closePane(_ paneID: UUID) -> PaneClosing {
        guard let s = split else { return paneID == id ? .closeTab : .notFound }
        guard s.root.paneIDs.contains(paneID), var root = s.root.removing(paneID) else { return .notFound }
        let order = s.root.paneIDs
        let i = order.firstIndex(of: paneID)!
        var focus = s.focusedPaneID == paneID ? order[i > 0 ? i - 1 : 1] : s.focusedPaneID
        var panes = s.panes.filter { $0.id != paneID }
        var result = PaneClosing.removed
        if paneID == id {
            // The tab keeps its id (sessions, groups and the strip know it by that): the
            // pane that took the closed one's place inherits it.
            let heir = focus
            guard let p = panes.first(where: { $0.id == heir }) else { return .notFound }
            panes.removeAll { $0.id == heir }
            cwd = p.cwd; agentSession = p.agentSession; tmuxSession = p.tmuxSession; filePath = p.filePath; ai = p.ai; cloud = p.cloud; unread = p.unread
            root = root.renaming(heir, to: id)
            focus = id
            result = .promoted(pane: heir)
        }
        split = root.paneIDs.count > 1 ? PaneSplit(root: root, panes: panes, focusedPaneID: focus) : nil
        return result
    }

    public mutating func focusPane(_ paneID: UUID) {
        guard split != nil, paneIDs.contains(paneID) else { return }
        split?.focusedPaneID = paneID
    }

    public mutating func setPaneRatio(_ ratio: Double, at path: [Int]) {
        let root = paneTree.settingRatio(ratio, at: path)
        split?.root = root
    }

    /// The next (or previous) pane in reading order, wrapping around.
    public func pane(after paneID: UUID, by offset: Int) -> UUID? {
        let ids = paneIDs
        guard ids.count > 1, let i = ids.firstIndex(of: paneID) else { return nil }
        return ids[((i + offset) % ids.count + ids.count) % ids.count]
    }

    /// The pane next to `paneID` in a direction: of those beyond its edge that overlap
    /// it, the nearest, then the one best lined up with it.
    public func pane(from paneID: UUID, toward direction: PaneDirection) -> UUID? {
        let frames = paneTree.layout(in: PaneRect(x: 0, y: 0, width: 1000, height: 1000), divider: 0).panes
        guard let from = frames.first(where: { $0.id == paneID })?.frame else { return nil }
        let eps = 0.5
        let candidates = frames.filter { $0.id != paneID }.compactMap { p -> (UUID, Double, Double)? in
            let f = p.frame
            switch direction {
            case .left, .right:
                guard f.y < from.maxY - eps, f.maxY > from.y + eps else { return nil }
                let gap = direction == .left ? from.x - f.maxX : f.x - from.maxX
                return gap > -eps ? (p.id, gap, abs(f.midY - from.midY)) : nil
            case .up, .down:
                guard f.x < from.maxX - eps, f.maxX > from.x + eps else { return nil }
                let gap = direction == .up ? from.y - f.maxY : f.y - from.maxY
                return gap > -eps ? (p.id, gap, abs(f.midX - from.midX)) : nil
            }
        }
        return candidates.min { ($0.1, $0.2) < ($1.1, $1.2) }?.0
    }

    /// Problems with the split; empty when healthy.
    public func paneViolations() -> [String] {
        guard let s = split else { return [] }
        var out: [String] = []
        let ids = s.root.paneIDs
        if Set(ids).count != ids.count { out.append("tab \(id): duplicate pane ids") }
        if ids.count < 2 { out.append("tab \(id): split with fewer than two panes") }
        if !ids.contains(id) { out.append("tab \(id): own pane missing from split") }
        if Set(ids.filter { $0 != id }) != Set(s.panes.map(\.id)) || s.panes.count != ids.count - 1 {
            out.append("tab \(id): pane records don't match the tree")
        }
        if !ids.contains(s.focusedPaneID) { out.append("tab \(id): focused pane missing") }
        return out
    }
}
