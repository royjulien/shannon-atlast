import SwiftUI

/// A new tab: a field that takes a website, a search or a job for Claude, your own sites in this profile, the chats
/// you were in, and what you closed last. A private one says what it forgets, and keeps nothing to show.
struct StartPage: View {
    @Environment(Browser.self) private var browser
    @State private var text = ""
    @State private var width: CGFloat = 600

    var body: some View {
        let profile = browser.currentProfile, secret = profile.isPrivate
        ScrollView {
            VStack(spacing: 0) {
                if secret {
                    VoiceRing(mode: .secret).frame(width: 72, height: 72).padding(.bottom, 28)
                    Text("This window forgets").title(Look.hero).foregroundStyle(.look(Look.text))
                    Text("No history, no saved tabs, no saved passwords. Close the last tab and its cookies and sign-ins are gone.")
                        .font(Look.reading).foregroundStyle(.look(Look.muted)).lineSpacing(3).multilineTextAlignment(.center)
                        .frame(maxWidth: 420).padding(.top, 14).padding(.bottom, 32)
                    field(secret: true)
                } else {
                    Text("Where to?").title(Look.hero).foregroundStyle(.look(Look.text)).padding(.bottom, 32)
                    field(secret: false)
                    let sites = browser.ownSites(of: profile).prefix(max(3, Int(width / 104)))
                    if !sites.isEmpty {
                        HStack(alignment: .top, spacing: 0) { ForEach(sites) { SiteTile(site: $0).frame(maxWidth: .infinity) } }.padding(.top, 34)
                    }
                    let recent = browser.app.pickUp?(browser) ?? []
                    if !recent.isEmpty {
                        heading("Pick up where you left off")
                        ForEach(recent) { chat in
                            LookMenuRow(chat.title, height: 42) { VoiceRing(mode: chat.ring, turning: chat.turning).frame(width: 14, height: 14) } trailing: { EmptyView() } action: { chat.open() }
                                .overlay(alignment: .leading) { ProjectName(title: chat.title, project: chat.project) }
                                .focusable(false)
                        }
                    }
                    let closed = browser.closedRecently(in: profile)
                    if !closed.isEmpty {
                        heading("Closed recently")
                        ForEach(closed) { item in
                            LookMenuRow(item.title, height: 42) { Favicon(url: URL(string: item.url), title: item.title) } trailing: {
                                Text(LibraryView.host(item.url)).font(Look.body).foregroundStyle(.look(Look.faint)).lineLimit(1)
                            } action: { browser.reopen(item) }
                                .focusable(false)
                                .help("Reopen \(item.url)")
                        }
                    }
                }
            }
            .frame(maxWidth: 600)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 24)
            .padding(.top, 88)
            .padding(.bottom, 150) // the message field's
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.look(Look.card))
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(Look.labelStrong).foregroundStyle(.look(Look.faint)).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 12).padding(.top, 32).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private var typed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func field(secret: Bool) -> some View {
        let prompt = secret ? "A website or a search" : "A website, a search, or a job for \(browser.app.askedName())"
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(.look(Look.text))
                AddressField(
                    text: $text, focusTick: 0, fullURL: { text },
                    complete: { browser.history.completion(for: $0, profile: browser.currentProfile.home.id) },
                    onPreview: { browser.preview($0) },
                    onCommit: { text = $0; go() }, onEditingChanged: { _ in }, alignment: .left,
                    placeholder: prompt, size: 14,
                    startsFocused: browser.currentTab.map { $0.id == browser.newTabID } ?? false,
                    onShiftCommit: { text = $0; ask() }
                )
                    .frame(height: 20)
                    .onAppear { browser.newTabID = nil }
                    .accessibilityLabel(prompt)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.field)))
            .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
            if !typed.isEmpty {
                VStack(spacing: 0) {
                    LookMenuRow(Atlast.isAddress(typed) ? "Go to \(typed)" : "Search the web for “\(typed)”", symbol: "globe") { LookKey("↩") } action: { go() }
                    if browser.app.askClaude != nil { LookMenuRow("Ask \(browser.app.askedName()) “\(typed)”", symbol: "bubble.left") { LookKey("⇧↩") } action: { ask() } }
                }
                .focusable(false)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: Look.menu, style: .continuous).fill(.look(Look.raised)))
            }
        }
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

/// A chat you were in, for a new tab to offer.
public struct RecentChat: Identifiable {
    public let id: UUID
    let title: String
    let project: String?
    let ring: VoiceRing.Mode
    let turning: Bool
    let open: () -> Void
    public init(id: UUID, title: String, project: String?, ring: VoiceRing.Mode, turning: Bool, open: @escaping () -> Void) {
        self.id = id; self.title = title; self.project = project; self.ring = ring; self.turning = turning; self.open = open
    }
}

/// Just after a chat's title in its row, the project it's in.
private struct ProjectName: View {
    let title: String
    let project: String?
    var body: some View {
        if let project {
            HStack(spacing: 12) {
                Text(title).font(Look.body).lineLimit(1).hidden()
                Text(project).font(Look.body).foregroundStyle(.look(Look.faint)).lineLimit(1).layoutPriority(1)
            }
            .padding(.leading, 46).padding(.trailing, 12)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

private struct SiteTile: View {
    let site: OwnSite
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    var body: some View {
        Button { browser.go(site.address) } label: {
            VStack(spacing: 8) {
                Favicon(url: URL(string: site.address), title: site.name)
                    .scaleEffect(26.0 / 16)
                    .frame(width: 52, height: 52)
                    .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(hovering ? Look.on : Look.raised)))
                Text(site.name).font(Look.label).foregroundStyle(.look(Look.text)).lineLimit(1)
            }
            .frame(width: 88)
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
