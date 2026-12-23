import SwiftUI

/// How much room the toolbar has: everything; the rest under ⋯; the names gone too.
public enum ToolbarRoom: Comparable, Sendable { case small, medium, wide }

/// What acts on the page: back and forward, the address with its star, the page on several devices,
/// downloads. Only there with a page beside it, so nothing in the toolbar acts where you can't see.
struct PageTools: View {
    let room: ToolbarRoom
    @Environment(Browser.self) private var browser

    private var tab: BrowserTab? { browser.navTab }
    private var devices: Bool { browser.canvas != nil && browser.focusedClaudeTab == nil }

    var body: some View {
        HStack(spacing: 8) {
            if room == .wide {
                HStack(spacing: 0) {
                    LookIcon("chevron.left", "Back", keys: "⌘[") { browser.goBack() }.disabled(!(tab?.canGoBack ?? false))
                    LookIcon("chevron.right", "Forward", keys: "⌘]") { browser.goForward() }.disabled(!(tab?.canGoForward ?? false))
                }
            }
            if let claudes = browser.focusedClaudeTab {
                ClaudeHerePill(tab: claudes, short: room == .small)
            } else if let mine = browser.currentProfile.selectedTab, let opener = mine.opener {
                OpenedByPill(tab: mine, opener: opener, short: room == .small)
            }
            AddressPill()
            if room == .wide {
                HStack(spacing: 0) {
                    if let claudes = browser.focusedClaudeTab {
                        LookIcon("macwindow.badge.plus", "Watch in a new window") { browser.openInNewWindow(claudeTab: claudes) }
                    }
                    LookIcon("macbook.and.iphone", devices ? "Back to one page" : "Show on several devices", keys: "⌥⌘R",
                             tint: devices ? Look.done : nil) { browser.toggleDevices() }
                    MediaButton()
                    DownloadsButton()
                }
            } else {
                MediaButton()
                more
            }
        }
    }

    private var more: some View {
        Menu {
            Button("Back") { browser.goBack() }.disabled(!(tab?.canGoBack ?? false))
            Button("Forward") { browser.goForward() }.disabled(!(tab?.canGoForward ?? false))
            Divider()
            if let claudes = browser.focusedClaudeTab { Button("Watch in a New Window") { browser.openInNewWindow(claudeTab: claudes) } }
            Button(devices ? "Back to One Page" : "Show on Several Devices") { browser.toggleDevices() }
            Button("Find on Page…") { browser.findVisible = true }
            Divider()
            Button("History") { browser.library = .history }
            Button("Bookmarks") { browser.library = .bookmarks }
            Button("Downloads") { browser.library = .downloads }
        } label: { LookIconLabel(symbol: "ellipsis") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("More")
            .accessibilityLabel("More")
    }
}

/// The address, where you type a website or a search, with the star that keeps the page and reload.
struct AddressPill: View {
    @Environment(Browser.self) private var browser
    @State private var editing = false
    @State private var text = ""

    private var tab: BrowserTab? { browser.navTab }

    var body: some View {
        let address = tab?.address
        HStack(spacing: 8) {
            Image(systemName: address?.scheme == "https" ? "lock.fill" : address?.isFileURL == true ? "doc" : "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.look(Look.muted))
                .accessibilityHidden(true)
            AddressField(
                text: $text,
                focusTick: browser.addressFocusTick,
                tabID: tab?.id,
                fullURL: { tab?.address?.absoluteString ?? "" },
                complete: { browser.history.completion(for: $0, profile: browser.shownProfile.id) },
                onPreview: { browser.preview($0) },
                onCommit: { browser.go($0) },
                onEditingChanged: { editing = $0; if !$0 { text = display } }
            )
            .frame(height: 20)
            .frame(minWidth: 40)
            HStack(spacing: 0) {
                if let address, let scheme = address.scheme, scheme.hasPrefix("http"), !editing {
                    if let tab { AdShield(tab: tab) }
                    let profile = browser.shownProfile, kept = profile.hasBookmark(address.absoluteString)
                    LookIcon(kept ? "star.fill" : "star", kept ? "Remove bookmark" : "Bookmark this page", size: 12, tint: kept ? Look.done : nil) {
                        profile.toggleBookmark(address.absoluteString, title: tab?.displayTitle ?? "")
                    }
                }
                if tab?.url != nil || tab?.isLoading == true {
                    let loading = tab?.isLoading == true
                    LookIcon(loading ? "xmark" : "arrow.clockwise", loading ? "Stop loading" : "Reload", keys: loading ? nil : "⌘R", size: 12) {
                        if loading { browser.stopLoading() } else { browser.reload() }
                    }
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(height: Look.toolbarHeight)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(.look(Look.pill)))
        .overlay(alignment: .bottomLeading) {
            if let tab, tab.isLoading {
                GeometryReader { proxy in
                    Capsule().fill(.look(Look.done)).frame(width: max(12, proxy.size.width * tab.progress), height: 2)
                }
                .frame(height: 2)
                .padding(.horizontal, 14)
            }
        }
        .onAppear { text = display }
        .onChange(of: tab?.address) { if !editing { text = display } }
        .onChange(of: tab?.id) {
            // Another tab: whatever was being typed is dropped and the bar shows that tab's address.
            editing = false
            text = display
        }
    }

    private var display: String { tab?.address.map(Self.shown) ?? "" }

    /// Where you are, without "https://www.": a site's host (with its port, for a local server) and path, a
    /// file on this Mac by its path from your home folder, anything else as it is.
    static func shown(_ url: URL) -> String {
        if url.isFileURL {
            let path = url.path(percentEncoded: false), home = NSHomeDirectory()
            return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
        }
        guard let host = url.host(), !host.isEmpty else { return url.absoluteString }
        let path = url.path()
        let site = (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host) + (url.port.map { ":\($0)" } ?? "")
        return site + (path == "/" ? "" : path)
    }
}

/// A profile's picture and name, with the arrows of a menu.
struct ProfileLabel: View {
    let profile: Profile
    var short = false

    var body: some View {
        HStack(spacing: 8) {
            if profile.isPrivate {
                Image(systemName: "eye.slash.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 20, height: 20).background(Circle().fill(Color(argb: profile.color)))
            } else {
                profile.badge(20)
            }
            if !short { Text(profile.name).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1).frame(maxWidth: 170).fixedSize() }
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.look(Look.muted))
        }
        .padding(.leading, 7)
        .padding(.trailing, 12)
        .frame(height: Look.toolbarHeight)
        .background(Capsule().fill(.look(Look.pill)))
        .contentShape(Capsule())
    }
}

/// The profile this window is in: who its pages are signed in as. A menu of the others, and of making,
/// editing and deleting them.
struct ProfileSwitcher: View {
    var short = false
    @Environment(Browser.self) private var browser
    /// Settings › Browser › General: picking a profile opens it in a window of its own.
    @AppStorage(ProfileSwitcher.ownWindowsKey, store: Atlast.defaults) private var ownWindows = false
    static let ownWindowsKey = "profiles.ownWindows"

    var body: some View {
        let current = browser.currentProfile.home
        Menu {
            Picker("Profile", selection: Binding(
                get: { current.id },
                set: { id in
                    guard let profile = browser.profiles.first(where: { $0.id == id }) else { return }
                    if ownWindows { return browser.openInNewWindow(profile) }
                    browser.focusedClaudeTabID = nil
                    browser.showProfile(profile)
                }
            )) {
                ForEach(browser.profiles) { profile in
                    Label { Text(profile.name) } icon: { Image(nsImage: Self.dot(profile.color)) }
                        .tag(profile.id)
                }
            }
            .pickerStyle(.inline)
            if let secret = AppState.shared.privateProfile {
                // Private browsing, while it has tabs: back to them.
                Button { browser.focusedClaudeTabID = nil; browser.showProfile(secret) } label: {
                    Label("Private (\(secret.tabs.count) tab\(secret.tabs.count == 1 ? "" : "s"))", systemImage: current.isPrivate ? "checkmark" : "eye.slash")
                }
            }
            Button("New Private Tab", systemImage: "eye.slash") { browser.newPrivateTab() }
            if browser.profiles.count > 1 {
                // The other way from the setting: here instead of a window of its own, or the reverse.
                Menu(ownWindows ? "Open in This Window" : "Open in New Window", systemImage: ownWindows ? "macwindow" : "macwindow.badge.plus") {
                    ForEach(browser.profiles.filter { $0.id != current.id }) { profile in
                        Button(profile.name) {
                            if ownWindows { browser.focusedClaudeTabID = nil; browser.showProfile(profile) } else { browser.openInNewWindow(profile) }
                        }
                    }
                }
            }
            Divider()
            Button("New Profile…", systemImage: "plus") { browser.profileEditor = ProfileEditRequest() }
            if !current.isPrivate {
                Button("Edit “\(current.name)”…", systemImage: "pencil") { browser.profileEditor = ProfileEditRequest(profileID: current.id) }
            }
            Divider()
            Button("Add Profile from Chrome…", systemImage: "square.and.arrow.down") { browser.importRequest = ImportRequest() }
            if current.chromeID != nil {
                Button("Import “\(current.name)” Again…", systemImage: "arrow.triangle.2.circlepath") {
                    browser.importRequest = ImportRequest(chromeID: current.chromeID)
                }
            }
            Divider()
            if !current.isPrivate {
                Button("Delete “\(current.name)”…", systemImage: "trash", role: .destructive) { browser.confirmDelete(current) }
                    .disabled(browser.profiles.count < 2)
            }
        } label: { ProfileLabel(profile: current, short: short) }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(current.isPrivate ? "Private browsing: nothing here is kept, and it all goes when you close its last tab"
                  : "Browser profile: pages here are signed in as \(current.name)")
            .accessibilityLabel("Profile: \(current.name)")
    }

    /// Menus draw their own images, so the colour dot is an image that isn't a template.
    static func dot(_ argb: UInt32) -> NSImage {
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            NSColor(red: CGFloat((argb >> 16) & 0xFF) / 255, green: CGFloat((argb >> 8) & 0xFF) / 255,
                    blue: CGFloat(argb & 0xFF) / 255, alpha: 1).setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

