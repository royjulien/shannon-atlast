import AtlastKit
import ShannonCore
import SwiftUI
import UniformTypeIdentifiers

/// What Shannon drags inside its own windows, for macOS to tell apart from files and text (declared in Info.plist).
extension UTType {
    static let shannonTab = Self.own("tab"), shannonGroup = Self.own("group"), shannonProject = Self.own("project")

    private static func own(_ kind: String) -> UTType { UTType(exportedAs: "com.julienroy.shannon." + kind) }
}

extension NSItemProvider {
    /// Only says what kind of thing it is: which one, the model knows (`Dragging`).
    convenience init(shannon kind: UTType, _ id: UUID) {
        self.init(item: id.uuidString as NSString, typeIdentifier: kind.identifier)
    }
}

extension Movable {
    var carried: NSItemProvider {
        switch self {
        case .tab(let id): NSItemProvider(shannon: .shannonTab, id)
        case .group(let id): NSItemProvider(shannon: .shannonGroup, id)
        }
    }
}

extension View {
    /// A chat or a group can be put down here. `spot` says where it would go, for a place in this view; nil where it can't.
    func takesDrops(in window: UUID, _ model: AppModel, spot: @escaping (CGPoint) -> DropSpot?) -> some View {
        onDrop(of: [.shannonTab, .shannonGroup], delegate: Landing(window: window, model: model, spot: spot))
    }
}

private struct Landing: DropDelegate {
    let window: UUID
    let model: AppModel
    let spot: (CGPoint) -> DropSpot?

    func validateDrop(info _: DropInfo) -> Bool { model.dragging.thing != nil }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let carried = model.dragging.hover(at: spot(info.location), in: window)
        return DropProposal(operation: carried ? .move : .cancel)
    }

    func dropExited(info _: DropInfo) { model.dragging.leave(window) }

    func performDrop(info: DropInfo) -> Bool {
        guard let spot = spot(info.location) else {
            model.dragging.leave(window)
            return false
        }
        return withAnimation(.snappy(duration: 0.2)) { model.drop(in: window, at: spot) }
    }
}

extension View {
    /// The line at one of this view's sides, in the strip, where what you're dragging would go in.
    func marksDrop(_ side: DropSpot.Side?, _ color: Color, out: CGFloat = 0) -> some View {
        overlay(alignment: side == .after ? .trailing : .leading) {
            if let side { DropMark(color: color).offset(x: side == .after ? out : -out) }
        }
    }
}

private struct DropMark: View {
    @Environment(\.interfaceScale) private var scale
    let color: Color

    var body: some View {
        Capsule().fill(color).frame(width: 3 * scale).padding(.vertical, 5)
    }
}
