import AppKit
import WebKit

// Loading ahead: a page starts loading before you ask for it, so it's there when you do.
//
// - While you type in the address bar and it completes to a site you've been to, that site loads out of
//   sight; Return shows the page already loaded. (In a new tab. In a tab with a page, the address loads as
//   usual, sooner for what came in already, so the tab keeps its Back.)
// - Pointing at or pressing a link to another site opens the connection to that site (its address looked
//   up, the secure connection made), so the click only has the page itself to fetch. Fetching the page
//   itself on the press was tried: WebKit fetched it, but the click fetched it again rather than wait for
//   it, so it gained nothing.
//
// Both are one setting, on by default.

enum LoadingAhead {
    static let key = "loadAhead"
    @MainActor static var enabled: Bool { Atlast.defaults.object(forKey: key) as? Bool ?? true }

    @MainActor static let world = WKContentWorld.world(name: "atlast-ahead")

    /// Links to other sites: their connection opened as the pointer comes to them, or the button goes down.
    @MainActor static func install(in content: WKUserContentController) {
        guard enabled else { return }
        content.addUserScript(WKUserScript(source: linkScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
    }

    static let linkScript = """
    (() => {
      const open = new Set([location.origin]);
      const warm = (e) => {
        const a = e.target && e.target.closest && e.target.closest('a[href]');
        if (!a) return;
        let url;
        try { url = new URL(a.href, location.href); } catch (_) { return; }
        if (!/^https?:$/.test(url.protocol) || open.has(url.origin) || open.size > 40) return;
        open.add(url.origin);
        const link = document.createElement('link');
        link.rel = 'preconnect';
        link.href = url.origin;
        (document.head || document.documentElement).appendChild(link);
      };
      addEventListener('mouseover', warm, { capture: true, passive: true });
      addEventListener('mousedown', warm, { capture: true, passive: true });
    })();
    """
}

/// The page the address bar would go to, loading out of sight.
@MainActor
final class Ahead {
    let url: URL
    let tab: BrowserTab
    let profileID: String
    let started = Date()

    init(url: URL, tab: BrowserTab, profileID: String) {
        self.url = url; self.tab = tab; self.profileID = profileID
    }
}

extension Browser {
    /// Typing in the address bar: once it completes to an address, that page starts loading, out of sight.
    func preview(_ text: String) {
        aheadTask?.cancel()
        guard LoadingAhead.enabled, Atlast.isAddress(text), let url = Atlast.url(from: text) else { return }
        if let ahead, ahead.url == url, ahead.profileID == currentProfile.id { return }
        aheadTask = Task { [weak self] in
            // A beat, so each key typed on the way doesn't start a page.
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, let self else { return }
            dropAhead()
            let tab = makeTab(in: currentProfile)
            tab.loadingAhead = true
            Offscreen.park(tab.webView)
            tab.webView.load(URLRequest(url: url))
            ahead = Ahead(url: url, tab: tab, profileID: currentProfile.id)
            // Never used: gone after a while, so it doesn't keep memory or play.
            let made = ahead
            try? await Task.sleep(for: .seconds(45))
            if self.ahead === made { dropAhead() }
        }
    }

    func dropAhead() {
        guard let ahead else { return }
        self.ahead = nil
        ahead.tab.webView.shutDown()
    }

    /// Return in the address bar: the page loading ahead, if it's this one and there's no page to keep
    /// (a new tab, or none). Returns whether it took it.
    func takeAhead(for url: URL) -> Bool {
        aheadTask?.cancel()
        guard let ahead, ahead.url == url, ahead.profileID == currentProfile.id, focusedClaudeTabID == nil, canvas == nil else {
            dropAhead()
            return false
        }
        let profile = currentProfile
        let current = profile.selectedTab
        guard current == nil || (current!.url == nil && current!.pendingURL == nil && !current!.webView.canGoBack) else {
            // A tab with a page keeps its Back: it loads the address itself, and what came in already helps.
            dropAhead()
            return false
        }
        self.ahead = nil
        ahead.tab.webView.removeFromSuperview()
        let tab = ahead.tab
        tab.loadingAhead = false
        if let url = tab.webView.url, !tab.webView.isLoading, !profile.isPrivate {
            history.record(url, title: tab.webView.title ?? "", profile: profile.home.id)
        }
        if let current {
            tab.groupID = current.groupID
            tab.returnTo = current.returnTo
            insert(tab, in: profile, after: current, select: true)
            close(current, in: profile, keep: false)
            profile.selectedTabID = tab.id
        } else {
            insert(tab, in: profile, select: true)
        }
        onShowPage?()
        save(profile)
        return true
    }
}
