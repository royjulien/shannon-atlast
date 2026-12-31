import SwiftUI
import WebKit

/// A page shown inside one of Shannon's own places (a design or page from the Library), not among the
/// browser's tabs. It is a tab all the same: the window's profile and its sign-ins, saved passwords, pop-ups
/// and downloads. "Open in browser" moves it, as it is, to the tabs.
@MainActor
public final class EmbeddedPage {
    let tab: BrowserTab
    private weak var browser: Browser?
    private let profile: Profile
    private var moved = false

    private init(url: URL, browser: Browser, profile: Profile) {
        self.browser = browser
        self.profile = profile
        tab = browser.makeTab(in: profile)
        tab.webView.load(URLRequest(url: url))
    }

    /// In the profile that's signed in to the page's site: the window's own if it is, else the first that is,
    /// else the window's (where you'd sign in). Only whether a sign-in cookie is there is looked at.
    public static func open(_ url: URL, in window: AtlastWindow) async -> EmbeddedPage {
        let browser = window.browser
        return await EmbeddedPage(url: url, browser: browser, profile: profile(signedInTo: url, first: browser.currentProfile))
    }

    /// `first` if it's signed in to the page's site, else the first that is, else `first` all the same.
    static func profile(signedInTo url: URL, first: Profile) async -> Profile {
        guard let host = url.host(), let mark = signInCookie[host] else { return first }
        func signedIn(_ profile: Profile) async -> Bool {
            await profile.dataStore.httpCookieStore.allCookies().contains { cookie in
                cookie.name == mark && (cookie.domain == host || cookie.domain.hasSuffix("." + host) || cookie.domain == "." + host)
                    && (cookie.expiresDate ?? .distantFuture) > .now
            }
        }
        if await signedIn(first) { return first }
        for profile in AppState.shared.profiles where profile !== first {
            if await signedIn(profile) { return profile }
        }
        return first
    }

    /// The cookie a site keeps you signed in with.
    private static let signInCookie = ["claude.ai": "sessionKey"]

    /// The page, edge to edge.
    public var view: some View { EmbeddedPageView(tab: tab) }

    /// The keyboard to the page, so it scrolls with the arrow keys and space.
    public func focus() { if let window = tab.webView.window { window.makeFirstResponder(tab.webView) } }

    public func reload() { tab.webView.reload() }

    /// Into the browser's tabs, shown there.
    public func moveToTabs() {
        guard !moved, let browser = browser?.go(to: profile) else { return }
        moved = true
        tab.delegate?.profile = browser.currentProfile
        tab.delegate?.home = browser
        browser.insert(tab, in: browser.currentProfile, select: true)
        browser.onShowPage?()
    }

    /// Gone with the viewer, unless it moved to the tabs.
    public func close() {
        guard !moved else { return }
        tab.webView.shutDown()
    }
}

private struct EmbeddedPageView: View {
    let tab: BrowserTab

    var body: some View {
        WebViewHost(webView: tab.webView)
            .overlay(alignment: .top) {
                if tab.isLoading {
                    GeometryReader { g in
                        Rectangle().fill(.look(Look.text)).frame(width: max(24, g.size.width * tab.progress), height: 2)
                    }
                    .frame(height: 2)
                    .transition(.opacity)
                    .accessibilityHidden(true)
                }
            }
            .animation(.easeOut(duration: 0.2), value: tab.isLoading)
    }
}
