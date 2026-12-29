import SwiftUI

// Your web tabs, and Claude's after them: the same row in every style of browser.

/// The three ways the browser can look: cards apart, one page edge to edge with its tabs over it, or everything
/// joined under tabs at the very top.
public enum TabLook: Sendable {
    case cards, safari, chrome

    /// Up to this wide, a tab is only its icon.
    static let iconOnly: CGFloat = 66
    var height: CGFloat { self == .chrome ? 35 : 32 }
    var gap: CGFloat { self == .chrome ? 0 : 2 }
    /// Safari's tabs share the whole row.
    var most: CGFloat { switch self { case .cards: 200; case .safari: .infinity; case .chrome: 212 } }
    var pin: CGFloat { self == .chrome ? 40 : 32 }
    /// How wide a pinned tab is in a row this high.
    static func pin(_ height: CGFloat) -> CGFloat { height > 32 ? 40 : 32 }
}

/// The row of tabs: whose they are, pinned ones, yours, a new one, and at the end Claude's, a group per chat. A tab
/// or a whole group drags along the row, out into a window of its own, or into another window's row (TabDragging).
struct TabStrip: View {
    let look: TabLook
    @Environment(\.interfaceScale) private var scale
    @Environment(Browser.self) private var browser
    /// What Claude's groups take; your tabs share the rest.
    @State private var claudeWidth: CGFloat = 0
    private static let aside: CGFloat = Look.target + 4 // the profile, the + after your tabs

    var body: some View {
        let profile = browser.currentProfile
        let pins = profile.tabs.filter(\.pinned), items = browser.topItems(profile)
        let pinIDs = pins.map { "t-\($0.id)" }, ids = items.map(\.id)
        let hasClaude = !browser.claudeGroups.isEmpty
        let slide = browser.rowSlide
        let pin = TabWidths.Want(least: look.pin, most: look.pin)
        let pinRow = TabRowLayout(ids: pinIDs, wants: pins.map { _ in pin }, visitor: pin, gap: 2, shift: browser.shift(in: .pins, pinIDs), in: .infinity)
        GeometryReader { geo in
            let claudeRoom = hasClaude ? claudeWidth : 0
            let pinsWidth = pinRow.width > 0 ? pinRow.width + 4 : 0
            let room = geo.size.width - (profile.isPrivate ? 0 : Self.aside) - pinsWidth - Self.aside - (hasClaude ? claudeRoom + 8 : 0)
                - (look == .chrome ? 12 : 0)
            let row = TabRowLayout(ids: ids, wants: items.map(want), visitor: visitor, gap: look.gap,
                                   shift: browser.shift(in: .tabs, ids), in: max(room, 0))
            let fits = row.width <= room + 0.5
            // Where the tab you're on ends.
            let end = ids.firstIndex { id in profile.selectedTabID.map { id == "t-\($0)" } ?? false }.map { row.widths.prefix($0 + 1).reduce(0, +) } ?? 0
            // What's beside the tabs is as high as they are, so it's level with them at every zoom.
            HStack(alignment: look == .chrome ? .bottom : .center, spacing: 0) {
                if !profile.isPrivate { ProfileBadge().landmark(.profile).padding(.trailing, 4).frame(height: look.height) }
                if pinsWidth > 0 {
                    HStack(spacing: 2) {
                        ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                            WebTab(tab: tab, width: pinRow.widths[index], look: look).offset(x: pinRow.offset(index))
                        }
                    }
                    .tabRow(.pins, pinRow, slide: slide)
                    .padding(.trailing, 4)
                }
                // In a scroll view even when they all fit: a plain view in a window's title bar lets a drag move the
                // whole window instead of the tab.
                ScrollViewReader { scroller in
                    ScrollView(.horizontal) {
                        HStack(alignment: .bottom, spacing: look.gap) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                Group {
                                    switch item {
                                    case .label(let group, let count):
                                        GroupLabel(group: group, count: count, height: look.height)
                                    case .tab(let tab):
                                        WebTab(tab: tab, width: row.widths[index], look: look, group: browser.group(tab.groupID),
                                               divided: index > 0 && apart(items[index - 1], item))
                                    }
                                }
                                .frame(width: row.widths[index])
                                .offset(x: row.offset(index))
                            }
                        }
                        .tabRow(.tabs, row, slide: slide)
                    }
                    .contentMargins(.horizontal, look == .chrome ? 10 : 0, for: .scrollContent) // the feet of the tab you're on, scrolled to or not
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: look.height)
                    .fixedSize(horizontal: fits, vertical: false)
                    .padding(.horizontal, look == .chrome ? -8 : 0)
                    // With more tabs than fit, the one you're on stays in sight.
                    .onChange(of: profile.selectedTabID, initial: true) { _, id in
                        if let id, !fits { withAnimation(.snappy(duration: 0.2)) { scroller.scrollTo("t-\(id)") } }
                    }
                    // Also when the row gets narrower, or it or a tab before it wider: once it's laid out.
                    .onChange(of: [geo.size.width, scale, end]) { _, _ in
                        guard let id = profile.selectedTabID, !fits, row.shift == TabShift() else { return }
                        DispatchQueue.main.async { scroller.scrollTo("t-\(id)") }
                    }
                }
                LookIcon("plus", "New tab", keys: "⌘T") { browser.newTab() }
                    .padding(.leading, look == .chrome ? max((look.height - Look.target * scale) / 2 - 2, 1) : 4) // as far from the last tab as from the bar below
                    .frame(height: look.height)
                Spacer(minLength: 0)
                if hasClaude { Color.clear.frame(width: claudeRoom + 8, height: 1) }
            }
            .frame(maxHeight: .infinity, alignment: look == .chrome ? .bottom : .center)
            .overlay(alignment: look == .chrome ? .bottomTrailing : .trailing) {
                if hasClaude { claude(within: geo.size.width * 0.5) }
            }
        }
        .tabStripPlace()
        .background(TitleBarArea())
    }

    /// Claude's groups, as full as half the row lets them be.
    private func claude(within half: CGFloat) -> some View {
        let height: CGFloat = look == .chrome ? 30 : 32
        return ViewThatFits(in: .horizontal) {
            ForEach(ClaudeGroups.Room.allCases, id: \.self) { ClaudeGroups(height: height, room: $0) }
            ScrollView(.horizontal) { ClaudeGroups(height: height, room: .oneSite) }.scrollIndicators(.never).scrollBounceBehavior(.basedOnSize)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { claudeWidth = $0 }
        .frame(width: half, height: height, alignment: .trailing)
        .padding(.bottom, look == .chrome ? 2 : 0)
    }

    /// What's in hand, from another window or out of this one.
    private var visitor: TabWidths.Want {
        guard let group = browser.heldGroup else { return .init(least: 36, most: look.most) }
        let width = GroupLabel.width(group, browser.held(group).count, folded: true)
        return .init(least: width, most: width)
    }

    private func want(_ item: TopItem) -> TabWidths.Want {
        switch item {
        case .label(let group, let count):
            let width = GroupLabel.width(group, count, folded: group.collapsed || browser.tabDrag?.holds(item.id) == true)
            return .init(least: width, most: width)
        case .tab(let tab):
            return .init(least: isOn(tab) ? 116 : tab.showsSound ? 64 : 36, most: look.most)
        }
    }

    private func isOn(_ tab: BrowserTab) -> Bool { browser.focusedClaudeTabID == nil && browser.seen == nil && browser.currentProfile.selectedTabID == tab.id }

    /// Chrome-like: a thin line between two tabs you aren't on.
    private func apart(_ one: TopItem, _ other: TopItem) -> Bool {
        guard look == .chrome, case .tab(let one) = one, case .tab(let other) = other else { return false }
        return !isOn(one) && !isOn(other)
    }
}

/// A tab: its site, its name while there's room for it, its speaker while it plays, and on the one you're on (or
/// under the pointer) what closes it.
struct WebTab: View {
    let tab: BrowserTab
    let width: CGFloat
    let look: TabLook
    var group: TabGroup?
    var divided = false
    @Environment(\.interfaceScale) private var scale
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    private var selected: Bool { browser.focusedClaudeTabID == nil && browser.seen == nil && browser.currentProfile.selectedTabID == tab.id }

    var body: some View {
        let named = !tab.pinned && width > TabLook.iconOnly
        let sound = tab.showsSound && !tab.pinned && width >= 64
        let closes = !tab.pinned && (selected || (hovering && width >= 100))
        HStack(spacing: 0) {
            HStack(spacing: 9) {
                icon
                if named {
                    Text(tab.displayTitle).font(.system(size: 13 * min(scale, 1.2))).lineLimit(1)
                    if width >= 140, tab.canvas != nil || tab.pendingDevices {
                        Image(systemName: "macbook.and.iphone").font(.system(size: 12)).foregroundStyle(.look(Look.faint)).help("Shown on other screens")
                    }
                }
            }
            .padding(.leading, tab.pinned ? 0 : named ? (look == .chrome ? 12 : 10) : 10)
            .padding(.trailing, tab.pinned ? 0 : sound || closes ? 2 : 10)
            .frame(maxWidth: .infinity, alignment: tab.pinned || (named && look == .safari) || !(named || sound || closes) ? .center : .leading)
            if sound { TabSoundButton(tab: tab) }
            if closes { LookIcon("xmark", "Close tab", keys: selected ? "⌘W" : nil, size: 11) { browser.close(tab) }.padding(.trailing, 2) }
        }
        .foregroundStyle(.look(selected || hovering ? Look.text : Look.muted))
        .frame(width: width, height: look.height)
        .background {
            if selected {
                if look == .chrome { ChromeTabShape().fill(.look(Look.bar)) }
                else { RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)) }
            }
        }
        .overlay(alignment: .bottom) {
            if let group { Capsule().fill(group.tint).frame(height: 2.5).padding(.horizontal, look == .chrome ? 0 : 8) }
        }
        .overlay(alignment: .leading) {
            if divided && !hovering { Rectangle().fill(.look(Look.fieldEdge)).frame(width: 1, height: 16) }
        }
        .zIndex(selected ? 1 : 0)
        .contentShape(.rect)
        .onTapGesture { browser.select(tab) }
        .onHover { hovering = $0 }
        .help(tab.opener.map { "\(tab.displayTitle)\nOpened by “\($0.title)”" } ?? tab.displayTitle)
        .accessibilityElement(children: .contain)
        .accessibilityLabel((tab.pinned ? "Pinned tab, " : "") + (tab.opener.map { "\(tab.displayTitle), opened by \($0.title)" } ?? tab.displayTitle))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { browser.select(tab) }
        .accessibilityAction(named: "Close tab") { browser.close(tab) }
        .contextMenu { TabMenu(tab: tab) }
        .draggable(.tab(tab))
    }

    private var icon: some View {
        let loading = tab.isLoading || tab.canvas?.devices.contains { $0.tab.isLoading } == true
        return Favicon(url: tab.address, title: tab.displayTitle)
            .opacity(loading ? 0.3 : 1)
            .overlay { if loading { ProgressView().controlSize(.mini) } }
            .overlay(alignment: .bottomTrailing) {
                // A page a chat opened for you.
                if tab.opener != nil { LookDot(Look.needsYou, size: 7).padding(1.5).background(Circle().fill(.look(selected ? Look.on : Look.chrome))).offset(x: 5, y: 5) }
                else if tab.pinned, tab.showsSound {
                    Button { tab.toggleMuted() } label: {
                        Image(systemName: tab.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 8)).foregroundStyle(.look(Look.text))
                            .padding(2).background(Circle().fill(.look(Look.chrome))).contentShape(.circle.inset(by: -2))
                    }
                    .buttonStyle(.plain)
                    .help(tab.muted ? "Unmute this tab" : "Mute this tab").accessibilityLabel(tab.muted ? "Unmute this tab" : "Mute this tab")
                    .offset(x: 7, y: 6)
                }
            }
    }
}

/// Chrome-like, the tab you're on: rounded on top, its sides flaring out at the bottom into the bar under it. Drawn
/// 10 pt past each side of its frame.
struct ChromeTabShape: Shape {
    func path(in rect: CGRect) -> Path {
        let left = rect.minX, right = rect.maxX, top = rect.minY, base = rect.maxY, r: CGFloat = 10
        var p = Path()
        p.move(to: CGPoint(x: left - r, y: base))
        p.addArc(tangent1End: CGPoint(x: left, y: base), tangent2End: CGPoint(x: left, y: base - r), radius: r)
        p.addLine(to: CGPoint(x: left, y: top + r))
        p.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: left + r, y: top), radius: r)
        p.addLine(to: CGPoint(x: right - r, y: top))
        p.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right, y: top + r), radius: r)
        p.addLine(to: CGPoint(x: right, y: base - r))
        p.addArc(tangent1End: CGPoint(x: right, y: base), tangent2End: CGPoint(x: right + r, y: base), radius: r)
        p.closeSubpath()
        return p
    }
}

/// "Move Tab to Other Window", or which one when the profile has several. Nothing when it has none.
struct OtherWindowMenu: View {
    let what: String
    let move: (Browser) -> Void
    @Environment(Browser.self) private var browser

    var body: some View {
        let others = browser.otherWindows
        if others.count == 1 {
            Button("Move \(what) to Other Window") { move(others[0]) }
        } else if !others.isEmpty {
            Menu("Move \(what) to Window") {
                ForEach(others, id: \.windowID) { other in
                    Button(other.currentTab?.displayTitle ?? "New tab") { move(other) }
                }
            }
        }
    }
}

/// A tab's right-click menu, in every style.
struct TabMenu: View {
    let tab: BrowserTab
    @Environment(Browser.self) private var browser

    var body: some View {
        if let opener = tab.opener { Button("Go to “\(opener.title)”") { opener.showChat() }; Divider() }
        Button(tab.pinned ? "Unpin Tab" : "Pin Tab") { if tab.pinned { browser.unpin(tab) } else { browser.pin(tab) } }
        if tab.showsSound { Button(tab.muted ? "Unmute Tab" : "Mute Tab") { tab.toggleMuted() } }
        Button("Move Tab to New Window") { browser.moveToNewWindow(tab) }.disabled(!browser.canMoveToNewWindow)
        OtherWindowMenu(what: "Tab") { browser.moveToWindow(tab, $0) }
        Divider()
        Button("Close Tab") { browser.close(tab) }
        Button("Close Other Tabs") { browser.closeOtherTabs(than: tab) }
            .disabled(browser.currentProfile.tabs.count < 2)
        if !tab.pinned {
            Divider()
            Menu(tab.groupID == nil ? "Add Tab to Group" : "Move Tab to Group") {
                Button("New Group…") { browser.groupEditor = GroupEditRequest(tabID: tab.id) }
                let others = browser.currentProfile.groups.filter { $0.id != tab.groupID }
                if !others.isEmpty {
                    Divider()
                    ForEach(others) { group in
                        let count = browser.members(of: group.id).count
                        Button { browser.add(tab, to: group.id) } label: {
                            Label { Text(group.title(count: count)) } icon: { Image(nsImage: Profile.dot(group.color)) }
                        }
                    }
                }
            }
            if tab.groupID != nil {
                Button("Remove from Group") { browser.removeFromGroup(tab) }
            }
        }
    }
}

/// The site's icon once a page has told us where it is; a lettered tile until then.
struct Favicon: View {
    @Environment(\.interfaceScale) private var scale
    let url: URL?
    let title: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let host = url.flatMap(FaviconStore.key), let image = FaviconStore.shared.images[host] {
                let backed = scheme == .dark && FaviconStore.shared.dark.contains(host)
                Image(nsImage: image).resizable().interpolation(.high)
                    .padding(backed ? 1.5 : 0)
                    .background(backed ? Color.white.opacity(0.9) : Color.clear)
            } else if url?.host() == nil {
                // A new tab isn't a site yet.
                RoundedRectangle(cornerRadius: 4).fill(.look(Look.fieldEdge))
                    .overlay(Image(systemName: "plus").font(.system(size: 9 * scale, weight: .bold)).foregroundStyle(.look(Look.text)))
            } else {
                letter
            }
        }
        .frame(width: 16 * scale, height: 16 * scale)
        .clipShape(.rect(cornerRadius: 4))
        .accessibilityHidden(true)
        // Tabs that haven't loaded yet (restored or imported) still get their site's icon.
        .task(id: url.flatMap(FaviconStore.key)) { if let host = url.flatMap(FaviconStore.key) { FaviconStore.shared.ensure(host) } }
    }

    private var letter: some View {
        let seed = (url?.host() ?? title).unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return RoundedRectangle(cornerRadius: 4)
            .fill(Color(hue: Double(seed % 360) / 360, saturation: 0.55, brightness: 0.8))
            .overlay(
                Text(String(title.prefix(1)).uppercased())
                    .font(.system(size: 12 * scale, weight: .bold))
                    .foregroundStyle(.white)
            )
    }
}

/// Each site's icon, kept on disk so tabs show it before they load, even after a relaunch.
@MainActor @Observable
final class FaviconStore {
    static let shared = FaviconStore()
    private(set) var images: [String: NSImage] = [:]
    /// Icons drawn almost black (GitHub, The New York Times…), which get a light backing in dark mode.
    private(set) var dark = Set<String>()
    @ObservationIgnored private var requested = Set<String>()
    /// Sites whose page has said which icon is theirs, since Shannon opened. Until then it's the one from last time,
    /// one from Chrome or a guess, and the page's own replaces it: a site can have a new one.
    @ObservationIgnored private var declared = Set<String>()
    /// Sites asked for their /favicon.ico, once each.
    @ObservationIgnored private var guessed = Set<String>()
    private let folder: URL
    /// What's at an address; nothing if the site says it isn't there.
    @ObservationIgnored private let fetch: @Sendable (URL) async -> Data?

    init(folder: URL = Atlast.support.appending(path: "Favicons"), fetch: @escaping @Sendable (URL) async -> Data? = FaviconStore.download) {
        self.folder = folder
        self.fetch = fetch
    }

    /// Asks as nobody: no cookies, none kept, for you or for private browsing.
    private nonisolated static let anonymous: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.urlCache = nil
        settings.timeoutIntervalForResource = 30
        return URLSession(configuration: settings)
    }()

    nonisolated static func download(_ url: URL) async -> Data? {
        // The page names its icon, and could name a file of yours, or something without an end.
        guard ["http", "https", "data"].contains(url.scheme?.lowercased() ?? ""), let (bytes, response) = try? await anonymous.bytes(from: url),
              (response as? HTTPURLResponse).map({ 200..<300 ~= $0.statusCode }) ?? true else { return nil }
        var data = Data()
        do { for try await byte in bytes { data.append(byte); if data.count > 3_000_000 { return nil } } } catch { return nil }
        return data
    }

    /// Whose icon a page shows: its site; on this Mac (localhost, 127.0.0.1, an address on the network),
    /// the server on that port, as each port is a different project.
    nonisolated static func key(_ url: URL) -> String? {
        guard let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        guard isLocal(host) else { return host }
        return url.port.map { "\(host):\($0)" } ?? host
    }

    nonisolated static func isLocal(_ key: String) -> Bool {
        let host = key.split(separator: ":").first.map(String.init) ?? key
        return host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") || host == "[::1]"
            || host.split(separator: ".").count == 4 && host.split(separator: ".").allSatisfy { UInt8($0) != nil }
    }

    private func file(_ host: String) -> URL {
        folder.appending(path: host.replacingOccurrences(of: "/", with: "_") + ".png")
    }

    /// A page has loaded, and names its site's icon or doesn't. One that doesn't (an error page, a bare file) says
    /// nothing about its site: the icon stays, or is guessed if there's none. On this Mac it may be another project
    /// than last time, so there it's the server's /favicon.ico, or no icon.
    func loaded(_ page: URL, host: String, isPrivate: Bool = false, names icon: URL?) {
        if let icon { load(host: host, from: icon, isPrivate: isPrivate) }
        else if Self.isLocal(host), let usual = URL(string: "/favicon.ico", relativeTo: page)?.absoluteURL { load(host: host, from: usual, isPrivate: isPrivate) }
        else { ensure(host, isPrivate: isPrivate) }
    }

    private func load(host: String, from icon: URL, isPrivate: Bool) {
        // A local server can be another project each time it starts: its page always says which icon.
        guard !declared.contains(host) || Self.isLocal(host), !requested.contains(host) else { return }
        requested.insert(host)
        let kept = !isPrivate && !Browser.isPrivate(host)
        Task {
            defer { requested.remove(host) }
            guard let data = await fetch(icon), let image = NSImage(data: data), image.size.width > 0 else {
                if Self.isLocal(host) { images[host] = nil; dark.remove(host); try? FileManager.default.removeItem(at: file(host)) }
                return
            }
            declared.insert(host)
            store(image, data: data, host: host, kept: kept)
        }
    }

    @ObservationIgnored private var onDisk: [String: NSImage?] = [:]

    /// A site's icon if it's already here (in memory or on disk), without asking the site for it.
    func cached(_ host: String) -> NSImage? {
        if let image = images[host] { return image }
        if let known = onDisk[host] { return known }
        let image = NSImage(contentsOf: file(host)).flatMap { $0.size.width > 0 ? $0 : nil }
        onDisk[host] = image
        return image
    }

    /// Makes sure a site's icon is on its way: from disk, else the site's /favicon.ico.
    func ensure(_ host: String, isPrivate: Bool = false) {
        guard images[host] == nil, !guessed.contains(host) else { return }
        if let image = NSImage(contentsOf: file(host)), image.size.width > 0 {
            set(image, for: host)
            return
        }
        // A server on this Mac: its page says, once it loads.
        guard !Self.isLocal(host) else { return }
        guessed.insert(host)
        let kept = !isPrivate && !Browser.isPrivate(host)
        Task {
            // The page may have said which one is right in the meantime.
            guard let url = URL(string: "https://\(host)/favicon.ico"), let data = await fetch(url), images[host] == nil,
                  let image = NSImage(data: data), image.size.width > 0 else { return }
            store(image, data: data, host: host, kept: kept)
        }
    }

    /// Icons brought over from Chrome: a thousand small files, written away from the window.
    func save(_ icons: [String: Data]) async {
        let files = icons.map { (file($0.key), $0.value) }
        await Task.detached { [folder] in
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (file, data) in files { try? data.write(to: file, options: .atomic) }
        }.value
        for (host, data) in icons {
            onDisk.removeValue(forKey: host) // it may have been looked for before it was here
            if images[host] != nil, let image = NSImage(data: data) { set(image, for: host) }
        }
    }

    /// `kept`: on disk too. A site only a private tab is on has its icon in memory, and gone when you quit.
    private func store(_ image: NSImage, data: Data, host: String, kept: Bool) {
        set(image, for: host)
        guard kept else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Saved as PNG whatever it came as (often .ico), so it reads back the same everywhere.
        let png = image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .png, properties: [:])
        try? (png ?? data).write(to: file(host), options: .atomic)
    }

    private func set(_ image: NSImage, for host: String) {
        images[host] = image
        if Self.isDark(image) { dark.insert(host) } else { dark.remove(host) }
    }

    /// Whether the icon's visible pixels are, on average, very dark.
    private static func isDark(_ image: NSImage) -> Bool {
        let side = 16
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: side * 4, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        guard let pixels = rep.bitmapData else { return false }
        var light = 0.0, weight = 0.0
        for index in 0..<(side * side) {
            let alpha = Double(pixels[index * 4 + 3]) / 255
            guard alpha > 0.2 else { continue }
            // Premultiplied: undo it before measuring.
            let r = Double(pixels[index * 4]) / 255 / alpha, g = Double(pixels[index * 4 + 1]) / 255 / alpha,
                b = Double(pixels[index * 4 + 2]) / 255 / alpha
            light += (0.299 * r + 0.587 * g + 0.114 * b) * alpha
            weight += alpha
        }
        return weight > 8 && light / weight < 0.2
    }
}
