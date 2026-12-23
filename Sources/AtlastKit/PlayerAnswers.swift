import WebKit

/// Space, a click on play or pause, and the Mac's play/pause key always answer. A site's own player can stop
/// listening while its video plays on (Netflix does now and then, until you reload): the key reaches the page, and
/// nothing happens. So when one of them should have played or paused the page's main video and, a moment later,
/// nothing at all has changed, the browser plays or pauses it itself. A page that answers never notices.
@MainActor
enum PlayerAnswers {
    static let world = WKContentWorld.world(name: "atlast-player")

    static func install(in content: WKUserContentController) {
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        content.addUserScript(WKUserScript(source: mediaKeyScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
    }

    /// How long the page has to answer before the browser does: a key, then a click (which may first wait for a
    /// second one, for full screen).
    static let keyWait = 450, clickWait = 700

    /// The page's main video, in both scripts: the biggest one on screen, big enough to be what you're watching. Not a
    /// call (its picture isn't something you pause), nor a silent one going round and round behind a page's words.
    private static let mainVideo = """
    const main = () => {
        let best = null, size = innerWidth * innerHeight / 5;
        for (const v of document.querySelectorAll('video')) {
          if (v.srcObject || v.readyState < 2 || (v.muted && v.loop) || (v.muted && !v.mediaKeys && !v.controls)) continue;
          const r = v.getBoundingClientRect();
          const w = Math.min(r.right, innerWidth) - Math.max(r.left, 0), h = Math.min(r.bottom, innerHeight) - Math.max(r.top, 0);
          if (w > 0 && h > 0 && w * h >= size) { best = v; size = w * h; }
        }
        return best;
      };
    """

    static let script = """
    (() => {
      \(mainVideo)
      let changed = -1;           // when a video last played, paused, jumped or changed speed, whoever did it
      for (const type of ['play', 'pause', 'ended', 'emptied', 'seeking', 'waiting', 'ratechange']) {
        addEventListener(type, e => { if (e.target instanceof HTMLMediaElement) changed = performance.now(); }, true);
      }
      let misses = 0;             // presses in a row the page didn't answer
      let pictureAnswers = false; // a click on the picture has played or paused it here
      let waiting = null, pressed = null;
      const forget = () => { clearTimeout(waiting); waiting = pressed = null; };

      // A press: the video as it was then. Held down, it means something else (twice the speed), so it's nothing.
      const press = v => ({ v, paused: v.paused, at: performance.now(), y: scrollY, top: v.getBoundingClientRect().top });
      const watch = (was, wait, act, answered) => {
        clearTimeout(waiting);
        waiting = setTimeout(() => {
          waiting = null;
          const v = was.v;
          if (v.paused !== was.paused || changed >= was.at) { misses = 0; if (v.paused !== was.paused && answered) answered(); return; }
          if (!v.isConnected || v.ended || main() !== v) return;
          if (scrollY !== was.y || Math.abs(v.getBoundingClientRect().top - was.top) > 2) return; // it scrolled the page, or the part of it the video is in
          misses++;
          if (act()) was.paused ? v.play().catch(() => {}) : v.pause();
        }, wait);
      };

      const words = el => (el.getAttribute('aria-label') || el.title || el.textContent || '').trim();
      const names = el => [el.id, el.getAttribute('class'), el.getAttribute('data-uia'), el.getAttribute('data-testid')].join(' ');
      const pressable = el => el instanceof Element && el.matches('button, a[href], [role=button], summary, input, select, [role^=menuitem], [role=option], [role=tab], [role=slider], [role=checkbox], [role=switch]');
      const isPlay = el => /^(play|pause)( video)?( \\(\\w+\\)| keyboard shortcut \\w+)?$/i.test(words(el)) || /(play-?pause|play-button|play-control|playbutton|control-(play|pause))\\b/i.test(names(el));
      const typing = el => el instanceof Element && (el.isContentEditable || el.matches('input, textarea, select, [role=textbox], [role=searchbox], [role=combobox]'));
      const plain = e => e.isTrusted && !e.metaKey && !e.ctrlKey && !e.altKey && !e.shiftKey;

      addEventListener('keydown', e => {
        if (e.key !== ' ' || e.repeat) return;
        forget();
        if (!plain(e) || typing(e.composedPath()[0])) return;
        const button = e.composedPath().find(pressable), v = main();
        if (v && (!button || isPlay(button))) pressed = press(v); // Space on another button presses that one
      }, true);
      addEventListener('keyup', e => {
        const was = pressed;
        if (e.key !== ' ' || !was) return;
        pressed = null;
        if (performance.now() - was.at < 400) watch(was, \(keyWait), () => !typing(document.activeElement));
      }, true);

      const inside = (r, x, y, by) => x >= r.left - by && x <= r.right + by && y >= r.top - by && y <= r.bottom + by;
      addEventListener('pointerdown', e => {
        if (e.detail < 2) forget();
        const v = plain(e) && !e.button ? main() : null;
        pressed = v && inside(v.getBoundingClientRect(), e.clientX, e.clientY, 90) ? press(v) : null;
      }, true);
      addEventListener('click', e => {
        const was = pressed;
        pressed = null;
        if (!was || !plain(e) || e.button || performance.now() - was.at > 400) return;
        const button = e.composedPath().find(pressable);
        if (button) { if (isPlay(button) && !button.disabled) watch(was, \(clickWait), () => true); return; }
        if (typing(e.composedPath()[0]) || !inside(was.v.getBoundingClientRect(), e.clientX, e.clientY, 0)) return;
        if (e.detail > 1) { forget(); return; } // a double click: full screen
        // One click may only have closed a menu, so the browser steps in at the second that did nothing.
        watch(was, \(clickWait), () => pictureAnswers && misses > 1, () => { pictureAnswers = true; });
      }, true);
      addEventListener('dblclick', forget, true);
    })();
    """

    /// The Mac's play/pause key, and Control Center: they go to what the page set for them. The same watch, around that,
    /// for the video that played last here: a page's handler may be for something else.
    static let mediaKeyScript = """
    (() => {
      const proto = window.MediaSession && MediaSession.prototype, set = proto && proto.setActionHandler;
      if (!set) return;
      \(mainVideo)
      let changed = -1, last = null, waiting = null;
      for (const type of ['play', 'playing', 'pause', 'ended', 'emptied', 'seeking', 'waiting', 'ratechange']) {
        addEventListener(type, e => {
          if (!(e.target instanceof HTMLMediaElement)) return;
          changed = performance.now();
          if (type.startsWith('play')) last = e.target;
        }, true);
      }
      proto.setActionHandler = new Proxy(set, {
        apply(target, self, args) {
          const [action, handler] = args;
          if ((action !== 'play' && action !== 'pause') || typeof handler !== 'function') return Reflect.apply(target, self, args);
          return Reflect.apply(target, self, [action, function (...details) {
            const v = main(), wanted = action === 'pause', at = performance.now();
            clearTimeout(waiting);
            if (v && v === last && v.paused !== wanted) waiting = setTimeout(() => {
              if (changed < at && v.isConnected && !v.ended && v.paused !== wanted) wanted ? v.pause() : v.play().catch(() => {});
            }, \(clickWait));
            return handler.apply(this, details);
          }]);
        }
      });
    })();
    """
}
