import SwiftUI

/// A new tab: a field that takes a website, a search or a task for Claude, your own sites in this
/// profile, and what you closed last.
struct StartPage: View {
    @Environment(Browser.self) private var browser
    @State private var text = ""
    @State private var width: CGFloat = 600

    var body: some View {
        let profile = browser.currentProfile
        let sites = browser.ownSites(of: profile).prefix(max(2, Int((min(width, 560) + 10) / 94)))
        let closed = browser.closedRecently(in: profile)
        ScrollView {
            VStack(spacing: 34) {
                field
                if !sites.isEmpty {
                    HStack(alignment: .top, spacing: 10) { ForEach(sites) { SiteTile(site: $0) } }
                }
                if !closed.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Closed recently").font(Look.labelStrong).foregroundStyle(.look(Look.muted)).padding(.leading, 10).padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(closed) { item in ClosedRow(item: item) }
                    }
                }
            }
            .frame(maxWidth: 560)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 24)
            .padding(.top, 64)
            .padding(.bottom, 140) // the floating chat's
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.look(Look.card))
    }

    private var typed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var field: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(.look(Look.muted))
                AddressField(
                    text: $text, focusTick: 0, fullURL: { text },
                    complete: { browser.history.completion(for: $0, profile: browser.currentProfile.home.id) },
                    onPreview: { browser.preview($0) },
                    onCommit: { text = $0; go() }, onEditingChanged: { _ in }, alignment: .left,
                    placeholder: "Website, search, or a task for Claude", size: 14,
                    startsFocused: browser.currentTab.map { $0.id == browser.newTabID } ?? false,
                    onShiftCommit: { text = $0; ask() }
                )
                    .frame(height: 20)
                    .onAppear { browser.newTabID = nil }
                    .accessibilityLabel("Website, search, or a task for Claude")
            }
            .padding(.horizontal, 16)
            .frame(height: 46)
            .background(Capsule().fill(.look(Look.field)))
            .overlay(Capsule().strokeBorder(.look(Look.fieldEdge)))
            if !typed.isEmpty {
                VStack(spacing: 0) {
                    choice("globe", Atlast.isAddress(typed) ? "Go to \(typed)" : "Search the web for “\(typed)”", keys: "↩", action: go)
                    if browser.app.askClaude != nil { choice(nil, "Ask Claude “\(typed)”", keys: "⇧↩", action: ask) }
                }
                .padding(4)
                .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
            }
        }
    }

    private func choice(_ symbol: String?, _ title: String, keys: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.look(Look.muted)).frame(width: 16) }
                else { ClaudeSpark().fill(Color.claude).frame(width: 13, height: 13).frame(width: 16) }
                Text(title).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
                Spacer(minLength: 8)
                LookKey(keys)
            }
            .padding(.horizontal, 10).frame(height: 34).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    private func go() {
        guard !typed.isEmpty else { return }
        browser.go(typed)
        text = ""
    }

    private func ask() {
        guard !typed.isEmpty, let ask = browser.app.askClaude else { return }
        ask(typed, browser)
        text = ""
    }
}

private struct SiteTile: View {
    let site: OwnSite
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    var body: some View {
        Button { browser.go(site.address) } label: {
            VStack(spacing: 7) {
                Favicon(url: URL(string: site.address), title: site.name)
                    .scaleEffect(26.0 / 16)
                    .frame(width: 52, height: 52)
                    .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(hovering ? Look.pillOn : Look.raised)))
                Text(site.name).font(Look.label).foregroundStyle(.look(Look.text)).lineLimit(1)
            }
            .frame(width: 84)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // With keyboard navigation on, SwiftUI would give these the keyboard as the page appears, taking it
        // from the address bar right after ⌘T.
        .focusable(false)
        .onHover { hovering = $0 }
        .help(site.address)
    }
}

private struct ClosedRow: View {
    let item: ClosedPage
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    var body: some View {
        Button { browser.reopen(item) } label: {
            HStack(spacing: 12) {
                Favicon(url: URL(string: item.url), title: item.title)
                Text(item.title).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
                Spacer(minLength: 8)
                Text(LibraryView.host(item.url)).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.hover)).opacity(hovering ? 1 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering = $0 }
        .help("Reopen \(item.url)")
    }
}

/// A site you use in a profile.
struct OwnSite: Identifiable, Equatable {
    let name: String
    let address: String
    var id: String { address }
}

struct ClosedPage: Identifiable {
    let id: String
    let batch: Int
    let title: String
    let url: String
}

extension Browser {
    /// Pinned first, then the sites you go to most.
    func ownSites(of profile: Profile, limit: Int = 6) -> [OwnSite] {
        var seen = Set<String>(), out: [OwnSite] = []
        func add(_ host: String, _ address: String) {
            // Not your own machine's pages.
            guard host != "localhost", host.contains(where: \.isLetter) else { return }
            let name = SiteName.of(host)
            if out.count < limit, seen.insert(name).inserted { out.append(OwnSite(name: name, address: address)) }
        }
        for tab in profile.tabs where tab.pinned { if let url = tab.address, let host = url.host() { add(host, url.absoluteString) } }
        for site in history.topSites(profile: profile.home.id, limit: 24) { add(site, "https://" + site) }
        return out
    }
}

/// What people call a site: "admin.shopify.com" is Shopify.
enum SiteName {
    private static let known: [String: String] = [
        "mail.google.com": "Gmail", "docs.google.com": "Google Docs", "sheets.google.com": "Google Sheets", "drive.google.com": "Google Drive",
        "calendar.google.com": "Calendar", "ads.google.com": "Google Ads", "analytics.google.com": "Analytics", "meet.google.com": "Meet",
        "maps.google.com": "Maps", "qbo.intuit.com": "QuickBooks", "app.qbo.intuit.com": "QuickBooks", "news.ycombinator.com": "Hacker News",
        "github.com": "GitHub", "youtube.com": "YouTube", "linkedin.com": "LinkedIn", "chatgpt.com": "ChatGPT", "dash.cloudflare.com": "Cloudflare",
        "x.com": "X", "en.wikipedia.org": "Wikipedia",
    ]
    /// Endings that are two words ("co.uk"), so the name is the word before both.
    private static let pairs: Set<String> = ["co", "com", "org", "net", "gov", "ac", "edu"]

    static func of(_ host: String) -> String {
        var host = host.lowercased()
        if host.hasPrefix("www.") { host.removeFirst(4) }
        if let name = known[host] { return name }
        let parts = host.split(separator: ".").map(String.init)
        guard parts.count > 1, Int(parts.last!) == nil else { return host }
        var index = parts.count - 2
        if index > 0, parts.last!.count == 2, pairs.contains(parts[index]) { index -= 1 }
        let name = parts[index]
        return name.count <= 3 ? name.uppercased() : name.prefix(1).uppercased() + name.dropFirst()
    }
}
