import WebKit

/// The sounds a page makes itself, note by note: a chess move, a game, a ping. (A film or a song is a video or audio
/// element, and none of this is about those.)
///
/// WebKit hands them to an output in another process, which never catches up: whenever the page is late, it stays that much
/// behind, and it can hold 2 seconds. Once a page has been late for 2 seconds in all, the output looks for sound that's
/// long gone, for ever. The page still plays its sounds and WebKit still says so, yet nothing is heard until the tab is
/// closed: even loading the page again keeps the same dead output. Two things make a page late:
///
/// - It sleeps. WebKit puts a page to sleep once it has been out of sight for a while (8 minutes at most), with its output
///   running. So a page whose output runs isn't put to sleep. Chrome doesn't either.
/// - The Mac is busy: a few thousandths of a second at a time, for hours. (Chess, 2026-12-31, in a tab open for 15 hours.)
///   So a page gets a new output every hour, in a moment of silence. Not more often: WebKit never lets go of the old one
///   while the page's process lives (its thread holds on to it), about a megabyte each time.
///
/// A new one is made by asking for another number of speakers (`destination.channelCount`), then for the first again. In
/// WebKit that alone leaves nothing connected to the output until something is connected to it anew (AudioSummingJunction
/// takes over a list that's only filled then): so something is, at once. From 0.2.41 to 0.2.46 nothing was, and chess went
/// quiet that way. specs/TabSound.tla is the whole of it.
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
    private final class Page: NSObject { var frames: [String: WKFrameInfo] = [:] }
    private let pages = NSMapTable<WKWebView, Page>.weakToStrongObjects()
    /// When each process's output was last made. The next page there can be handed the last one's.
    private var made: [Int32: Date] = [:]

    static func areOn(in webView: WKWebView) -> Bool {
        shared.pages.object(forKey: webView)?.frames.isEmpty == false
    }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let words = (message.body as? String)?.split(separator: " "), words.count == 2, let webView = message.webView else { return }
            let frame = String(words[0]), page = pages.object(forKey: webView) ?? Page()
            switch words[1] {
            case "on":
                page.frames[frame] = message.frameInfo
                pages.setObject(page, forKey: webView)
                keepAwake(webView, message.frameInfo)
                keepLooking()
            case "off": page.frames[frame] = nil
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

    /// How old an output gets before it's made again, in silence; and one that's never silent, whatever it plays.
    static let old: TimeInterval = 3600, oldest: TimeInterval = 3 * 3600

    static func needsNewOutput(age: TimeInterval, isPlaying: Bool) -> Bool { age > (isPlaying ? oldest : old) }

    private var looking: Task<Void, Never>?
    /// While any output runs.
    private func keepLooking() {
        guard looking == nil else { return }
        looking = Task { [weak self] in
            while let self, self.renew() { try? await Task.sleep(for: .seconds(10)) }
            self?.looking = nil
        }
    }

    /// Tabs that share a process (one opened from the other) share its output too: any left on the old one would keep it
    /// for all. False when no output runs.
    private func renew() -> Bool {
        let running = pages.keyEnumerator().compactMap { $0 as? WKWebView }.compactMap { view in
            pages.object(forKey: view).flatMap { $0.frames.isEmpty ? nil : (view: view, frames: $0.frames.values) }
        }
        for (process, sharing) in Dictionary(grouping: running, by: { $0.view.webProcess }) {
            guard let since = made[process] else { made[process] = .now; continue }
            guard Self.needsNewOutput(age: -since.timeIntervalSinceNow, isPlaying: sharing.contains { $0.view.isPlayingSound }) else { continue }
            made[process] = .now
            for (view, frames) in sharing {
                for frame in frames { view.evaluateJavaScript("dispatchEvent(new Event('atlastsoundsnew'))", in: frame, in: Self.world) { _ in } }
            }
        }
        // A number is used again for another process only after a very long time.
        made = made.filter { -$0.value.timeIntervalSinceNow < 2 * Self.oldest }
        return !running.isEmpty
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

    /// The page's side: whether any sound output it makes runs, and new ones for all of them at once, as they share one.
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
      // Another number of speakers, and something connected anew in the same breath, or all of it stays cut off.
      const ask = (c, count) => {
        const joint = c.createGain();
        try { c.destination.channelCount = count; } finally { joint.connect(c.destination); joint.disconnect(); }
      };
      // WebKit only lets go of the old output if that one asks for sound once more after everyone left it, before it
      // stops: else it stays, and is what everyone gets back. Making another output just before keeps it from stopping
      // for long enough. That one is never heard: it has a rate of its own, and never runs.
      let rate = 0;
      const delay = () => {
        const [Own] = watched.keys(), c = new Own({ sampleRate: 40000 + ++rate });
        c.suspend().catch(() => {});
        c.createGain();
        later(() => c.close().catch(() => {}), 1000);
      };
      const { port1, port2 } = new MessageChannel();
      port1.onmessage = () => {
        const back = [];
        each(c => {
          const was = c.destination.channelCount, other = was === 1 ? 2 : 1;
          try { ask(c, other); back.push([c, was, other]); } catch {}
        });
        later(() => { for (const [c, was, other] of back) { try { if (c.destination.channelCount === other) ask(c, was); } catch {} } }, 200);
      };
      addEventListener('atlastsoundsnew', () => { if (on) try { delay(); port2.postMessage(0); } catch {} });
    })();
    """
}

extension WKWebView {
    fileprivate var webProcess: Int32 { responds(to: NSSelectorFromString("_webProcessIdentifier")) ? (value(forKey: "_webProcessIdentifier") as? Int32) ?? 0 : 0 }

    /// It's making sound, as WebKit sees it.
    fileprivate var isPlayingSound: Bool { responds(to: NSSelectorFromString("_isPlayingAudio")) && (value(forKey: "_isPlayingAudio") as? Bool) ?? false }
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
