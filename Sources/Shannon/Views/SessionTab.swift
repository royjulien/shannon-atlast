import AtlastKit
import ShannonCore
import SwiftUI

/// A session in the strip: its O and its name, or those of each of its panes when it's split.
struct SessionTab: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let tab: TerminalTab
    let group: TabGroup?
    let inFront: Bool
    let model: AppModel
    @State private var over = false
    @State private var width: CGFloat = 0

    /// The same as a web tab's.
    private static let shape = RoundedRectangle(cornerRadius: Look.small, style: .continuous)
    private var status: AppModel.PaneStatus { model.status(ofTab: tab) }

    var body: some View {
        inside
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fill)
            .overlay(alignment: .bottom) { underline }
            .clipShape(Self.shape)
            .animation(.easeInOut(duration: 0.2), value: status)
            .marksDrop(side, group?.color.color ?? Color(Theme.accent), out: 2)
            .contentShape(.rect)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onHover { over = $0 }
            // Dragging takes it from under the pointer, which nobody says.
            .onChange(of: model.dragging.thing) { over = false }
            .modifier(Presses(once: { model.select(tab.id) }, twice: { model.renamingTabID = tab.id }))
            .onDrag { model.pickUp(.tab(tab.id)); return Movable.tab(tab.id).carried } preview: { carried }
            .takesDrops(in: windowID, model) { .beside(tab.id, $0.x < width / 2 ? .before : .after) }
            .contextMenu { SessionMenu(tab: tab, windowID: windowID, model: model) }
            // Split, each pane says its own.
            .help(tab.isSplit ? "" : Self.about(tab.displayTitle, model.agent(inTab: tab), tab.pane(tab.focusedPaneID)))
    }

    @ViewBuilder private var inside: some View {
        if model.renamingTabID == tab.id {
            SessionNameField(prompt: "Session name", tab: tab, model: model).padding(.horizontal, 12)
        } else if tab.isSplit {
            HStack(spacing: 0) {
                ForEach(tab.paneIDs, id: \.self) { pane in
                    PanePart(pane: pane, tab: tab, inFront: inFront && tab.focusedPaneID == pane, model: model)
                        .overlay(alignment: .leading) {
                            if pane != tab.paneIDs.first { Rectangle().fill(Color(Theme.hairline)).frame(width: scale).padding(.vertical, 9) }
                        }
                }
            }
            .padding(.horizontal, 3)
        } else {
            let closes = over || inFront
            HStack(spacing: 8) {
                StatusDot(status: status, background: model.hasBackgroundWork(tab))
                StripName(tab.displayTitle, inFront: inFront, status: status)
                if closes { StripClose(help: "Close session (⌘W)", width: 24) { model.requestCloseTab(tab.id) } }
            }
            .padding(.leading, 12)
            .padding(.trailing, closes ? 6 : 12)
        }
    }

    private var fill: AnyShapeStyle {
        if inFront { return AnyShapeStyle(.look(Look.on)) }
        if let group { return AnyShapeStyle(group.color.color.opacity(over ? 0.16 : 0.08)) }
        return AnyShapeStyle(over ? Color(Theme.raised) : .clear)
    }

    /// That it needs you, else its group.
    @ViewBuilder private var underline: some View {
        if let color = status.callsYou ?? group?.color.color.opacity(0.7) {
            Capsule().fill(color).frame(height: 2.5 * scale).padding(.horizontal, 12)
        }
    }

    private var side: DropSpot.Side? {
        if case .beside(tab.id, let side) = model.dragging.spot(in: windowID) { side } else { nil }
    }

    /// Under the pointer while you drag it.
    private var carried: some View {
        Label {
            Text(tab.displayTitle).font(.system(size: 13 * scale, weight: .medium)).foregroundStyle(.look(Look.text)).lineLimit(1)
        } icon: {
            if let group { Circle().fill(group.color.color).frame(width: 8 * scale) }
        }
        .padding(.horizontal, 12)
        .frame(height: 26 * scale)
        .background(.look(Look.on), in: Self.shape)
    }

    /// Everything known of it, a line each, with the pointer on it.
    fileprivate static func about(_ name: String, _ agent: AgentSnapshot?, _ pane: TerminalPane?, _ more: String? = nil) -> String {
        ([name] + (agent?.inWords ?? []) + [pane?.cwd, more].compactMap { $0 }).joined(separator: "\n")
    }
}

/// One pane of a split session. The one you type in is lit; a click goes to it.
private struct PanePart: View {
    let pane: UUID
    let tab: TerminalTab
    let inFront: Bool
    let model: AppModel
    @State private var over = false

    var body: some View {
        let status = model.status(ofPane: pane, in: tab), name = model.title(ofPane: pane, in: tab)
        HStack(spacing: 7) {
            StatusDot(status: status, background: model.hasBackgroundWork(pane: pane))
            StripName(name, inFront: inFront, status: status)
            StripClose(help: "Close this one (⌘W when you’re in it)", width: 20) { model.requestClosePane(pane) }.opacity(over ? 1 : 0)
        }
        .padding(EdgeInsets(top: 0, leading: 9, bottom: 0, trailing: 3))
        .frame(maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(.look(Look.on))
                .opacity(inFront ? 1 : over ? 0.5 : 0).padding(.vertical, 5)
        }
        .contentShape(.rect)
        .onHover { over = $0 }
        .onTapGesture { model.select(pane: pane) }
        .handCursor()
        .help(SessionTab.about(name, model.agents[pane], tab.pane(pane), "Click to go to this pane"))
    }
}

/// White on the one you're in, and in the color of what it wants when it wants you.
private struct StripName: View {
    @Environment(\.interfaceScale) private var scale
    let name: String
    let inFront: Bool
    let status: AppModel.PaneStatus

    init(_ name: String, inFront: Bool, status: AppModel.PaneStatus) {
        (self.name, self.inFront, self.status) = (name, inFront, status)
    }

    var body: some View {
        Text(name).lineLimit(1).font(Theme.ui(13 * scale, inFront ? .medium : .regular))
            .foregroundStyle(status.callsYou ?? Color(inFront ? Theme.text : Theme.textMuted))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StripClose: View {
    @Environment(\.interfaceScale) private var scale
    let help: String
    let width: CGFloat
    let close: () -> Void

    var body: some View {
        Button("Close", systemImage: "xmark", action: close)
            .labelStyle(ClosingMark(width: width * scale, height: 24 * scale, size: 11 * scale))
            .buttonStyle(.pointer)
            .help(help)
    }

    private struct ClosingMark: LabelStyle {
        let width, height, size: CGFloat
        func makeBody(configuration: Configuration) -> some View {
            configuration.icon.font(.system(size: size, weight: .medium)).foregroundStyle(Color(Theme.textFaint))
                .frame(width: width, height: height).contentShape(.rect)
        }
    }
}
