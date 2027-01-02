import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

extension WindowStage.Place {
    var title: String {
        switch self {
        case .library: "Library"
        case .videos: "Videos"
        case .design: "Design"
        case .scheduled: "Scheduled"
        case .plugins: "Plugins"
        }
    }

    var symbol: String {
        switch self {
        case .library: "books.vertical"
        case .videos: "film"
        case .design: "pencil"
        case .scheduled: "clock"
        case .plugins: "powerplug"
        }
    }

    /// What it's for, in the sidebar's tooltip.
    var help: String {
        switch self {
        case .library: "Pages, designs and docs Claude made"
        case .videos: "Videos your chats made"
        case .design: "Ask Claude to design something"
        case .scheduled: "What Claude does on a schedule"
        case .plugins: "Skills and tools for Claude"
        }
    }
}

/// Marks a place's own views: the keyboard may stay in them (AppModel.isInPlace).
enum PlaceKeys {
    static let identifier = "shannon.place"
}

/// A place from the sidebar over the window's chat and page, which stay as they were underneath.
struct PlaceView: View {
    let windowID: UUID
    let place: WindowStage.Place
    let model: AppModel

    var body: some View {
        Group {
            if let viewed = model.viewing[windowID], place == .library || place == .design {
                MadeViewer(viewed: viewed, place: place, windowID: windowID, model: model)
            } else {
                pages
            }
        }
        .animation(.snappy(duration: 0.18), value: model.viewing[windowID] == nil && model.watching[windowID] == nil)
        .background(PlaceMarker())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Without the sidebar there's no session to click: a way back, at the end of the place's bar.
        .environment(\.leavePlace, model.tabsOnLeft ? nil : LeavePlace { withAnimation(.snappy(duration: 0.18)) { model.leavePlace(in: windowID) } })
        .background(.look(Look.card))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(place.title)
    }

    @ViewBuilder private var pages: some View {
        switch place {
        case .library: LibraryPage(windowID: windowID, model: model)
        case .videos:
            // The player goes over the list, which stays where you had scrolled it.
            let video = model.watching[windowID]
            VideosPage(windowID: windowID, model: model).accessibilityHidden(video != nil)
                .overlay { if let video { VideoViewer(video: video, windowID: windowID, model: model).background(.look(Look.card)) } }
        case .design: DesignPage(windowID: windowID, model: model)
        case .scheduled: ScheduledPage(windowID: windowID, model: model)
        case .plugins: PluginsPage(windowID: windowID, model: model)
        }
    }
}

/// Names the place's AppKit view, so its fields count as the place's.
struct PlaceMarker: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.identifier = NSUserInterfaceItemIdentifier(PlaceKeys.identifier)
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// What closes a place, when nothing else on screen does.
struct LeavePlace { let act: () -> Void }

extension EnvironmentValues {
    @Entry var leavePlace: LeavePlace?
}

// MARK: - The parts every place has

/// A place's page: a bar like every card's, with its name and what you do there, and its content under it.
struct PlacePage<Content: View, Actions: View>: View {
    let title: String
    /// What it's for, over the content.
    var intro: String?
    /// The AI this place is about, when you use several: Design, Plugins and the Library are Claude's.
    var ai: AIProvider?
    /// Lists stay narrow enough to read across; pictures use all the room.
    var width: CGFloat = .infinity
    @ViewBuilder let actions: Actions
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            PlaceBar(title: title, ai: ai) { actions }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 20) {
                    if let intro { Text(intro).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true) }
                    content
                }
                .frame(maxWidth: width, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .padding(.bottom, 40)
            }
        }
    }
}

struct PlaceBar<Actions: View>: View {
    let title: String
    var ai: AIProvider?
    @ViewBuilder let actions: Actions
    @Environment(\.leavePlace) private var leave

    var body: some View {
        HStack(spacing: 8) {
            Text(title).title(Look.dialog).foregroundStyle(.look(Look.text)).lineLimit(1).accessibilityAddTraits(.isHeader)
            if let ai, AIAccounts.shared.added.count > 1 {
                HStack(spacing: 6) {
                    AIBadge(ai: ai, size: 16)
                    Text(ai.name).font(Look.body).foregroundStyle(.look(Look.muted))
                }
                .padding(.leading, 2)
                .help("\(title) works with \(ai.name)")
            }
            Spacer(minLength: 12)
            actions
            if let leave { LookIcon("xmark", "Back to your session", keys: "⌘W", size: 13, action: leave.act) }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 44)
        // Its empty part still moves the window, as a title bar does.
        .background(TitleBarArea())
    }
}

/// A heading over a list in a place.
struct PlaceHeading: View {
    let title: String
    var detail: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.muted)).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(Look.body).foregroundStyle(.look(Look.faint)).lineLimit(1) }
            Spacer(minLength: 0)
        }
        .padding(.bottom, -10)
    }
}

/// A list in a place: one box, a line between its rows.
struct PlaceList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                VStack(spacing: 0) {
                    if item.id != items.first?.id { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
                    row(item)
                }
            }
        }
        .settingsBox()
    }
}

/// One line in a place's list: what it is on the left, a name and a line under it, what to do with it on the right.
struct PlaceRow<Icon: View, Trailing: View>: View {
    let title: String
    let detail: String
    var dimmed = false
    /// What a click on the row does. Nil: only what's on its right does something.
    var action: (() -> Void)?
    @ViewBuilder var icon: Icon
    @ViewBuilder var trailing: Trailing
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 14) {
                icon.frame(width: 20).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.tail)
                    Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(2).truncationMode(.tail)
                }
                .opacity(dimmed ? 0.6 : 1)
                Spacer(minLength: 8)
            }
            // For VoiceOver, the row itself is one button; what's on its right stays apart.
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(action == nil ? [] : .isButton)
            .accessibilityAction { action?() }
            trailing
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
        .frame(minHeight: 68)
        .background(.look(Look.on).opacity(hovering && action != nil ? 0.5 : 0))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture { action?() }
        .modifier(HandWhen(on: action != nil))
        .accessibilityElement(children: .contain)
    }
}

private struct HandWhen: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.handCursor() } else { content } }
}

/// The search field in a place's bar. It takes the keyboard when the place opens.
struct PlaceSearch: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        LookField(prompt, text: $text, symbol: "magnifyingglass", inBar: true, focus: $focused)
            .frame(minWidth: 120, maxWidth: 260)
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
            .onExitCommand { text = "" }
    }
}

/// Something to know about the place, with what to do about it.
struct PlaceNote<Action: View>: View {
    let symbol: String
    let tint: NSColor
    let words: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.look(tint)).frame(width: 20).accessibilityHidden(true)
            Text(words).font(Look.body).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            action.buttonStyle(.look)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .settingsBox()
    }
}

/// While a place looks for what's in it: Shannon's circle drawing itself, as when it opens. The words are for VoiceOver.
struct PlaceLooking: View {
    let words: String
    var body: some View {
        VoiceRing(mode: .loading).frame(width: 96, height: 96)
        .accessibilityElement()
        .accessibilityLabel(words)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
