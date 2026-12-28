import WebKit

/// The sounds a page makes itself, note by note: a chess move, a game, a ping. (A film or a song is a video or audio
/// element, and none of this is about those.)
///
/// WebKit puts a page to sleep once it has been out of sight for a while (8 minutes at most), but leaves its sound output running. The
/// output goes on asking for sound the page can't make. Awake again, the page makes all of what was asked at once, far
/// more than the 3 seconds the output can hold; the output looks for the first of it, long gone, and finds nothing, ever
/// again. The page still plays its sounds and WebKit still says so, yet nothing is heard until the tab is closed: even
/// loading the page again keeps the same dead output. Each moment the page is late, on a busy Mac, adds up to the same.
///
/// So a page whose sound output runs isn't put to sleep (Chrome doesn't either), and gets a new output when you come
/// back to it, and now and then. specs/TabSound.tla is the whole of it.
@MainActor
final class GameSounds: NSObject, WKScriptMessageHandler {
    static let shared = GameSounds()
    static let world = WKContentWorld.world(name: "atlast-sounds")

    static func install(in content: WKUserContentController) {
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        content.addUserScript(WKUserScript(source: pageScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        content.add(shared, contentWorld: world, name: "atlastSounds")
    }

    /// A page whose sound output runs, in one frame or several.
    private final class Page: NSObject {
        var frames: [String: WKFrameInfo] = [:]
        /// When its output was last made, and whether you've been away long enough since for it to be behind.
        var made = Date.now
        var wasAway = false
    }
    private let pages = NSMapTable<WKWebView, Page>.weakToStrongObjects()

    static func areOn(in webView: WKWebView) -> Bool {
        shared.pages.object(forKey: webView)?.frames.isEmpty == false
    }

    /// How old an output may get before it's made again; a page late for 3 seconds in all goes quiet.
    static let old: TimeInterval = 600

    static func needsNewOutput(age: TimeInterval, wasAway: Bool, playing: Bool) -> Bool { !playing && (wasAway || age > old) }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let words = (message.body as? String)?.split(separator: " "), words.count == 2, let webView = message.webView else { return }
            let frame = String(words[0]), page = pages.object(forKey: webView) ?? Page()
            switch words[1] {
            case "on":
                if page.frames.isEmpty { page.made = .now; page.wasAway = false }
                page.frames[frame] = message.frameInfo
                pages.setObject(page, forKey: webView)
                keepAwake(webView, message.frameInfo)
            case "off": page.frames[frame] = nil
            case "back": page.wasAway = true
            default: return
            }
            refresh(webView)
            keepLooking()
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

    private var withOutputs: [(view: WKWebView, page: Page)] {
        pages.keyEnumerator().compactMap { $0 as? WKWebView }.compactMap { view in
            pages.object(forKey: view).flatMap { $0.frames.isEmpty ? nil : (view, $0) }
        }
    }

    /// A new output if it needs one, never in the middle of a sound. Tabs that share a process (one opened from the
    /// other) share its output too: any left on the old one would keep it for all.
    func refresh(_ webView: WKWebView) {
        let process = webView.process
        let sharing = withOutputs.filter { $0.view === webView || (process != 0 && $0.view.process == process) }
        guard Self.needsNewOutput(age: sharing.map { -$0.page.made.timeIntervalSinceNow }.max() ?? 0, wasAway: sharing.contains { $0.page.wasAway },
                                  playing: sharing.contains { $0.view.isPlayingSound }) else { return }
        for (view, page) in sharing {
            page.made = .now
            page.wasAway = false
            for frame in page.frames.values {
                view.evaluateJavaScript("dispatchEvent(new Event('atlastsoundsnew'))", in: frame, in: Self.world) { _ in }
            }
        }
    }

    private var looking: Task<Void, Never>?
    /// While any output runs: one that got old in silence is made again before the page's next sound.
    private func keepLooking() {
        guard looking == nil, !withOutputs.isEmpty else { return }
        looking = Task { [weak self] in
            while let self, !self.withOutputs.isEmpty {
                self.withOutputs.forEach { self.refresh($0.view) }
                try? await Task.sleep(for: .seconds(60))
            }
            self?.looking = nil
        }
    }

    /// Says when the page's outputs start and stop, and when you're back after a while away.
    static let script = """
    (() => {
      const id = Math.random().toString(36).slice(2), away = 30000;
      let on = false, left = 0, over = () => {};
      const say = word => { try { window.webkit.messageHandlers.atlastSounds.postMessage(id + ' ' + word); } catch {} };
      const runs = () => { over(); window.atlastSoundsRun = new Promise(done => over = done); say('on'); };
      const stops = () => { over(); say('off'); };
      addEventListener('atlastsoundson', () => { on = true; runs(); });
      addEventListener('atlastsoundsoff', () => { on = false; stops(); });
      addEventListener('pagehide', () => { if (on) stops(); });
      addEventListener('pageshow', e => { if (on && e.persisted) runs(); });
      document.addEventListener('visibilitychange', () => {
        if (document.hidden) { left = Date.now(); return; }
        if (on && left && Date.now() - left > away) say('back');
      });
    })();
    """

    /// The page's side: every sound output it makes, and whether one runs. A new one is made by asking for another
    /// number of speakers, then for the first again once the old one is gone; all of the page's at once, as they share it.
    static let pageScript = """
    (() => {
      const all = new Set(), later = window.setTimeout.bind(window);
      let on = false;
      const each = run => { for (const ref of all) { const c = ref.deref(); if (!c || c.state === 'closed') all.delete(ref); else run(c); } };
      const look = () => {
        let now = false;
        each(c => { if (c.state === 'running') now = true; });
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
      addEventListener('atlastsoundsnew', () => {
        const back = [];
        each(c => {
          const out = c.destination, was = out.channelCount, other = was === 1 ? 2 : 1;
          try { out.channelCount = other; back.push([out, was, other]); } catch {}
        });
        if (back.length) later(() => { for (const [out, was, other] of back) { try { if (out.channelCount === other) out.channelCount = was; } catch {} } }, 200);
      });
    })();
    """
}

extension WKWebView {
    fileprivate var process: Int32 { responds(to: NSSelectorFromString("_webProcessIdentifier")) ? (value(forKey: "_webProcessIdentifier") as? Int32) ?? 0 : 0 }

    /// It's making sound, as WebKit sees it.
    var isPlayingSound: Bool { responds(to: NSSelectorFromString("_isPlayingAudio")) && (value(forKey: "_isPlayingAudio") as? Bool) ?? false }
}

#if DEBUG
extension AtlastWindow {
    /// Every tab: whether it may sleep, its process, its sound outputs, what the tab says, and what `js` gives there.
    public func debugSounds(_ js: String) async -> String {
        var lines: [String] = []
        for tab in AppState.shared.allTabs where tab.webView.url != nil {
            let view = tab.webView, preferences = view.configuration.preferences
            // As before 0.2.41: nobody hears that its output runs.
            if js == "old", tab.title.hasSuffix("Old") { _ = try? await view.evaluateJavaScript("dispatchEvent(new Event('atlastsoundsoff'))") }
            let policy = switch preferences.inactiveSchedulingPolicy { case .suspend: "sleeps"; case .throttle: "slows"; default: "awake" }
            let said = js.isEmpty || js == "old" ? "" : "\((try? await view.callAsyncJavaScript("return String(\(js))", arguments: [:], in: nil, contentWorld: .page)) ?? "-")"
            lines.append("\(tab.title) \(policy) pid \(view.value(forKey: "_webProcessIdentifier") ?? 0) outputs \(GameSounds.areOn(in: view)) sound \(tab.playingSound) media \(tab.media) muted \(tab.muted) \(said)")
        }
        return lines.joined(separator: "\n")
    }
}
#endif
