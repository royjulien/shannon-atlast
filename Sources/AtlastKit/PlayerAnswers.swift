import WebKit

/// Space, a click on play or pause, and the Mac's play/pause key always answer. A site's own player can stop
/// listening while its video plays on (Netflix does now and then, until you reload): the key reaches the page, and
/// nothing happens. So when one of them should have played or paused the page's main video and, a moment later,
/// nothing at all has changed, the browser does it. A page that answers never notices.
///
/// The site's own player is told, where it has a way to (Netflix), rather than its video moved behind its back: one
/// that goes on thinking it's paused shuts itself after half an hour, in the middle of the film: no sound, a play
/// button, and the picture still going. A site that shuts it all the same is started again where it was. Shut while the
/// film was paused (Netflix, after a while, or as you come back to its tab), it's started again when you press play: the
/// video it left behind would only play without sound.
///
/// Why a player stops listening: WebKit can go on believing a protected video is short of data once its keys change
/// in the middle of the film. It plays, but from then on "playing" is never said when it starts again after a pause.
/// The site goes on thinking it's paused, so pausing does nothing. So it's said for WebKit (`unsaid`, below).
@MainActor
final class PlayerAnswers: NSObject, WKScriptMessageHandler {
    static let shared = PlayerAnswers()
    static let world = WKContentWorld.world(name: "atlast-player")

    static func install(in content: WKUserContentController) {
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        content.addUserScript(WKUserScript(source: pageScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        content.add(shared, contentWorld: world, name: "atlastPlayer")
    }

    /// When the browser had to answer for a page, or start its player again: the site, what was pressed and what came
    /// of it, to find out why a player stopped listening. Nothing from a private window.
    static let file = Atlast.support.appending(path: "player-answers.log")

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let words = message.body as? String, let webView = message.webView,
                  let tab = AppState.shared.allTabs.first(where: { $0.webView === webView }), !tab.isPrivate else { return }
            SmallLog.add("\(message.frameInfo.securityOrigin.host) \(words.prefix(200))", to: Self.file)
        }
    }

    /// What became of it: the site has no way to be asked; its player was told; or the site had shut its player, and is
    /// starting it again.
    enum Told: String { case noWay, told, restarted }

    /// Plays or pauses the page's main video through the site's own player.
    static func tell(_ webView: WKWebView, play: Bool) async -> Told {
        let told = try? await webView.callAsyncJavaScript("return globalThis.atlastTell ? atlastTell(play) : ''", arguments: ["play": play], in: nil, contentWorld: world)
        return (told as? String).flatMap(Told.init) ?? .noWay
    }

    /// How long the page has to answer before the browser does: a key, then a click (which may first wait for a
    /// second one, for full screen).
    static let keyWait = 250, clickWait = 500
    /// How long the site's own player has, once told, before its video is moved for it. It does so at once, or not.
    static let toldWait = 60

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
      // A video that runs again, its clock moving, while WebKit still says it's short of data: "playing" never came.
      // After a wait for data, a full second has to pass, as the last of what it had may still be running out.
      let unsaid = null, look = null;
      const said = () => { clearTimeout(look); unsaid = null; };
      const listen = () => {
        clearTimeout(look);
        if (!unsaid) return;
        const { v, need, at } = unsaid;
        if (v.seeking) unsaid.from = v.currentTime;
        if (v.paused || v.ended || !v.isConnected || v.readyState > 2) return said(); // WebKit says it itself
        if (v.currentTime - unsaid.from >= need) { said(); v.dispatchEvent(new Event('playing')); return; }
        if (performance.now() - at < 3000) look = setTimeout(listen, 40); // then as its clock moves
      };
      for (const type of ['play', 'waiting']) addEventListener(type, e => {
        const v = e.target;
        if (!(v instanceof HTMLMediaElement) || (type === 'waiting' && unsaid)) return;
        unsaid = { v, from: v.currentTime, need: type === 'play' ? 0.03 : 1, at: performance.now() };
        listen();
      }, true);
      for (const type of ['playing', 'pause', 'emptied', 'ended']) addEventListener(type, e => { if (unsaid && e.target === unsaid.v) said(); }, true);
      addEventListener('timeupdate', e => { if (unsaid && e.target === unsaid.v) listen(); }, true);
      addEventListener('seeking', e => { if (unsaid && e.target === unsaid.v) unsaid.from = e.target.currentTime; }, true);

      const note = words => { try { window.webkit.messageHandlers.atlastPlayer.postMessage(words); } catch {} };
      const say = (v, play) => !v.dispatchEvent(new Event(play ? 'atlastplay' : 'atlastpause', { cancelable: true })); // the page's side answers it, below
      const move = (v, play) => { if (v.isConnected && !v.ended && v.paused === play) play ? v.play().catch(() => {}) : v.pause(); };
      let thought = '', shown = performance.now();
      addEventListener('atlastthinks', () => { thought = ', it thought so already'; }, true);
      document.addEventListener('visibilitychange', () => { shown = performance.now(); });
      let settling = null;
      const answer = (v, play, how) => {
        thought = '';
        clearTimeout(settling);
        if (play && isShut(v) && restart(v, how)) return;
        const since = performance.now(), told = say(v, play), at = document.activeElement;
        const what = `${how} ${play ? 'play' : 'pause'}${thought}, shown ${Math.round((performance.now() - shown) / 1000)} s ago${document.hasFocus() ? '' : ', no keyboard'}, in ${at ? at.tagName : '-'}`;
        // Not once it moved, or you pressed again: that's the last word.
        if (told) settling = setTimeout(() => { note(`${what}: told, ${v.paused === play ? 'nothing came' : 'done'}`); if (changed < since) move(v, play); }, \(toldWait));
        else { note(`${what}: moved`); move(v, play); }
      };
      globalThis.atlastTell = play => {
        const v = main();
        if (!v || v.paused !== play) return 'noWay';
        if (play && isShut(v) && restart(v, 'and asked')) return 'restarted';
        return say(v, play) ? 'told' : 'noWay';
      };
      addEventListener('atlastkeyplay', e => answer(e.target, true, 'key'), true);
      addEventListener('atlastkeypause', e => answer(e.target, false, 'key'), true);

      let misses = 0;             // presses in a row the page didn't answer
      let pictureAnswers = false; // a click on the picture has played or paused it here
      let waiting = null, pressed = null;
      const forget = () => { clearTimeout(waiting); clearTimeout(settling); waiting = pressed = null; };

      // A press: the video as it was then. Held down, it means something else (twice the speed), so it's nothing.
      const press = v => ({ v, paused: v.paused, at: performance.now(), y: scrollY, top: v.getBoundingClientRect().top });
      const watch = (was, wait, act, how, answered) => {
        clearTimeout(waiting);
        waiting = setTimeout(() => {
          waiting = null;
          const v = was.v;
          if (v.paused !== was.paused || changed >= was.at) { misses = 0; if (v.paused !== was.paused && answered) answered(); return; }
          if (!v.isConnected || v.ended || main() !== v) return;
          if (scrollY !== was.y || Math.abs(v.getBoundingClientRect().top - was.top) > 2) return; // it scrolled the page, or the part of it the video is in
          misses++;
          if (act()) answer(v, was.paused, how);
        }, wait);
      };

      const words = el => (el.getAttribute('aria-label') || el.title || el.textContent || '').trim();
      const names = el => [el.id, el.getAttribute('class'), el.getAttribute('data-uia'), el.getAttribute('data-testid')].join(' ');
      const pressable = el => el instanceof Element && el.matches('button, a[href], [role=button], summary, input, select, [role^=menuitem], [role=option], [role=tab], [role=slider], [role=checkbox], [role=switch]');
      const isPlay = el => /^(play|pause)( video)?( \\(\\w+\\)| keyboard shortcut \\w+)?$/i.test(words(el)) || /(play-?pause|play-button|play-control|playbutton|control-(play|pause)|blocked-play)\\b/i.test(names(el));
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
        if (performance.now() - was.at < 400) watch(was, \(keyWait), () => !typing(document.activeElement), 'space');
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
        if (button) { if (isPlay(button) && !button.disabled) watch(was, \(clickWait), () => !(isShut(was.v) && giveUp(was.v)), 'button'); return; } // a shut player's own button: once is enough
        if (typing(e.composedPath()[0]) || !inside(was.v.getBoundingClientRect(), e.clientX, e.clientY, 0)) return;
        if (e.detail > 1) { forget(); return; } // a double click: full screen
        // One click may only have closed a menu, so the browser steps in at the second that did nothing.
        watch(was, \(clickWait), () => isShut(was.v) || (pictureAnswers && misses > 1), 'picture', () => { pictureAnswers = true; });
      }, true);
      addEventListener('dblclick', forget, true);

      // The site shut its player: it silences the video, shows a play button, and forgets about the picture. The video
      // it leaves behind can still be played, without sound, so nothing plays it: the site's own button starts the film
      // again where it was. At once if it was running; if it was paused, when you press play. Not when you did something
      // just then: M silences it too.
      const heard = new WeakSet(), shut = new WeakSet();
      let person = -1e9, restarted = -1e9;
      for (const type of ['keydown', 'pointerdown', 'click']) addEventListener(type, e => { if (e.isTrusted) person = performance.now(); }, true);
      for (const type of ['playing', 'timeupdate']) addEventListener(type, e => { const v = e.target; if (v instanceof HTMLMediaElement && !v.muted && v.volume > 0) heard.add(v); }, true);
      const silenced = v => v.muted && v.volume === 0 && v.isConnected;
      const isShut = v => shut.has(v) && silenced(v);
      const again = /(^|\\.)netflix\\.com$/.test(globalThis.location?.hostname); // goes back to where you were by itself
      const giveUp = (v, wait = 8000) => { if (again) setTimeout(() => { if (isShut(v)) { note('still shut: loaded again'); location.reload(); } }, wait); return true; };
      // Whether there was a way to.
      const restart = (v, how) => {
        if (performance.now() - restarted < 3000) return true; // it's on its way
        restarted = performance.now();
        const r = v.getBoundingClientRect(), x = (r.left + r.right) / 2, y = (r.top + r.bottom) / 2;
        const size = el => { const b = el.getBoundingClientRect(); return b.width * b.height; };
        const button = [...document.querySelectorAll('button, [role=button]')].find(b => {
          const at = b.getBoundingClientRect();
          return size(b) > 0 && !b.disabled && isPlay(b) && !/pause/i.test(words(b)) && inside(r, at.left + at.width / 2, at.top + at.height / 2, 0);
        });
        // Or whatever is drawn in the middle of the picture, if it's small enough to be a button.
        const middle = document.elementFromPoint(x, y), drawn = middle && middle !== v && size(middle) < size(v) / 10 ? middle : null;
        note(`shut ${how}: ${button ? 'its button' : drawn ? 'the middle' : 'no button'}, ${middle ? middle.tagName + ' ' + names(middle).trim().slice(0, 80) : '-'}`);
        if (button) button.click();
        else if (drawn) drawn.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, view: window, clientX: x, clientY: y }));
        else if (how === 'while playing' || !again) { shut.delete(v); restarted = -1e9; return false; } // it only turned it down
        setTimeout(() => { if (isShut(v) && !v.paused) v.pause(); }, 1500);
        return giveUp(v, button || drawn ? 8000 : 0);
      };
      addEventListener('volumechange', e => {
        const v = e.target;
        if (!(v instanceof HTMLMediaElement)) return;
        if (!silenced(v)) { shut.delete(v); return; }
        if (!heard.has(v) || !(v.mediaKeys || String(v.src).startsWith('blob:')) || performance.now() - person < 1500) return;
        heard.delete(v);
        shut.add(v);
        if (!v.paused) setTimeout(() => { if (isShut(v) && !v.paused) restart(v, 'while playing'); }, 1000);
      }, true);
      // Played all the same: the Mac's own play key, Control Center.
      addEventListener('play', e => { if (isShut(e.target)) restart(e.target, 'and played'); }, true);
    })();
    """

    /// The page's side. First, the site's own player, where it has one that can be asked: played or paused by it, its
    /// picture, its buttons and its idea of whether you're watching stay together. Then the Mac's play/pause key and
    /// Control Center, which go to what the page set for them: the same watch, around that, for the video that played
    /// last here: a page's handler may be for something else.
    static let pageScript = """
    (() => {
      \(mainVideo)
      // Netflix: the one whose place is the video's, as the next episode waits beside it.
      const own = v => {
        try {
          const all = window.netflix.appContext.state.playerApp.getAPI().videoPlayer;
          const players = all.getAllPlayerSessionIds().map(id => all.getVideoPlayerBySessionId(id)).filter(p => p && typeof p.play === 'function' && typeof p.pause === 'function');
          const off = p => { const at = Number(p.getCurrentTime()); return isFinite(at) ? Math.abs(at - v.currentTime * 1000) : Infinity; };
          const near = players.sort((a, b) => off(a) - off(b))[0];
          return near && off(near) < 5000 ? near : null;
        } catch { return null; }
      };
      const thinksPaused = p => { try { return Boolean(p.isPaused ? p.isPaused() : p.getPaused()); } catch { return null; } };
      const tell = (p, play) => {
        // Already so, in its mind: the other way first, or it does nothing.
        if (thinksPaused(p) === !play) { dispatchEvent(new Event('atlastthinks')); play ? p.pause() : p.play(); }
        play ? p.play() : p.pause();
      };
      for (const play of [true, false]) addEventListener(play ? 'atlastplay' : 'atlastpause', e => {
        e.stopImmediatePropagation();
        const p = own(e.target);
        if (!p) return;
        try { tell(p, play); e.preventDefault(); } catch {}
      }, true);

      // Netflix holds a click on the picture for 300 ms, in case a second one makes it full screen. Its own answer
      // comes at once instead. At a second click within its time, the film goes on as it was, and the click it has
      // already answered is given again, so it counts two: full screen.
      let first = null, held = [], full = -1e9, hurries = false;
      const hurry = () => {
        if (hurries) return;
        hurries = true;
        window.setTimeout = new Proxy(window.setTimeout, {
          apply(target, self, args) {
            const [run, wait, ...more] = args;
            if (typeof run !== 'function' || !(wait >= 150 && wait <= 350) || !held.includes(window.event)) return Reflect.apply(target, self, args);
            if (first) first.answered = true;
            return Reflect.apply(target, self, [run, 0, ...more]);
          }
        });
      };
      addEventListener('click', e => {
        if (!window.netflix || !e.isTrusted) return;
        const was = first, v = e.button || e.metaKey || e.ctrlKey || e.altKey || e.shiftKey ? null : main();
        first = null;
        held = [];
        if (!v || e.composedPath().some(el => el instanceof Element && el.matches('button, a[href], input, [role=button], [role=slider], [role^=menuitem], [role=dialog]'))) return;
        const r = v.getBoundingClientRect();
        if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) return;
        if (e.timeStamp - full < 300) { e.stopImmediatePropagation(); return; } // a third
        hurry();
        if (!was || !was.answered || was.v !== v || e.timeStamp - was.at >= 300) {
          first = { v, at: e.timeStamp, paused: v.paused, answered: false };
          held = [e];
          return;
        }
        if (v.paused !== was.paused) {
          const p = own(v), play = !was.paused;
          try { p ? tell(p, play) : play ? v.play().catch(() => {}) : v.pause(); } catch {}
        }
        full = e.timeStamp;
        const again = new MouseEvent('click', { bubbles: true, cancelable: true, composed: true, view: window, detail: 1, clientX: e.clientX, clientY: e.clientY });
        held = [e, again];
        e.composedPath()[0].dispatchEvent(again);
      }, true);

      // Played from elsewhere (Control Center, headphones): a player that still thinks it's paused is told.
      let look = null;
      addEventListener('play', e => {
        const v = e.target;
        if (!(v instanceof HTMLMediaElement) || !window.netflix) return;
        let tries = 0;
        const check = () => {
          const p = v.paused || v.ended || !v.isConnected ? null : own(v);
          if (!p || thinksPaused(p) !== true) return;
          try { p.play(); } catch {}
          if (++tries < 3) look = setTimeout(check, 2000);
        };
        clearTimeout(look);
        look = setTimeout(check, 1000);
      }, true);

      const proto = window.MediaSession && MediaSession.prototype, set = proto && proto.setActionHandler;
      if (!set) return;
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
              if (changed < at && v.isConnected && !v.ended && v.paused !== wanted) v.dispatchEvent(new Event(wanted ? 'atlastkeypause' : 'atlastkeyplay'));
            }, \(clickWait));
            return handler.apply(this, details);
          }]);
        }
      });
    })();
    """
}
