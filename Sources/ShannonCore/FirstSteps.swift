import CoreGraphics
import Foundation

/// What's left to do in a new Shannon, as the list in the sidebar shows it (GettingStarted). Something done once
/// stays done: closing a chat or taking a project out doesn't undo it.
public struct FirstSteps: Equatable, Sendable {
    public enum Step: String, CaseIterable, Sendable {
        /// An AI your chats can start with; your old browser's things; a project; a page opened by an AI; two chats
        /// at once.
        case ai, browser, project, page, two
    }

    public private(set) var done: Set<Step>
    public init(done: Set<Step> = []) { self.done = done }
    public init(saved: [String]) { done = Set(saved.compactMap(Step.init(rawValue:))) }
    public var saved: [String] { Step.allCases.filter(done.contains).map(\.rawValue) }

    /// Takes in what's true now. Whether that did something new.
    @discardableResult
    public mutating func look(_ now: Set<Step>) -> Bool {
        let before = done
        done.formUnion(now)
        return done != before
    }

    /// The steps for an AI: one that can't open pages isn't asked to.
    public static func listed(opensSites: Bool) -> [Step] { Step.allCases.filter { opensSites || $0 != .page } }
    public func count(of steps: [Step]) -> Int { steps.count(where: done.contains) }
    public func all(of steps: [Step]) -> Bool { steps.allSatisfy(done.contains) }

    /// The AI the first step suggests until you pick one: the first that's ready, else the first that's on the Mac.
    public static func suggested(ready: Set<AIProvider>, installed: Set<AIProvider>) -> AIProvider {
        AIProvider.allCases.first(where: ready.contains) ?? AIProvider.allCases.first(where: installed.contains) ?? .claude
    }
}

/// Where a card goes that points at something in the window (Tour.swift), and where on its edge the pointer is.
/// In the window's own terms: from its top left, down.
public enum TourPlacement {
    /// The side of what it points at that the card is on.
    public enum Side: Sendable, CaseIterable { case below, right, above, left }
    public struct Place: Equatable, Sendable {
        public var frame: CGRect
        public var side: Side
        /// How far along the card's edge, from its left or its top, the pointer's tip is.
        public var pointer: CGFloat
    }

    /// The first side with room, `first` tried before the others. With room on none, below, and moved into the window.
    public static func place(_ size: CGSize, at target: CGRect, in room: CGSize, first: Side = .below, gap: CGFloat = 14, margin: CGFloat = 12, corner: CGFloat = 26) -> Place {
        func frame(_ side: Side) -> CGRect {
            switch side {
            case .below: CGRect(x: target.midX - size.width / 2, y: target.maxY + gap, width: size.width, height: size.height)
            case .above: CGRect(x: target.midX - size.width / 2, y: target.minY - gap - size.height, width: size.width, height: size.height)
            case .right: CGRect(x: target.maxX + gap, y: target.midY - size.height / 2, width: size.width, height: size.height)
            case .left: CGRect(x: target.minX - gap - size.width, y: target.midY - size.height / 2, width: size.width, height: size.height)
            }
        }
        func fits(_ side: Side) -> Bool {
            let f = frame(side)
            return switch side {
            case .below: f.maxY <= room.height - margin
            case .above: f.minY >= margin
            case .right: f.maxX <= room.width - margin
            case .left: f.minX >= margin
            }
        }
        let side = ([first] + Side.allCases).first(where: fits) ?? .below
        var f = frame(side)
        f.origin.x = max(margin, min(f.minX, room.width - margin - size.width))
        f.origin.y = max(margin, min(f.minY, room.height - margin - size.height))
        let along = side == .below || side == .above
        let length = along ? size.width : size.height
        let tip = along ? target.midX - f.minX : target.midY - f.minY
        return Place(frame: f, side: side, pointer: max(corner, min(tip, length - corner)))
    }
}
