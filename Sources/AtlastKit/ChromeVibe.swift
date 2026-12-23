import SwiftUI

/// Chrome vibe: tabs along the very top of the window, the toolbar under them, the page under
/// that, all one piece. Groups are Chrome's: a coloured chip, a line under the group's tabs, and the
/// tab you're on outlined in the group's colour.
enum ChromeColors {
    /// Behind the tabs.
    static let frame = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(red: 0.12, green: 0.12, blue: 0.13, alpha: 1) : NSColor(red: 0.875, green: 0.89, blue: 0.91, alpha: 1) })
    /// The tab you're on and the toolbar: one surface.
    static let toolbar = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(red: 0.2, green: 0.2, blue: 0.21, alpha: 1) : .white })
    static let omnibox = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(red: 0.13, green: 0.13, blue: 0.14, alpha: 1) : NSColor(red: 0.945, green: 0.953, blue: 0.957, alpha: 1) })
    static let hairline = Color.primary.opacity(0.1)
    static let claude = Color(red: 0.76, green: 0.33, blue: 0.18)
}

/// A Chrome tab's outline: rounded on top, its sides flaring out at the bottom into the strip's
/// baseline. Drawn 10 pt past each side of its frame.
struct ChromeTabShape: Shape {
    var closed = true

    func path(in rect: CGRect) -> Path {
        let left = rect.minX, right = rect.maxX, top = rect.minY + 1, base = rect.maxY - 1, r: CGFloat = 8
        var p = Path()
        p.move(to: CGPoint(x: left - 10, y: base))
        p.addQuadCurve(to: CGPoint(x: left, y: base - r), control: CGPoint(x: left, y: base))
        p.addLine(to: CGPoint(x: left, y: top + r))
        p.addQuadCurve(to: CGPoint(x: left + r, y: top), control: CGPoint(x: left, y: top))
        p.addLine(to: CGPoint(x: right - r, y: top))
        p.addQuadCurve(to: CGPoint(x: right, y: top + r), control: CGPoint(x: right, y: top))
        p.addLine(to: CGPoint(x: right, y: base - r))
        p.addQuadCurve(to: CGPoint(x: right + 10, y: base), control: CGPoint(x: right, y: base))
        if closed {
            p.addLine(to: CGPoint(x: right + 10, y: rect.maxY + 2))
            p.addLine(to: CGPoint(x: left - 10, y: rect.maxY + 2))
            p.closeSubpath()
        }
        return p
    }
}

/// The tabs along the top, Chrome's way: a tab drags along the row, out into a window of its own, or into another
/// window's row (TabDragging), as in the other styles.
struct ChromeTabStrip: View {
    @Environment(\.interfaceScale) private var scale
    @Environment(Browser.self) private var browser
    @State private var claudeWidth: CGFloat = 0

    var body: some View {
        let pins = browser.currentProfile.tabs.filter(\.pinned)
        let items = browser.topItems(browser.currentProfile)
        let hasClaude = !browser.claudeGroups.isEmpty || !browser.claudeElsewhere.isEmpty
        let pinShift = browser.shift(in: .pins, pins.map { "t-\($0.id)" })
        let shift = browser.shift(in: .tabs, items.map(\.id))
        let slide = browser.rowSlide
        GeometryReader { geo in
            let pinPitch: CGFloat = 44
            let claudeRoom = hasClaude ? min(claudeWidth, geo.size.width * 0.5) : 0
            let count = items.count + shift.extra
            let room = geo.size.width - CGFloat(pins.count + pinShift.extra) * pinPitch - 44 - claudeRoom - 12
            let width = min(220, max(56, room / CGFloat(max(count, 1))))
            let fits = CGFloat(count) * width <= room + 1
            HStack(alignment: .bottom, spacing: 0) {
                // In a scroll view, as the other styles' rows are: the band is the window's title bar, and a
                // plain view there lets a drag move the whole window instead of the tab.
                ScrollViewReader { scroller in
                ScrollView(.horizontal) {
                    HStack(alignment: .bottom, spacing: 0) {
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                                ChromeTab(tab: tab, width: pinPitch, iconOnly: true)
                                    .draggable(tab)
                                    .tabSlot(index, pinShift, pitch: pinPitch)
                            }
                        }
                        .tabRow(.pins, pitch: pinPitch, size: CGSize(width: pinPitch, height: 36), shift: pinShift, slide: slide)
                        HStack(alignment: .bottom, spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                switch item {
                                case .label(let group, let count):
                                    ChromeGroupChip(group: group, count: count, width: width)
                                        .tabSlot(index, shift, pitch: width)
                                case .tab(let tab):
                                    ChromeTab(tab: tab, width: width, groupColor: browser.group(tab.groupID)?.tint)
                                        .draggable(tab)
                                        .tabSlot(index, shift, pitch: width)
                                }
                            }
                        }
                        .tabRow(.tabs, pitch: width, size: CGSize(width: width, height: 36), shift: shift, slide: slide)
                        if fits { newTab }
                    }
                    .frame(height: 36 * scale)
                    .padding(.leading, 10) // room for the selected tab's flared foot
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: 36 * scale)
                .fixedSize(horizontal: fits, vertical: false)
                // With more tabs than fit, the one you're on stays in sight.
                .onChange(of: browser.currentProfile.selectedTabID, initial: true) { _, id in
                    if let id, !fits { withAnimation(.snappy(duration: 0.2)) { scroller.scrollTo("t-\(id)") } }
                }
                }
                if !fits { newTab } // the row scrolls: it stays in sight, past its end
                Spacer(minLength: 6)
                if hasClaude {
                    ScrollView(.horizontal) {
                        ClaudeGroups().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { claudeWidth = $0 }
                    }
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: claudeRoom, height: 30)
                    .padding(.bottom, 4)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .tabStripPlace()
    }

    private var newTab: some View {
        Button { browser.newTab() } label: {
            Image(systemName: "plus")
                .font(.system(size: 13 * scale, weight: .medium))
                .frame(width: 30 * scale, height: 30 * scale)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("New tab (⌘T)")
        .padding(.leading, 6)
        .padding(.bottom, 3)
    }
}

/// A group's chip, in a tab's place: click to fold it or show its tabs. Its tabs follow, each with a line in
/// its colour.
private struct ChromeGroupChip: View {
    @Environment(\.interfaceScale) private var scale
    let group: TabGroup
    let count: Int
    let width: CGFloat
    @Environment(Browser.self) private var browser

    var body: some View {
        Button { browser.toggleCollapsed(group.id) } label: {
            Text(group.title(count: count))
                .font(.system(size: 12 * scale, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(group.ink)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24)
                .background(RoundedRectangle(cornerRadius: 8).fill(group.tint))
                .padding(.horizontal, 6)
                .frame(width: width, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            if !group.collapsed { Rectangle().fill(group.tint).frame(height: 2 * scale).padding(.leading, width / 2) }
        }
        .help(group.collapsed ? "Show this group's \(count) tabs" : "Fold this group")
        .accessibilityLabel(group.collapsed ? "Group \(group.title(count: count)), folded" : "Group \(group.title(count: count))")
    }
}

/// A tab, Chrome's way: the one you're on is the toolbar's colour and flows into it.
struct ChromeTab: View {
    @Environment(\.interfaceScale) private var scale
    let tab: BrowserTab
    let width: CGFloat
    var iconOnly = false
    var groupColor: Color?
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    private var selected: Bool {
        return browser.focusedClaudeTabID == nil && browser.currentProfile.selectedTabID == tab.id
    }

    /// The tab you're on always has its close button, however narrow the tabs get; another shows it under the
    /// pointer, unless it's so narrow that a click to go there could close it.
    private var closable: Bool { !iconOnly && (selected || (hovering && width >= 72)) }
    /// The title gives way first, as in Chrome: never down to "…" with the close button gone.
    private var titled: Bool { !iconOnly && width - (closable ? 76 : 48) >= 28 }

    var body: some View {
        HStack(spacing: titled ? 8 : 0) {
            Favicon(url: tab.address, title: tab.displayTitle)
                .opacity(tab.isLoading && !titled && !iconOnly ? 0.35 : 1)
                .overlay { if tab.isLoading && !titled && !iconOnly { ProgressView().controlSize(.mini) } }
                .overlay(alignment: .bottomTrailing) {
                    if !titled && tab.showsSound { TabSoundButton(tab: tab, size: 8).offset(x: 8, y: 7) }
                }
            if titled {
                Text(tab.displayTitle)
                    .font(.system(size: 13 * scale, weight: selected ? .medium : .regular))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if tab.showsSound { TabSoundButton(tab: tab) }
                if tab.isLoading { ProgressView().controlSize(.mini) }
            } else if closable {
                Spacer(minLength: 0)
            }
            if closable {
                Button { browser.close(tab) } label: {
                    Image(systemName: "xmark").font(.system(size: 9 * scale, weight: .bold)).frame(width: 16 * scale, height: 16 * scale)
                        .background(Circle().fill(Color.primary.opacity(hovering ? 0.08 : 0)))
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Close tab")
            }
        }
        .padding(.horizontal, iconOnly ? 0 : titled ? 12 : 10)
        .frame(maxWidth: .infinity, alignment: iconOnly ? .center : .leading)
        .frame(width: width, height: 36)
        .background(alignment: .bottom) {
            if selected {
                ZStack {
                    ChromeTabShape().fill(ChromeColors.toolbar)
                    if let groupColor { ChromeTabShape(closed: false).stroke(groupColor, lineWidth: 2) }
                }
            } else if hovering {
                RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)).padding(.vertical, 4).padding(.horizontal, 2)
            }
        }
        .overlay(alignment: .bottom) {
            if let groupColor, !selected { Rectangle().fill(groupColor).frame(height: 2 * scale) }
        }
        .overlay(alignment: .trailing) {
            if !selected && !hovering && !iconOnly {
                Rectangle().fill(Color.primary.opacity(0.18)).frame(width: 1 * scale, height: 16 * scale)
            }
        }
        .zIndex(selected ? 1 : 0)
        .contentShape(.rect)
        .onTapGesture { browser.select(tab) }
        .onHover { hovering = $0 }
        .help(tab.displayTitle)
        .contextMenu { TabMenu(tab: tab) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}
