import Foundation

/// The colors a group or a project can have. Saved by name.
public enum GroupColor: String, Codable, Sendable {
    /// The pickers' two rows: light shades, then deep ones, which take white text.
    public static let light: [GroupColor] = [.grey, .blue, .red, .yellow, .green, .pink, .purple, .cyan, .orange]
    public static let deep: [GroupColor] = [.slate, .navy, .crimson, .rust, .forest, .plum, .indigo, .teal, .brown]

    case blue, brown, crimson, cyan, forest, green, grey, indigo, navy, orange, pink, plum, purple, red, rust, slate, teal, yellow

    public var isDeep: Bool { Self.deep.contains(self) }
    public var displayName: String { rawValue.capitalized }

    /// The next group's: the first that none of these has, and once they all do, around again.
    static func unused(by groups: [TabGroup]) -> GroupColor {
        let order = [.blue, .red, .yellow, .green, .pink, .purple, .cyan, .orange, .grey] + deep, taken = Set(groups.map(\.color))
        return order.first { !taken.contains($0) } ?? order[groups.count % order.count]
    }
}

/// Chats kept together under a name and a color.
public struct TabGroup: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var color: GroupColor
    /// Folded to its name.
    public var isCollapsed = false

    public init(name: String = "", color: GroupColor) {
        id = UUID()
        (self.name, self.color) = (name, color)
    }
}
