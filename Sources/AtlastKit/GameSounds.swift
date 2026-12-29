import WebKit

/// The sounds a page makes itself, note by note: a chess move, a game, a ping. (A film or a song is a video or audio
/// element, and none of this is about those.)
///
/// WebKit puts a page to sleep once it has been out of sight for a while (8 minutes at most), but leaves its sound output running. The
/// output goes on asking for sound the page can't make. Awake again, the page makes all of what was asked at once, far
/// more than the 3 seconds the output can hold; the output looks for the first of it, long gone, and finds nothing, ever
/// again. The page still plays its sounds and WebKit still says so, yet nothing is heard until the tab is closed: even
/// loading the page again keeps the same dead output.
///
/// So a page whose sound output runs isn't put to sleep. Chrome doesn't either. specs/TabSound.tla is the whole of it.
///
/// Never touch the page's outputs themselves. From 0.2.41 to 0.2.46 a page also got a new output now and then, by asking
/// for another number of speakers (`destination.channelCount`) and back. In WebKit that alone can cut a page's sound off:
/// what it plays through a volume that was silent just then is never heard again, nor ends. Chess went quiet that way.
@MainActor
final class GameSounds: NSObject, WKScriptMessageHandler {
    static let shared = GameSounds()
    static let world = WKContentWorld.world(name: "atlast-sounds")

    static func install(in content: WKUserContentController) {
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        content.addUserScript(WKUserScript(source: pageScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        content.add(shared, contentWorld: world, name: "atlastSounds")
    }

    /// The frames whose sound output runs, for each page that has any.
    private final class Page: NSObject { var frames: Set<String> = [] }
    private let pages = NSMapTable<WKWebView, Page>.weakToStrongObjects()

    static func areOn(in webView: WKWebView) -> Bool {
        shared.pages.object(forKey: webView)?.frames.isEmpty == false
    }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let words = (message.body as? String)?.split(separator: " "), words.count == 2, let webView = message.webView else { return }
            let frame = String(words[0]), page = pages.object(forKey: webView) ?? Page()
            switch words[1] {
            case "on":
                page.frames.insert(frame)
                pages.setObject(page, forKey: webView)
                keepAwake(webView, message.frameInfo)
            case "off": page.frames.remove(frame)
            default: break
            }
        }
    }

    /// Another page is there now: what the last one said is over, even if it had no time to say so.
    func left(_ webView: WKWebView) { pages.removeObject(forKey: webView) }

    /// WebKit lets no page sleep that still has a script to answer, and this one answers once the output stops, or the
    /// page goes. (The page's own setting for sleep, inactiveSchedulingPolicy, is only read as its process starts.)
    /// Out of sight it's still slowed down like any other: only never stopped.
    private func keepAwake(_ webView: WKWebView, _ frame: WKFrameInfo) {
        webView.callAsyncJavaScript("await atlastSoundsRun", arguments: [:], in: frame, in: Self.world) { _ in }
    }

    /// Says when the page's outputs start and stop.
    static let script = """
    (() => {
      const id = Math.random().toString(36).slice(2);
      let on = false, over = () => {};
      const say = word => { try { window.webkit.messageHandlers.atlastSounds.postMessage(id + ' ' + word); } catch {} };
      const runs = () => { over(); window.atlastSoundsRun = new Promise(done => over = done); say('on'); };
      const stops = () => { over(); say('off'); };
      addEventListener('atlastsoundson', () => { on = true; runs(); });
      addEventListener('atlastsoundsoff', () => { on = false; stops(); });
      addEventListener('pagehide', () => { if (on) stops(); });
      addEventListener('pageshow', e => { if (on && e.persisted) runs(); });
    })();
    """

    /// The page's side: whether any sound output it makes runs. It only looks.
    static let pageScript = """
    (() => {
      const all = new Set();
      let on = false;
      const look = () => {
        let now = false;
        for (const ref of all) { const c = ref.deref(); if (!c || c.state === 'closed') all.delete(ref); else if (c.state === 'running') now = true; }
        if (now !== on) { on = now; dispatchEvent(new Event(on ? 'atlastsoundson' : 'atlastsoundsoff')); }
      };
      const watched = new Map(); // its older name may be the very same thing
      for (const name of ['AudioContext', 'webkitAudioContext']) {
        const Own = window[name];
        if (typeof Own !== 'function') continue;
        if (watched.has(Own)) { window[name] = watched.get(Own); continue; }
        const Watched = new Proxy(Own, {
          construct(target, args, self) {
            const c = Reflect.construct(target, args, self);
            try { all.add(new WeakRef(c)); c.addEventListener('statechange', look); look(); } catch {}
            return c;
          }
        });
        window[name] = Watched;
        watched.set(Own, Watched);
        try { Own.prototype.constructor = Watched; } catch {}
      }
    })();
    """
}

#if DEBUG
extension AtlastWindow {
    /// Every tab: whether it may sleep, its process, its sound outputs, what the tab says, and what `js` gives there.
    public func debugSounds(_ js: String) async -> String {
        var lines: [String] = []
        for tab in AppState.shared.allTabs where tab.webView.url != nil {
            if js == "mute" { tab.soundWatch?.mute(true) }
            let view = tab.webView, preferences = view.configuration.preferences
            // As before 0.2.41: nobody hears that its output runs.
            if js == "old", tab.title.hasSuffix("Old") { _ = try? await view.evaluateJavaScript("dispatchEvent(new Event('atlastsoundsoff'))") }
            let policy = switch preferences.inactiveSchedulingPolicy { case .suspend: "sleeps"; case .throttle: "slows"; default: "awake" }
            let said = ["", "old", "mute"].contains(js) ? "" : "\((try? await view.callAsyncJavaScript("return String(\(js))", arguments: [:], in: nil, contentWorld: .page)) ?? "-")"
            lines.append("\(tab.title) \(policy) pid \(view.value(forKey: "_webProcessIdentifier") ?? 0) outputs \(GameSounds.areOn(in: view)) sound \(tab.playingSound) media \(tab.media) muted \(tab.muted) \(said)")
        }
        return lines.joined(separator: "\n")
    }
}
#endif
