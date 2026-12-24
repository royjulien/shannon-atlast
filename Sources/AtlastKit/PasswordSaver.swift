import AppKit
import SwiftUI
import WebKit

/// Offers to save a password after you sign in somewhere, or to update one that changed, as Chrome does.
///
/// The page script (Autofill's, in its own content world) reports what was typed when a sign-in form is
/// sent. Nothing is offered until the sign-in looks like it worked: the next page has no password field,
/// or the form went away. Passwords go to the profile's keychain item; nothing is saved without a click.
@MainActor @Observable
final class PasswordSaver {
    static let shared = PasswordSaver()

    /// A sign-in form that was sent.
    struct SignIn {
        let profile: String
        let origin: String
        let host: String
        var username: String
        let password: String
        let time = Date()
        var site: String { PasswordVault.site(of: host) }
    }

    @Observable
    final class Offer: Identifiable {
        let id = UUID()
        @ObservationIgnored weak var browser: Browser?
        let profileName: String
        var typed: SignIn
        /// A password already saved for this account, now different.
        let update: Bool

        init(_ typed: SignIn, update: Bool, profileName: String, in browser: Browser?) {
            self.typed = typed
            self.update = update
            self.profileName = profileName
            self.browser = browser
        }
    }

    private(set) var offers: [Offer] = []
    @ObservationIgnored private var pending: [ObjectIdentifier: SignIn] = [:]
    /// The username from a first sign-in step (email, then password on the next page).
    @ObservationIgnored private var usernames: [String: (username: String, time: Date)] = [:]

    func offers(in browser: Browser) -> [Offer] { offers.filter { $0.browser === browser } }

    // MARK: From the page

    func username(_ username: String, frame: WKFrameInfo) {
        guard !username.isEmpty else { return }
        usernames[PasswordVault.site(of: frame.securityOrigin.host)] = (username, Date())
    }

    func captured(_ body: [String: Any], frame: WKFrameInfo, in webView: WKWebView, profile: String) {
        guard let password = body["password"] as? String, !password.isEmpty else { return }
        let origin = frame.securityOrigin
        guard !origin.host.isEmpty, ["http", "https"].contains(origin.protocol) else { return }
        var username = (body["username"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        if username.isEmpty, let earlier = usernames[PasswordVault.site(of: origin.host)],
           Date().timeIntervalSince(earlier.time) < 600 {
            username = earlier.username
        }
        let port = origin.port == 0 || origin.port == 443 || origin.port == 80 ? "" : ":\(origin.port)"
        pending[ObjectIdentifier(webView)] = SignIn(profile: profile, origin: "\(origin.protocol)://\(origin.host)\(port)/",
                                                    host: origin.host, username: username, password: password)
    }

    /// A new page loaded after a sign-in: it worked unless the page asks for a password again.
    func pageLoaded(_ webView: WKWebView, asksForPassword: Bool) {
        if asksForPassword { pending[ObjectIdentifier(webView)] = nil } else { succeeded(webView) }
    }

    /// The sign-in worked: also when the form went away without a new page, or its pop-up closed itself.
    func succeeded(_ webView: WKWebView) {
        guard let sent = pending.removeValue(forKey: ObjectIdentifier(webView)), Date().timeIntervalSince(sent.time) < 90 else { return }
        let site = sent.site, profile = sent.profile
        guard !Self.never(profile: profile).contains(site) else { return }
        let browser = Self.browser(showing: webView)
        let profileName = AppState.shared.profiles.first { $0.id == profile }?.name ?? ""
        Task {
            // Unreadable now: offer anyway; saving tries again and says so.
            let saved = (await Task.detached { try? PasswordVault.load(profile: profile) }.value ?? [])
                .filter { PasswordVault.site(of: $0.host) == site }
            var typed = sent
            // Without a username, the only account there is.
            let same = saved.first { $0.username == sent.username } ?? (sent.username.isEmpty && saved.count == 1 ? saved[0] : nil)
            if let same {
                guard same.password != sent.password else { return }
                typed.username = same.username
            }
            // One offer per site at a time.
            offers.removeAll { $0.typed.profile == profile && $0.typed.site == site }
            offers.append(Offer(typed, update: same != nil, profileName: profileName, in: browser))
        }
    }

    // MARK: Choices

    func save(_ offer: Offer) {
        dismiss(offer)
        let profile = offer.typed.profile, site = offer.typed.site
        let entry = SavedPassword(site: offer.typed.origin, username: offer.typed.username, password: offer.typed.password, lastUsed: Date())
        Task {
            await PasswordVault.away {
                var all = try PasswordVault.load(profile: profile)
                all.removeAll { PasswordVault.site(of: $0.host) == site && $0.username == entry.username }
                all.insert(entry, at: 0)
                try PasswordVault.save(all, profile: profile)
            }
        }
    }

    func dismiss(_ offer: Offer) {
        offers.removeAll { $0.id == offer.id }
    }

    func never(_ offer: Offer) {
        dismiss(offer)
        Self.setNever(Self.never(profile: offer.typed.profile) + [offer.typed.site], profile: offer.typed.profile)
    }

    /// Sites the user said never to offer for, per profile.
    static func never(profile: String) -> [String] {
        Atlast.defaults.stringArray(forKey: "passwords.never.\(profile)") ?? []
    }

    static func setNever(_ sites: [String], profile: String) {
        Atlast.defaults.set(Array(Set(sites)).sorted(), forKey: "passwords.never.\(profile)")
    }

    /// The window the sign-in happened in: the one showing the page, else one in the page's profile.
    /// (Every window can reach every profile's tabs, so "has the tab" would pick the first window.)
    static func browser(showing webView: WKWebView) -> Browser? {
        let browsers = AppState.shared.openBrowsers
        if let window = PopupWindow.opener(of: webView) ?? webView.window, let shown = browsers.first(where: { $0.window === window }) {
            return shown
        }
        return browsers.first { $0.currentProfile.tabs.contains { $0.webView === webView } }
            ?? browsers.first { $0.window?.isKeyWindow == true } ?? browsers.first
    }
}

/// Something about the page you're on, at its top right: what it is, a line about it, and what to do. The browser's
/// own questions all look like this.
struct PageQuestion<Extra: View, Buttons: View>: View {
    let symbol: String
    let title: String
    let detail: String
    /// The × at its corner, when there's a way to put it off.
    var close: (name: String, act: () -> Void)?
    @ViewBuilder var extra: Extra
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(.look(Look.muted)).frame(width: 20, height: 20).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).accessibilityAddTraits(.isHeader)
                    Text(detail).font(Look.body).foregroundStyle(.look(Look.muted))
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let close { LookIcon("xmark", close.name, size: 12, box: 28, action: close.act).padding(.top, -4).padding(.trailing, -4) }
            }
            extra
            HStack(spacing: 8) { Spacer(minLength: 0); buttons }
        }
        .buttonStyle(.look)
        .padding(16)
        .frame(width: 340)
        .pageCard()
        .accessibilityElement(children: .contain)
    }
}

extension PageQuestion where Extra == EmptyView {
    init(symbol: String, title: String, detail: String, close: (name: String, act: () -> Void)? = nil, @ViewBuilder buttons: () -> Buttons) {
        self.init(symbol: symbol, title: title, detail: detail, close: close, extra: { EmptyView() }, buttons: buttons)
    }
}

/// The offer to keep a password.
struct SavePasswordCard: View {
    @Bindable var offer: PasswordSaver.Offer
    private var saver: PasswordSaver { .shared }

    var body: some View {
        PageQuestion(symbol: "key", title: offer.update ? "Update your password for \(offer.typed.host)?" : "Keep your password for \(offer.typed.host)?",
                     detail: "It goes in your Mac’s keychain\(offer.profileName.isEmpty ? "" : ", with \(offer.profileName)"). Claude never sees it.",
                     close: ("Not now", { saver.dismiss(offer) })) {
            VStack(spacing: 8) {
                if offer.update { QuestionLine(name: "Username", value: offer.typed.username) }
                else { LookField("Username", text: $offer.typed.username, height: 32) }
                QuestionLine(name: "Password", value: String(repeating: "•", count: min(offer.typed.password.count, 16)))
            }
        } buttons: {
            if !offer.update { Button("Never here") { saver.never(offer) }.buttonStyle(.look(.quiet)).help("Never ask on \(offer.typed.host)") }
            Button(offer.update ? "Update" : "Keep it") { saver.save(offer) }.buttonStyle(.look(.main))
        }
    }
}

/// What a page's question is about, one thing a line.
struct QuestionLine: View {
    let name: String, value: String

    var body: some View {
        HStack(spacing: 12) {
            Text(name).foregroundStyle(.look(Look.muted))
            Spacer(minLength: 0)
            Text(value).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle)
        }
        .font(Look.body)
        .padding(.horizontal, 10)
        .frame(height: 28)
    }
}

/// The offers to keep what you typed on a page: a password, a card.
struct KeepQuestions: View {
    @Environment(Browser.self) private var browser

    var body: some View {
        let offers = PasswordSaver.shared.offers(in: browser), cards = CardSaver.shared.offers(in: browser)
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(offers) { offer in
                SavePasswordCard(offer: offer)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            ForEach(cards) { offer in
                KeepCardQuestion(offer: offer)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: offers.map(\.id) + cards.map(\.id))
    }
}
