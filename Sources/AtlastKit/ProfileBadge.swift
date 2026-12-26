import SwiftUI

/// Whose tabs these are: the profile's picture at the head of the row, over a list of the others, private browsing,
/// and what this profile keeps. An orange dot: Claude works in another one.
struct ProfileBadge: View {
    @Environment(Browser.self) private var browser
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        let profile = browser.currentProfile.home, elsewhere = browser.claudeElsewhere
        Button { open.toggle() } label: {
            profile.badge(22)
                .overlay(alignment: .topTrailing) {
                    if !elsewhere.isEmpty { LookDot(Look.claude, size: 7).padding(1.5).background(Circle().fill(.look(Look.chrome))).offset(x: 3, y: -3) }
                }
                .frame(width: Look.target, height: Look.target)
                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(hovering || open ? 1 : 0))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .help("\(profile.name), your browser profile" + (elsewhere.isEmpty ? "" : ". Claude has tabs in \(elsewhere.map(\.profile.name).formatted())"))
        .accessibilityLabel("Browser profile, \(profile.name)")
        .pops($open, width: 260) { ProfileList { open = false } }
    }
}

/// While the window is in private browsing, in the badge's place: that it is, over the same list.
struct PrivateLabel: View {
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 7) {
                Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [2.4, 2.4])).frame(width: 13, height: 13)
                Text("Private").font(Look.bodyStrong)
            }
            .foregroundStyle(.look(Look.mainInk))
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .frame(height: Look.target)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.main)))
            .contentShape(.rect)
            .fixedSize()
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .focusEffectDisabled()
        .help("Private browsing: nothing here is kept, and it all goes when you close its last tab")
        .pops($open, width: 260) { ProfileList { open = false } }
    }
}

private struct ProfileList: View {
    let close: () -> Void
    @Environment(Browser.self) private var browser
    /// Settings › General: picking a profile opens it in a window of its own.
    @AppStorage(Profile.ownWindowsKey, store: Atlast.defaults) private var ownWindows = false

    var body: some View {
        let current = browser.currentProfile.home, elsewhere = browser.claudeElsewhere
        ForEach(browser.profiles) { profile in
            let claudes = elsewhere.first { $0.profile === profile }?.count ?? 0
            ProfileRow(profile: profile, current: profile === current, claudes: claudes, ownWindows: ownWindows, close: close) { go(to: profile, window: ownWindows) }
        }
        let secret = browser.app.privateProfile
        LookMenuRow("Private window", detail: secret.map { "\($0.tabs.count) tab\($0.tabs.count == 1 ? "" : "s") open" }, selected: current.isPrivate) {
            VoiceRing(mode: .secret).frame(width: 16, height: 16)
        } trailing: { LookKey("⌥⌘N") } action: {
            close()
            if let secret, !current.isPrivate { browser.showProfile(secret) } else if secret == nil { browser.newPrivateTab() }
        }
        LookRule()
        LookMenuRow("Bookmarks", symbol: "star") { LookKey("⌥⌘B") } action: { close(); browser.library = .bookmarks }
        LookMenuRow("History", symbol: "clock") { LookKey("⌘Y") } action: { close(); browser.library = .history }
        LookMenuRow("Passwords", symbol: "key") { close(); browser.app.openSettings?("passwords") }
        LookRule()
        LookMenuRow("New profile", symbol: "plus") { close(); browser.profileEditor = ProfileEditRequest() }
        if AtlastHost.hasChrome {
            LookMenuRow(AtlastHost.bringingOver.map { "Bringing over \($0)…" } ?? "Bring one over from Chrome", symbol: "square.and.arrow.down") { close(); browser.importRequest = ImportRequest() }
        }
    }

    private func go(to profile: Profile, window: Bool) {
        close()
        if window { return browser.openInNewWindow(profile) }
        browser.focusedClaudeTabID = nil
        browser.showProfile(profile)
    }
}

private struct ProfileRow: View {
    let profile: Profile
    let current: Bool
    /// Tabs Claude has in it, when it isn't the one you're in.
    let claudes: Int
    let ownWindows: Bool
    let close: () -> Void
    let pick: () -> Void
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    var body: some View {
        LookMenuRow(profile.name, detail: claudes > 0 ? "Claude has \(claudes) tab\(claudes == 1 ? "" : "s") here" : nil, selected: current) {
            profile.badge(22)
        } trailing: {
            if current { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(.look(Look.text)).opacity(hovering ? 0 : 1) }
        } action: { pick() }
            .overlay(alignment: .trailing) {
                LookMenu("ellipsis", "More for \(profile.name)") { choices }.padding(.trailing, 6).opacity(hovering ? 1 : 0)
            }
            .onHover { hovering = $0 }
            .contextMenu { choices }
    }

    @ViewBuilder private var choices: some View {
        if !current {
            // The other way from the setting: here instead of a window of its own, or the reverse.
            Button(ownWindows ? "Open in This Window" : "Open in New Window") {
                close()
                if ownWindows { browser.focusedClaudeTabID = nil; browser.showProfile(profile) } else { browser.openInNewWindow(profile) }
            }
        }
        Button("Edit…") { close(); browser.profileEditor = ProfileEditRequest(profileID: profile.id) }
        if profile.chromeID != nil { Button("Import Again from Chrome…") { close(); browser.importRequest = ImportRequest(chromeID: profile.chromeID) } }
        Divider()
        Button("Delete…", role: .destructive) { close(); browser.confirmDelete(profile) }.disabled(browser.profiles.count < 2)
    }
}

extension Profile {
    static let ownWindowsKey = "profiles.ownWindows"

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
