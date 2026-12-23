import WebKit

/// Where you were in a video, kept with its tab: reopening Shannon puts it back there, as YouTube's own
/// `t=` does. The page says how far its main video got every few seconds while it plays (and on pause or a
/// jump); the tab's saved record keeps it. Short clips, and a video nearly at its end, aren't kept.
@MainActor
final class MediaResume: NSObject, WKScriptMessageHandler {
    static let shared = MediaResume()
    static let world = WKContentWorld.world(name: "atlast-resume")

    static func install(in content: WKUserContentController) {
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world))
        content.add(shared, contentWorld: world, name: "atlastMediaTime")
    }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let body = message.body as? [String: Any], let seconds = (body["t"] as? NSNumber)?.intValue,
                  let duration = (body["d"] as? NSNumber)?.intValue, let page = (body["url"] as? String).flatMap(URL.init(string:)),
                  let webView = message.webView,
                  let tab = AppState.shared.allTabs.first(where: { $0.webView === webView }), !tab.isPrivate else { return }
            let kept = seconds > 5 && seconds < duration - 10 ? seconds : nil
            guard tab.mediaTime?.seconds != kept || tab.mediaTime?.page != page else { return }
            tab.mediaTime = kept.map { (page, $0) }
            // While it plays, the place is written down once a minute, not every 5 s: saving rewrites every tab's
            // record. A pause or a jump is written at once; the rest at quit (flush).
            let now = (body["now"] as? NSNumber)?.boolValue ?? true
            if now || Date.now.timeIntervalSince(Self.saved[ObjectIdentifier(tab)] ?? .distantPast) > 60 {
                save(tab)
            } else {
                Self.unsaved[ObjectIdentifier(tab)] = Weak(tab)
            }
        }
    }

    private struct Weak { weak var tab: BrowserTab?; init(_ tab: BrowserTab) { self.tab = tab } }
    private static var saved: [ObjectIdentifier: Date] = [:]
    private static var unsaved: [ObjectIdentifier: Weak] = [:]

    private func save(_ tab: BrowserTab) {
        Self.saved[ObjectIdentifier(tab)] = .now
        Self.unsaved[ObjectIdentifier(tab)] = nil
        if let profile = tab.delegate?.profile { tab.delegate?.browser?.save(profile) }
    }

    /// Writes down the places not saved yet (the app is quitting).
    static func flush() {
        let tabs = unsaved.values.compactMap(\.tab)
        unsaved = [:]
        tabs.forEach(shared.save)
    }

    /// For the tab's saved record: the second to go back to, while the tab is still on that video.
    static func seconds(of tab: BrowserTab) -> Int? {
        guard let kept = tab.mediaTime, let address = tab.address, same(kept.page, address) else { return nil }
        return kept.seconds
    }

    /// A restored tab's address, set to start where you were: YouTube by its own `t=`; other sites by
    /// moving their video there once it can (`seek(in:)`).
    static func address(_ url: URL, at seconds: Int) -> URL {
        guard isYouTube(url), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = (parts.queryItems ?? []).filter { $0.name != "t" }
        items.append(URLQueryItem(name: "t", value: "\(seconds)s"))
        parts.queryItems = items
        return parts.url ?? url
    }

    static func isYouTube(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        return host == "youtu.be" || ((host == "youtube.com" || host.hasSuffix(".youtube.com")) && url.path.hasPrefix("/watch"))
    }

    /// Sites that go back to where you were by themselves, on any device.
    private static let remembers = ["netflix.com", "primevideo.com", "disneyplus.com", "hulu.com", "max.com", "hbomax.com", "tv.apple.com",
                                    "peacocktv.com", "paramountplus.com", "crunchyroll.com"]
    static func remembersItself(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased() else { return false }
        return remembers.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Moves the page's main video to `seconds` once it knows its length.
    static func seek(in webView: WKWebView, to seconds: Int) {
        guard !remembersItself(webView.url) else { return }
        webView.evaluateJavaScript(seekScript(seconds), in: nil, in: world) { _ in }
    }

    /// The same video: the address without what changes as it plays.
    private static func same(_ a: URL, _ b: URL) -> Bool { key(a) == key(b) }
    private static func key(_ url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        parts.queryItems = parts.queryItems?.filter { $0.name != "t" && $0.name != "start" }.nilIfEmpty
        parts.fragment = nil
        return parts.url?.absoluteString ?? url.absoluteString
    }

    static let script = """
    (() => {
      let last = -1, at = 0;
      const tell = (v, now) => {
        if (!(v instanceof HTMLVideoElement) || !isFinite(v.duration) || v.duration < 60) return;
        const t = Math.floor(v.currentTime);
        if (!now && Math.abs(t - last) < 5 && Date.now() - at < 5000) return;
        last = t; at = Date.now();
        window.webkit.messageHandlers.atlastMediaTime.postMessage({ t, d: Math.floor(v.duration), url: location.href, now });
      };
      addEventListener('timeupdate', e => tell(e.target, false), true);
      addEventListener('pause', e => tell(e.target, true), true);
      addEventListener('seeked', e => tell(e.target, true), true);
    })();
    """

    static func seekScript(_ seconds: Int) -> String {
        """
        (() => {
          const t = \(seconds);
          const main = () => [...document.querySelectorAll('video')].sort((a, b) => b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight)[0];
          // Protected video (Netflix and the like): its site goes back to where you were by itself, and its player
          // breaks when anyone else moves it.
          const go = v => { if (!v.mediaKeys && v.currentTime < t - 3) v.currentTime = t; };
          let tries = 0;
          const look = () => {
            const v = main();
            if (v) { if (v.mediaKeys) return; if (v.readyState >= 1) go(v); else v.addEventListener('loadedmetadata', () => go(v), { once: true }); return; }
            if (++tries < 30) setTimeout(look, 500);
          };
          look();
        })();
        """
    }
}

private extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}
