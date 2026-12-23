import SwiftUI

// Your web tabs, along the top.

/// A pinned tab: just its icon.
struct PinnedTile: View {
    @Environment(\.interfaceScale) private var scale
    let tab: BrowserTab
    @Environment(Browser.self) private var browser
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    private var selected: Bool { browser.focusedClaudeTabID == nil && browser.currentProfile.selectedTabID == tab.id }

    var body: some View {
        Favicon(url: tab.address, title: tab.displayTitle)
            .overlay(alignment: .bottomTrailing) {
                if tab.isLoading { ProgressView().controlSize(.mini).scaleEffect(0.6).offset(x: 8, y: 8) }
                else if tab.showsSound { TabSoundButton(tab: tab, size: 8).offset(x: 8, y: 7) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Just the icon: a light square only on the one you're on, or under the pointer.
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(.look(selected ? Look.selected : Look.hover))
                    .opacity(selected || hovering ? 1 : 0)
                    .padding(.vertical, 2)
            )
            .contentShape(.rect)
            .onTapGesture { browser.select(tab) }
            .onHover { hovering = $0 }
            .help(tab.displayTitle)
            .contextMenu { TabMenu(tab: tab) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pinned tab, \(tab.displayTitle)")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct TabRow: View {
    @Environment(\.interfaceScale) private var scale
    let tab: BrowserTab
    /// Set in the top bar, where tabs shrink to fit, Chrome style: first the title shortens, then only
    /// the icon is left, and the tab you're on shows its close button in place of its icon.
    var width: CGFloat?
    @Environment(Browser.self) private var browser
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    private var selected: Bool { browser.focusedClaudeTabID == nil && browser.currentProfile.selectedTabID == tab.id }

    var body: some View {
        if let width, width < (selected ? 116 : 80) { // no room for a title worth reading
            compact(tiny: width < 46)
        } else {
            full
        }
    }

    private func compact(tiny: Bool) -> some View {
        Group {
            if tiny && selected {
                closeButton
            } else {
                TabIcon(tab: tab)
                    .overlay(alignment: .bottomTrailing) {
                        if tab.showsSound { TabSoundButton(tab: tab, size: 8).offset(x: 8, y: 7) }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 30 * scale)
        .overlay(alignment: .topTrailing) {
            if !tiny && (hovering || selected) { closeButton.scaleEffect(0.85).offset(x: 2, y: -1) }
        }
        .modifier(TabChrome(tab: tab, selected: selected, hovering: $hovering))
    }

    private var closeButton: some View {
        Button { browser.close(tab) } label: {
            Image(systemName: "xmark")
                .font(.system(size: 10 * scale, weight: .semibold))
                .frame(width: 22 * scale, height: 28 * scale)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Close tab")
    }

    private var full: some View {
        HStack(spacing: 8) {
            TabIcon(tab: tab)
            Text(tab.displayTitle)
                .font(.system(size: 13 * scale, weight: selected ? .medium : .regular))
                .lineLimit(1)
            Spacer(minLength: 4)
            if (width ?? 200) >= 110, tab.canvas != nil || tab.pendingDevices {
                Image(systemName: "macbook.and.iphone")
                    .font(.system(size: 10 * scale))
                    .foregroundStyle(.secondary)
                    .help("In device mode")
            }
            if tab.showsSound && (width ?? 200) >= 90 { TabSoundButton(tab: tab) }
            if tab.isLoading || tab.canvas?.devices.contains(where: \.tab.isLoading) == true {
                ProgressView().controlSize(.mini)
            }
            if hovering || selected { closeButton }
        }
        .padding(.horizontal, (width ?? 200) < 110 ? 7 : 10)
        .frame(height: 30 * scale)
        .modifier(TabChrome(tab: tab, selected: selected, hovering: $hovering))
    }
}

/// A tab's site, with a dot while the page is one a chat opened for you.
private struct TabIcon: View {
    @Environment(\.interfaceScale) private var scale
    let tab: BrowserTab
    var body: some View {
        Favicon(url: tab.address, title: tab.displayTitle)
            .overlay(alignment: .bottomTrailing) {
                if tab.opener != nil {
                    LookDot(Look.needsYou, size: 7 * scale).padding(1.5).background(Circle().fill(.look(Look.chrome))).offset(x: 4, y: 4)
                }
            }
    }
}

/// A tab's background, hover, click and right-click menu, whatever its size.
private struct TabChrome: ViewModifier {
    @Environment(\.interfaceScale) private var scale
    let tab: BrowserTab
    let selected: Bool
    @Binding var hovering: Bool
    @Environment(Browser.self) private var browser
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
        .background {
            if selected {
                Capsule()
                    .fill(scheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            } else if hovering {
                Capsule().fill(Color.primary.opacity(0.06))
            }
        }
        .contentShape(.rect)
        .onTapGesture { browser.select(tab) }
        .onHover { hovering = $0 }
        .help(tab.opener.map { "\(tab.displayTitle)\nOpened by “\($0.title)”" } ?? tab.displayTitle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.opener.map { "\(tab.displayTitle), opened by \($0.title)" } ?? tab.displayTitle)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { browser.select(tab) }
        .accessibilityAction(named: "Close tab") { browser.close(tab) }
        .contextMenu { TabMenu(tab: tab) }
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
                            Label { Text(group.title(count: count)) } icon: { Image(nsImage: ProfileSwitcher.dot(group.color)) }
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

// MARK: Top tabs

/// The tabs along the top, under the address: pinned first, Claude's at the end, a group per chat.
struct TabStrip: View {
    @Environment(\.interfaceScale) private var scale
    @Environment(Browser.self) private var browser
    /// What Claude's tabs take; the others share the rest.
    @State private var claudeWidth: CGFloat = 0

    var body: some View {
        let pins = browser.currentProfile.tabs.filter(\.pinned)
        let items = browser.topItems(browser.currentProfile)
        let hasClaude = !browser.claudeGroups.isEmpty || !browser.claudeElsewhere.isEmpty
        let pinShift = browser.shift(in: .pins, pins.map { "t-\($0.id)" })
        let shift = browser.shift(in: .tabs, items.map(\.id))
        let slide = browser.rowSlide
        GeometryReader { geo in
            let pinPitch: CGFloat = 30
            let pinCount = pins.count + pinShift.extra
            let pinsWidth = pinCount == 0 ? 0 : CGFloat(pinCount) * pinPitch + 4
            let claudeRoom = hasClaude ? min(claudeWidth, geo.size.width * 0.5) : 0
            let room = geo.size.width - 48 - claudeRoom - pinsWidth
            // Every tab shares the row, down to an icon each; only past that does the row scroll.
            let count = items.count + shift.extra
            // Claude's group only spells itself out while your tabs can still show their titles next to it.
            let spelledOut: CGFloat = 370 + (browser.claudeElsewhere.isEmpty ? 0 : 150)
            let roomy = (geo.size.width - 48 - pinsWidth - spelledOut) / CGFloat(max(count, 1)) >= 110
            let spacing: CGFloat = count > 12 ? 2 : 4
            let width = min(190, max(30, (room - CGFloat(max(count - 1, 0)) * spacing) / CGFloat(max(count, 1))))
            HStack(spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                        PinnedTile(tab: tab)
                            .frame(width: pinPitch - 2, height: 30)
                            .frame(width: pinPitch)
                            .draggable(tab)
                            .tabSlot(index, pinShift, pitch: pinPitch)
                    }
                }
                .tabRow(.pins, pitch: pinPitch, size: CGSize(width: pinPitch, height: 30), shift: pinShift, slide: slide)
                ScrollView(.horizontal) {
                    HStack(spacing: spacing) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            switch item {
                            case .label(let group, let count):
                                GroupLabel(group: group, count: count, width: width)
                                    .frame(width: width)
                                    .tabSlot(index, shift, pitch: width + spacing)
                            case .tab(let tab):
                                TabRow(tab: tab, width: width)
                                    .overlay(alignment: .bottom) {
                                        if let group = browser.group(tab.groupID) {
                                            Capsule().fill(group.tint).frame(height: 2.5 * scale).padding(.horizontal, 8)
                                        }
                                    }
                                    .frame(width: width)
                                    .draggable(tab)
                                    .tabSlot(index, shift, pitch: width + spacing)
                            }
                        }
                    }
                    .tabRow(.tabs, pitch: width + spacing, size: CGSize(width: width, height: 30), shift: shift, slide: slide)
                }
                .scrollIndicators(.never)
                .fixedSize(horizontal: CGFloat(count) * (width + spacing) <= room + spacing, vertical: false)
                LookIcon("plus", "New web tab", keys: "⌘T", size: 13) { browser.newTab() }
                Spacer(minLength: 0)
                if hasClaude {
                    ScrollView(.horizontal) {
                        ClaudeGroups(roomy: roomy).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { claudeWidth = $0 }
                    }
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: claudeRoom)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 36 * scale)
        .tabStripPlace()
        .background(TitleBarArea())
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
                Image(systemName: "globe").font(.system(size: 13 * scale)).foregroundStyle(.look(Look.muted))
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
    /// Icons guessed from /favicon.ico, which the page's own declared icon replaces once it loads.
    @ObservationIgnored private var guessed = Set<String>()
    private static let folder = Atlast.support.appending(path: "Favicons")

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

    private static func file(_ host: String) -> URL {
        folder.appending(path: host.replacingOccurrences(of: "/", with: "_") + ".png")
    }

    /// The icon a page declares, after it loads.
    func load(host: String, from icon: URL) {
        // A local server can be another project each time it starts: its page always says which icon.
        guard images[host] == nil || guessed.contains(host) || Self.isLocal(host), !requested.contains(host) else { return }
        requested.insert(host)
        let kept = !Browser.isPrivate(host)
        Task {
            defer { requested.remove(host) }
            guard let (data, response) = try? await URLSession.shared.data(from: icon),
                  (response as? HTTPURLResponse).map({ $0.statusCode < 400 }) ?? true,
                  let image = NSImage(data: data), image.size.width > 0 else {
                if Self.isLocal(host) { images[host] = nil; dark.remove(host); try? FileManager.default.removeItem(at: Self.file(host)) }
                return
            }
            guessed.remove(host)
            store(image, data: data, host: host, kept: kept)
        }
    }

    @ObservationIgnored private var onDisk: [String: NSImage?] = [:]

    /// A site's icon if it's already here (in memory or on disk), without asking the site for it.
    func cached(_ host: String) -> NSImage? {
        if let image = images[host] { return image }
        if let known = onDisk[host] { return known }
        let image = NSImage(contentsOf: Self.file(host)).flatMap { $0.size.width > 0 ? $0 : nil }
        onDisk[host] = image
        return image
    }

    /// Makes sure a site's icon is on its way: from disk, else the site's /favicon.ico.
    func ensure(_ host: String) {
        guard images[host] == nil, !requested.contains(host) else { return }
        if let image = NSImage(contentsOf: Self.file(host)), image.size.width > 0 {
            set(image, for: host)
            return
        }
        // A server on this Mac: its page says, once it loads.
        guard !Self.isLocal(host) else { return }
        requested.insert(host)
        let kept = !Browser.isPrivate(host)
        Task {
            guard let url = URL(string: "https://\(host)/favicon.ico"),
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = NSImage(data: data), image.size.width > 0 else { return }
            guessed.insert(host)
            store(image, data: data, host: host, kept: kept)
        }
    }

    /// Icons brought over from Chrome.
    func save(_ icons: [String: Data]) {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        for (host, data) in icons {
            try? data.write(to: Self.file(host), options: .atomic)
            if images[host] != nil || guessed.contains(host), let image = NSImage(data: data) {
                guessed.remove(host)
                set(image, for: host)
            }
        }
    }

    /// `kept`: on disk too. A site only a private tab is on has its icon in memory, and gone when you quit.
    private func store(_ image: NSImage, data: Data, host: String, kept: Bool) {
        set(image, for: host)
        guard kept else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        // Saved as PNG whatever it came as (often .ico), so it reads back the same everywhere.
        let png = image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .png, properties: [:])
        try? (png ?? data).write(to: Self.file(host), options: .atomic)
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
