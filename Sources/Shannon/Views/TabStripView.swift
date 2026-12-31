import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ShannonCore
import AtlastKit

extension UTType {
    static let shannonTab = UTType(exportedAs: "com.julienroy.shannon.tab")
    static let shannonGroup = UTType(exportedAs: "com.julienroy.shannon.group")
    static let shannonProject = UTType(exportedAs: "com.julienroy.shannon.project")
}

enum StripMetrics {
    static let height: CGFloat = 36
    /// Enough of a name to know it by; more sessions than fit scroll.
    static let minTabWidth: CGFloat = 116
    static let maxTabWidth: CGFloat = 220
    static let newTabButtonWidth: CGFloat = 32
    static let groupNewTabButtonWidth: CGFloat = 22
}

/// Chrome-style tab strip for one window: group chips, tabs, a "+" per expanded
/// group, a "+" for ungrouped tabs and a trailing area that accepts drops at the end.
struct TabStripView: View {
    let windowID: UUID
    @Bindable var model: AppModel

    var body: some View {
        let window = model.window(windowID)
        let items = window?.stripItems ?? []
        // A split tab grows to fit a segment per pane.
        let tabWeight: (TerminalTab) -> CGFloat = { $0.isSplit ? 1 + 0.75 * CGFloat($0.paneIDs.count - 1) : 1 }
        let totalWeight = items.reduce(CGFloat(0)) { sum, item in
            if case .tab(let t) = item { return sum + tabWeight(t) } else { return sum }
        }

        HStack(spacing: 0) {
            GeometryReader { geo in
                let chipsWidth = items.reduce(CGFloat(0)) { sum, item in
                    guard case .chip(let g, _) = item else { return sum }
                    return sum + 30 + CGFloat(min(g.name.count, 20)) * 7
                        + (g.isCollapsed ? 22 : StripMetrics.groupNewTabButtonWidth)
                }
                let available = geo.size.width - StripMetrics.newTabButtonWidth - chipsWidth - 24
                let tabWidth = min(StripMetrics.maxTabWidth,
                                   max(StripMetrics.minTabWidth, available / max(totalWeight, 1)))

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .bottom, spacing: 2) {
                            ForEach(items) { item in
                                switch item {
                                case .chip(let group, let count):
                                    GroupChipView(windowID: windowID, group: group, tabCount: count, model: model)
                                        .id(group.id)
                                case .tab(let tab):
                                    TabItemView(windowID: windowID, tab: tab,
                                                group: tab.groupID.flatMap { window?.group($0) },
                                                isActive: window?.activeTabID == tab.id,
                                                width: tabWidth * tabWeight(tab), model: model)
                                        // A visible gap where a group ends, so the ungrouped tabs
                                        // after it don't read as members of that group.
                                        .padding(.leading, endsGroupBefore(tab, in: items) ? 10 : 0)
                                        .id(tab.id)
                                    if let g = tab.groupID, let group = window?.group(g), isLastOfGroup(tab, in: items) {
                                        GroupNewTabButton(group: group) { model.newSession(inGroup: g) }
                                    }
                                }
                            }
                            // Follows the last tab; always opens an ungrouped tab at the end.
                            // Groups have their own "+" after their last tab.
                            NewTabButton { model.newTab(in: windowID, nextToActive: false) }
                        }
                        .padding(.leading, 6)
                        .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: .bottomLeading)
                        .background(TrailingDropArea(windowID: windowID, model: model))
                        .animation(.snappy(duration: 0.18), value: items)
                    }
                    .onChange(of: window?.activeTabID) { _, id in
                        if let id { withAnimation { proxy.scrollTo(id) } }
                    }
                    // Less room (a page came beside it, a smaller window): the one you're on stays in view.
                    // Once the change of view has settled, as the tabs have to be laid out in it first.
                    .task(id: geo.size.width) {
                        try? await Task.sleep(for: .milliseconds(280))
                        if !Task.isCancelled, let id = window?.activeTabID { proxy.scrollTo(id) }
                    }
                }
            }
            // Beside the scroll area, not over it, so it needs no background of its own.
        }
        .frame(height: StripMetrics.height)
    }
}

/// True when `tab` is ungrouped and directly follows a group (its last tab or collapsed chip).
private func endsGroupBefore(_ tab: TerminalTab, in items: [StripItem]) -> Bool {
    guard tab.groupID == nil, let i = items.firstIndex(where: { $0.id == tab.id }), i > 0 else { return false }
    switch items[i - 1] {
    case .chip: return true
    case .tab(let prev): return prev.groupID != nil
    }
}

/// True when `tab` is grouped and the next strip item is not a tab of the same group.
private func isLastOfGroup(_ tab: TerminalTab, in items: [StripItem]) -> Bool {
    guard tab.groupID != nil, let i = items.firstIndex(where: { $0.id == tab.id }) else { return false }
    guard i + 1 < items.count, case .tab(let next) = items[i + 1] else { return true }
    return next.groupID != tab.groupID
}

/// Small "+" in the group's color after its last tab: adds a tab to that group.
private struct GroupNewTabButton: View {
    @Environment(\.interfaceScale) private var scale
    let group: TabGroup
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 11 * scale, weight: .semibold))
                .foregroundStyle(group.color.color)
                .frame(width: 18 * scale, height: 18 * scale)
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(group.color.color.opacity(hovering ? 0.2 : 0)))
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help(group.name.isEmpty ? "New session in this group" : "New session in \(group.name)")
        .frame(width: StripMetrics.groupNewTabButtonWidth, height: StripMetrics.height - 4)
    }
}

private struct NewTabButton: View {
    @Environment(\.interfaceScale) private var scale
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 12 * scale, weight: .medium))
                .foregroundStyle(Color(Theme.textMuted))
                .frame(width: 24 * scale, height: 24 * scale)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(hovering ? 1 : 0))
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help("New terminal (⌥⌘T)")
        .frame(width: StripMetrics.newTabButtonWidth, height: StripMetrics.height - 4)
    }
}

/// Empty space right of the tabs: drop target for "end of strip", double-click opens a tab.
private struct TrailingDropArea: View {
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let hinted = model.activeDropHint == DropHint(windowID: windowID, target: .end)
        Rectangle()
            .fill(Color.clear)
            .contentShape(Rectangle())
            .overlay(alignment: .leading) {
                if hinted { DropBar(color: Color(Theme.blue)) }
            }
            .onTapGesture(count: 2) { model.newTab(in: windowID, nextToActive: false) }
            .stripDrop(windowID, model) { _ in .end }
    }
}

/// The vertical insertion marker shown while dragging.
struct DropBar: View {
    @Environment(\.interfaceScale) private var scale
    let color: Color
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.radius).fill(color).frame(width: 3 * scale).padding(.vertical, 5)
    }
}

extension View {
    /// Takes a dragged session or group: `resolve` maps the pointer position to a target.
    func stripDrop(_ windowID: UUID, _ model: AppModel, resolve: @escaping (CGPoint) -> DropTarget?) -> some View {
        onDrop(of: [.shannonTab, .shannonGroup], delegate: StripDropDelegate(windowID: windowID, model: model, resolve: resolve))
    }
}

extension AppModel {
    /// Where what's being dragged would land in this window.
    func dropTarget(in windowID: UUID) -> DropTarget? {
        activeDropHint?.windowID == windowID ? activeDropHint?.target : nil
    }
}

private struct StripDropDelegate: DropDelegate {
    let windowID: UUID
    let model: AppModel
    let resolve: (CGPoint) -> DropTarget?

    func validateDrop(info: DropInfo) -> Bool {
        model.currentDrag != nil && info.hasItemsConforming(to: [.shannonTab, .shannonGroup])
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        // Late updates can arrive after another window already took the drop.
        guard model.currentDrag != nil else {
            if model.dropHint != nil { model.dropHint = nil }
            return DropProposal(operation: .cancel)
        }
        let hint = resolve(info.location).map { DropHint(windowID: windowID, target: $0) }
        if model.dropHint != hint { model.dropHint = hint }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if model.dropHint?.windowID == windowID { model.dropHint = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let payload = model.currentDrag, let target = resolve(info.location) else {
            model.dropHint = nil
            return false
        }
        withAnimation(.snappy(duration: 0.2)) {
            model.performDrop(payload, into: windowID, at: target)
        }
        return true
    }
}
