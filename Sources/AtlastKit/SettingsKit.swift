import SwiftUI

// What every page of Settings is made of, Shannon's and the browser's alike, so they read as one.

public extension EnvironmentValues {
    /// Closes Settings, from the × beside a page's title.
    @Entry var closeSettings: (() -> Void)? = nil
    /// Space at the sides of a page of Settings: less of it in a small window.
    @Entry var settingsMargin: CGFloat = 28
}

/// A titled box of rows, a hairline between them.
public struct SettingsGroup<Content: View>: View {
    let title: String?
    let footer: String?
    let content: Content

    public init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.footer = footer; self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { SettingsHeading(title) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
                        row.padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 52)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .settingsBox()
            if let footer { SettingsNote(footer) }
        }
    }
}

public struct SettingsHeading: View {
    let title: String
    public init(_ title: String) { self.title = title }
    public var body: some View { Text(title).font(Look.labelStrong).foregroundStyle(.look(Look.faint)).accessibilityAddTraits(.isHeader) }
}

/// A line of explanation under a group.
public struct SettingsNote: View {
    let text: String
    public init(_ text: String) { self.text = text }
    public var body: some View {
        Text(text).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
    }
}

public extension View {
    /// The box rows sit in.
    func settingsBox() -> some View { background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised))) }
}

public extension View {
    /// The space at the sides of a page of Settings.
    func settingsMargins() -> some View { modifier(SettingsMargins()) }
}

private struct SettingsMargins: ViewModifier {
    @Environment(\.settingsMargin) private var margin
    func body(content: Content) -> some View { content.padding(.horizontal, margin) }
}

/// A long list in a box: passwords, cards, what you typed in forms. Only what's on screen is made.
public struct SettingsRows<Item: Hashable, Row: View>: View {
    let items: [Item]
    let row: (Item) -> Row
    public init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) { self.items = items; self.row = row }

    public var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                VStack(spacing: 0) {
                    if item != items.first { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
                    row(item).padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8).frame(minHeight: 52)
                }
            }
        }
        .settingsBox()
    }
}

/// One setting: what it is, what it does, and its control.
public struct SettingsLine<Control: View>: View {
    let title: String
    let detail: String?
    let control: Control

    public init(_ title: String, _ detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title; self.detail = detail; self.control = control()
    }

    public var body: some View {
        WordsAndControl {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Look.body).foregroundStyle(.look(Look.text)).fixedSize(horizontal: false, vertical: true)
                if let detail { SettingsNote(detail) }
            }
            HStack(spacing: 14) { control }
        }
    }
}

/// The words on the left and their control on the right, or under them where the words would be left with
/// a sliver: a small window's Settings.
public struct WordsAndControl: Layout {
    var gap: CGFloat = 22
    var leastWords: CGFloat = 170

    public init(gap: CGFloat = 22) { self.gap = gap }

    private func beside(_ width: CGFloat?, _ words: LayoutSubview, _ control: CGSize) -> Bool {
        guard let width, control.width > 0 else { return true }
        return width - control.width - gap >= min(leastWords, words.sizeThatFits(.unspecified).width)
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return subviews.first?.sizeThatFits(proposal) ?? .zero }
        let control = subviews[1].sizeThatFits(.unspecified)
        let room = control.width > 0 ? control.width + gap : 0
        if beside(proposal.width, subviews[0], control) {
            let words = subviews[0].sizeThatFits(.init(width: proposal.width.map { max(0, $0 - room) }, height: nil))
            return CGSize(width: proposal.width ?? words.width + room, height: max(words.height, control.height))
        }
        let words = subviews[0].sizeThatFits(.init(width: proposal.width, height: nil))
        let under = subviews[1].sizeThatFits(.init(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? words.width, height: words.height + 8 + under.height)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size)); return }
        let control = subviews[1].sizeThatFits(.unspecified)
        let room = control.width > 0 ? control.width + gap : 0
        if beside(bounds.width, subviews[0], control) {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .init(width: max(0, bounds.width - room), height: nil))
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .init(control))
        } else {
            subviews[0].place(at: bounds.origin, proposal: .init(width: bounds.width, height: nil))
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading, proposal: .init(width: bounds.width, height: nil))
        }
    }
}

public extension SettingsLine where Control == EmptyView {
    init(_ title: String, _ detail: String? = nil) { self.init(title, detail) { EmptyView() } }
}

/// What a setting is at, when there's nothing to do about it.
public struct SettingsValue: View {
    let text: String
    public init(_ text: String) { self.text = text }
    public var body: some View { Text(text).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1).fixedSize() }
}

/// A page: its title, what goes beside the title, and its groups, scrolling.
public struct SettingsPage<Accessory: View, Content: View>: View {
    let title: String
    let intro: String?
    let accessory: Accessory
    let content: Content
    @Environment(\.settingsMargin) private var margin

    public init(_ title: String, _ intro: String? = nil, @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        self.title = title; self.intro = intro; self.accessory = accessory(); self.content = content()
    }

    public var body: some View {
        VStack(spacing: 0) {
            SettingsTitle(title) { accessory }
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let intro { Text(intro).font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true).padding(.top, -8).padding(.bottom, -4) }
                    content
                }
                .padding(.horizontal, margin)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

public extension SettingsPage where Accessory == EmptyView {
    init(_ title: String, _ intro: String? = nil, @ViewBuilder content: () -> Content) { self.init(title, intro, accessory: { EmptyView() }, content: content) }
}

public struct SettingsTitle<Accessory: View>: View {
    let title: String
    let accessory: Accessory
    @Environment(\.closeSettings) private var close
    @Environment(\.settingsMargin) private var margin
    public init(_ title: String, @ViewBuilder accessory: () -> Accessory) { self.title = title; self.accessory = accessory() }

    public var body: some View {
        HStack(spacing: 10) {
            Text(title).title().foregroundStyle(.look(Look.text)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            accessory
            if let close { LookIcon("xmark", "Close Settings", keys: "esc", size: 13, action: close) }
        }
        .frame(height: 32)
        .padding(.leading, margin)
        .padding(.trailing, margin - 8)
        .padding(.top, 20)
        .padding(.bottom, 18)
    }
}

public extension Toggle {
    /// The one switch Settings uses.
    @MainActor func settingsSwitch() -> some View { toggleStyle(LookSwitchStyle()) }
}
