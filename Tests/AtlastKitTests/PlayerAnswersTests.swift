import Foundation
import JavaScriptCore
import Testing
@testable import AtlastKit

/// The page's side of PlayerAnswers, on a pretend page: a clock moved by hand, one video, and events that say they
/// come from a person.
@MainActor
@Suite struct PlayerAnswersTests {
    private static let page = """
    var window = this, innerWidth = 1000, innerHeight = 600, scrollY = 0, now = 0, timers = [], listeners = {};
    var performance = { now: () => now };
    var setTimeout = (run, wait) => { timers.push({ at: now + wait, run }); return timers.length; };
    var clearTimeout = id => { if (id && timers[id - 1]) timers[id - 1].run = null; };
    var pass = ms => { now += ms; for (const t of timers) if (t.run && t.at <= now) { const run = t.run; t.run = null; run(); } };
    var addEventListener = (type, run) => (listeners[type] ||= []).push(run);
    class Element { constructor(kind, label) { this.kind = kind; this.label = label; this.title = ''; this.textContent = label || ''; this.id = ''; }
      getAttribute(name) { return name === 'aria-label' ? this.label : null; }
      matches(css) { return this.kind === 'body' ? false : css.split(', ').includes(this.kind); } }
    class HTMLMediaElement extends Element {}
    class Event { constructor(type, how) { this.type = type; this.defaultPrevented = false; } preventDefault() { this.defaultPrevented = true; } stopImmediatePropagation() {} }
    class MouseEvent extends Event {}
    var dispatchEvent = e => { fire(e.type, e); return !e.defaultPrevented; };
    var body = new Element('body');
    var video = new HTMLMediaElement('video');
    Object.assign(video, { paused: false, readyState: 4, isConnected: true, ended: false, muted: false, loop: false,
      top: 0, getBoundingClientRect() { return { left: 0, top: this.top, right: 1000, bottom: this.top + 600 }; },
      play() { if (this.paused) { this.paused = false; fire('play', { target: this }); } return { catch() {} }; }, pause() { if (!this.paused) { this.paused = true; fire('pause', { target: this }); } },
      volume: 1, currentTime: 2000, src: 'blob:film', dispatchEvent(e) { e.target = this; return dispatchEvent(e); } });
    var buttons = [], middle = null;
    var document = { querySelectorAll: css => css === 'video' ? [video] : buttons, activeElement: body, addEventListener() {}, hasFocus: () => true, elementFromPoint: () => middle };
    var fire = (type, e) => { for (const run of listeners[type] || []) run(e); };
    var person = (at, more) => Object.assign({ isTrusted: true, button: 0, clientX: 500, clientY: 300, detail: 1, composedPath: () => [at, body] }, more);
    var answers = true;   // whether the page's own player listens
    var toggle = () => { if (answers) video.paused ? video.play() : video.pause(); };
    var space = (at = body, held = 80) => { fire('keydown', person(at, { key: ' ' })); if (at === body) toggle(); pass(held); fire('keyup', person(at, { key: ' ' })); };
    var click = (at = body, detail = 1) => { fire('pointerdown', person(at, { detail })); pass(80); fire('click', person(at, { detail })); toggle(); };
    """

    private func start(_ script: String) -> JSContext {
        let context = JSContext()!
        context.exceptionHandler = { _, error in Issue.record("\(error?.toString() ?? "?")") }
        context.evaluateScript(Self.page)
        context.evaluateScript(script)
        return context
    }

    private func paused(_ context: JSContext, after script: String) -> Bool { context.evaluateScript(script + "; video.paused").toBool() }

    @Test func aPageThatAnswersIsLeftAlone() {
        let c = start(PlayerAnswers.script)
        #expect(paused(c, after: "space(); pass(2000)"))
        #expect(!paused(c, after: "space(); pass(2000)"))
        #expect(paused(c, after: "click(); pass(2000)"))
    }

    @Test func spaceAnswersWhenThePageDoesNot() {
        let c = start(PlayerAnswers.script)
        #expect(!paused(c, after: "answers = false; space(); pass(200)"))
        #expect(paused(c, after: "pass(300)"))
        #expect(!paused(c, after: "pass(10); space(); pass(600)"))
    }

    /// Netflix's player only believes its video plays once "playing" is said, and doesn't pause one it thinks is paused.
    @Test func playingIsSaidWhenWebKitForgets() {
        let c = start(PlayerAnswers.script + """
        ; var said = 0; addEventListener('playing', () => { said++; });
        var run = ms => { for (let t = 0; t < ms; t += 20) { pass(20); if (!video.paused) video.currentTime += 0.02; } };
        """)
        func said(_ script: String) -> Int32 { c.evaluateScript("said = 0; \(script); said").toInt32() }
        #expect(said("video.readyState = 2; video.pause(); video.play(); run(100)") == 1)
        #expect(said("run(6000)") == 0)
        // It's still short of data: its clock doesn't move until it comes, later than the first looks.
        #expect(said("video.pause(); video.play(); pass(5000)") == 0)
        #expect(said("video.currentTime += 1; fire('timeupdate', { target: video })") == 1)
        // Healthy, WebKit says it itself.
        #expect(said("video.readyState = 4; video.pause(); video.play(); run(2000)") == 0)
        // Paused again before it was said.
        #expect(said("video.readyState = 2; video.pause(); video.play(); video.pause(); run(2000)") == 0)
        // Short of data while it plays: not while the last of it may be running out, nor for a jump.
        #expect(said("video.readyState = 4; video.play(); video.readyState = 2; fire('waiting', { target: video }); run(500)") == 0)
        #expect(said("video.currentTime = 9000; fire('seeking', { target: video }); run(500)") == 0)
        #expect(said("run(700)") == 1)
    }

    @Test func spaceElsewhereIsNotForTheVideo() {
        let c = start(PlayerAnswers.script + "; answers = false")
        #expect(!paused(c, after: "space(new Element('input')); pass(900)"))
        #expect(!paused(c, after: "space(new Element('button', 'Next episode')); pass(900)"))
        #expect(!paused(c, after: "scrollY = 0; space(); scrollY = 500; pass(900)")) // it scrolled the page
        #expect(!paused(c, after: "scrollY = 0; space(); video.top = -200; pass(900)")) // it scrolled the part the video is in
        #expect(!paused(c, after: "video.top = 0; space(body, 900); pass(900)")) // held: twice the speed
        #expect(paused(c, after: "space(new Element('button', 'Pause')); pass(900)"))
    }

    @Test func aClickOnPauseAnswers() {
        let c = start(PlayerAnswers.script + "; answers = false")
        #expect(!paused(c, after: "click(new Element('button', 'Play next episode')); pass(900)"))
        #expect(paused(c, after: "click(new Element('button', 'Pause (k)')); pass(900)"))
    }

    @Test func aClickOnThePictureAnswersAtTheSecond() {
        let c = start(PlayerAnswers.script)
        // Where such a click never did anything, it still doesn't.
        #expect(!paused(c, after: "answers = false; click(); pass(900); click(); pass(900)"))
        #expect(paused(c, after: "answers = true; click(); pass(900)"))
        #expect(!paused(c, after: "click(); pass(900)"))
        // The first may have closed a menu.
        #expect(!paused(c, after: "answers = false; click(); pass(900)"))
        #expect(paused(c, after: "click(); pass(900)"))
        // Twice is full screen.
        #expect(paused(c, after: "click(); click(body, 2); fire('dblclick', {}); pass(900)"))
    }

    @Test func aBackgroundVideoOrACallIsNot() {
        let c = start(PlayerAnswers.script + "; answers = false")
        #expect(!paused(c, after: "video.muted = true; video.loop = true; space(); pass(900)"))
        #expect(!paused(c, after: "video.muted = false; video.srcObject = {}; space(); pass(900)"))
    }

    @Test func theMacsKeyAnswersToo() {
        let c = start("""
        var set = {}; class MediaSession { setActionHandler(action, run) { set[action] = run; } }; window.MediaSession = MediaSession;
        \(PlayerAnswers.pageScript)
        \(PlayerAnswers.script)
        var session = new MediaSession(), asked = [];
        for (const action of ['play', 'pause', 'nexttrack']) session.setActionHandler(action, () => { asked.push(action); if (answers) action === 'play' ? video.play() : video.pause(); });
        """)
        // Not one that never played here: the page's handler is for something else.
        #expect(!paused(c, after: "answers = false; set.pause({}); pass(900)"))
        #expect(paused(c, after: "answers = true; fire('playing', { target: video }); pass(10); set.pause({}); pass(900)"))
        #expect(!paused(c, after: "answers = false; set.play({}); pass(900)"))
        #expect(paused(c, after: "pass(10); set.pause({}); pass(900)"))
        // Paused by hand right after the key: it stays so. Twice the key: only the last counts.
        #expect(paused(c, after: "pass(10); set.play({}); pass(100); video.play(); pass(100); video.pause(); pass(900)"))
        #expect(!paused(c, after: "pass(10); set.pause({}); pass(200); set.play({}); pass(900)"))
        #expect(paused(c, after: "asked.length = 3; video.pause(); true"))
        #expect(c.evaluateScript("set.nexttrack({}); asked.join()").toString() == "pause,pause,play,nexttrack")
        #expect(c.evaluateScript("session.setActionHandler('pause', null); String(set.pause)").toString() == "null")
        #expect(c.evaluateScript("String(MediaSession.prototype.setActionHandler).includes('mainVideo')").toBool() == false)
    }

    /// Netflix, as far as a page can ask it: its own player, with its own idea of whether you're watching, and the next
    /// episode waiting beside it.
    private static let netflix = """
    var asked = [], minds = {};
    var player = (id, at) => { minds[id] = { paused: id !== 'watch-1' }; return {
      getCurrentTime: () => at === null ? video.currentTime * 1000 + 40 : at, isPaused: () => minds[id].paused,
      play() { asked.push(id + ' play'); minds[id].paused = false; if (id === 'watch-1') video.play(); },
      pause() { asked.push(id + ' pause'); minds[id].paused = true; if (id === 'watch-1') video.pause(); } }; };
    var players = { 'watch-2': player('watch-2', 2000), 'watch-1': player('watch-1', null) };
    var netflix = { appContext: { state: { playerApp: { getAPI: () => ({ videoPlayer: { getAllPlayerSessionIds: () => Object.keys(players), getVideoPlayerBySessionId: id => players[id] } }) } } } };
    \(PlayerAnswers.pageScript)
    \(PlayerAnswers.script)
    answers = false;
    """

    @Test func theSitesOwnPlayerIsTold() {
        let c = start(Self.netflix)
        #expect(paused(c, after: "space(); pass(600)"))
        #expect(c.evaluateScript("asked.join()").toString() == "watch-1 pause")
        #expect(!paused(c, after: "pass(500); space(); pass(600)"))
        #expect(c.evaluateScript("asked.join() + minds['watch-1'].paused").toString() == "watch-1 pause,watch-1 playfalse")
        #expect(c.evaluateScript("minds['watch-2'].paused").toBool()) // the next episode still waits
    }

    @Test func aPlayerThatThinksOtherwiseIsPutRight() {
        let c = start(Self.netflix)
        #expect(paused(c, after: "minds['watch-1'].paused = true; space(); pass(600); pass(500)"))
        #expect(c.evaluateScript("minds['watch-1'].paused").toBool())
        // Pressed again right after, and the page answers that one: it isn't undone.
        #expect(paused(c, after: "space(); pass(500); fire('keydown', person(body, { key: ' ' })); video.pause(); pass(80); fire('keyup', person(body, { key: ' ' })); pass(3000)"))
        // Its player does nothing at all: the video is moved.
        #expect(!paused(c, after: "players['watch-1'].play = players['watch-1'].pause = () => {}; space(); pass(600); pass(500)"))
    }

    /// Netflix holds a click for 300 ms, in case a second one makes it full screen: its own count of the clicks.
    @Test func netflixDoesNotWaitForASecondClick() {
        let c = start(Self.netflix + """
        ; minds['watch-1'].paused = false; var count = 0, wait, full = 0, event;
        var picture = Object.assign(new Element('div'), { dispatchEvent(e) { deliver(Object.assign(e, { composedPath: () => [picture, body] })); } });
        var deliver = e => {
          const outer = event; event = e;
          let stopped = false; e.stopImmediatePropagation = () => { stopped = true; };
          fire('click', e);
          if (!stopped) { count++; wait ||= window.setTimeout(() => { wait = 0; if (count > 1) full++; else minds['watch-1'].paused ? players['watch-1'].play() : players['watch-1'].pause(); count = 0; }, 300); }
          event = outer;
        };
        var tap = (more) => deliver(person(picture, Object.assign({ timeStamp: now }, more)));
        """)
        #expect(paused(c, after: "tap(); pass(1)"))
        #expect(!paused(c, after: "pass(1000); tap(); pass(1)"))
        // Twice: full screen, and the film as it was. A third in a row is nothing.
        #expect(!paused(c, after: "pass(1000); tap(); pass(150); tap({ detail: 2 }); pass(1)"))
        #expect(c.evaluateScript("full").toInt32() == 1)
        #expect(!paused(c, after: "pass(100); tap({ detail: 3 }); pass(1000)"))
        // Slower than Netflix's own time for it: two clicks.
        #expect(paused(c, after: "tap(); pass(1); pass(400); tap({ detail: 2 }); pass(400); tap({ detail: 3 }); pass(1)"))
        #expect(c.evaluateScript("full").toInt32() == 1)
        // Elsewhere than on the picture, its own time stands.
        #expect(paused(c, after: "pass(1000); tap({ clientY: 900 }); pass(200)"))
        #expect(!paused(c, after: "pass(100)"))
        #expect(c.evaluateScript("window.setTimeout(() => {}, 300); timers.at(-1).at - now").toInt32() == 300)
    }

    @Test func playedFromElsewhereTheSiteIsTold() {
        let c = start(Self.netflix)
        #expect(c.evaluateScript("minds['watch-1'].paused = true; video.paused = true; video.play(); pass(1100); minds['watch-1'].paused").toBool() == false)
        #expect(!paused(c, after: "pass(5000)"))
        // Paused again in the meantime: it stays so.
        #expect(paused(c, after: "minds['watch-1'].paused = true; video.pause(); video.play(); pass(500); video.pause(); pass(5000)"))
        #expect(c.evaluateScript("asked.join()").toString() == "watch-1 play")
    }

    @Test func aPlayerShutInTheMiddleOfTheFilmStartsAgain() {
        let shut = "video.paused = false; fire('timeupdate', { target: video }); video.volume = 0; video.muted = true; fire('volumechange', { target: video }); pass(1100); pass(1600)"
        let button = "var pressed = 0; var play = new Element('button', 'Play'); play.getBoundingClientRect = () => ({ left: 460, top: 260, right: 540, bottom: 340, width: 80, height: 80 }); play.click = () => { pressed++; }; buttons = [play];"
        let c = start(PlayerAnswers.script + ";" + "answers = false; pass(5000);" + button)
        #expect(paused(c, after: shut)) // its button did nothing: at least the picture stops with the sound
        #expect(c.evaluateScript("pressed").toInt32() == 1)
        // You turned the sound off yourself.
        #expect(!paused(c, after: "video.muted = false; video.volume = 1; pass(3000); fire('keydown', person(body, { key: 'm' })); \(shut)"))
        #expect(c.evaluateScript("pressed").toInt32() == 1)
        // The site only turned it down: no play button in sight.
        #expect(!paused(c, after: "buttons = []; video.muted = false; video.volume = 1; pass(3000); \(shut)"))
        // Which leaves it as it was for you: it still pauses and plays.
        #expect(paused(c, after: "video.controls = true; pass(3000); space(); pass(600)"))
        #expect(!paused(c, after: "pass(3000); space(); pass(600)"))
    }

    /// 2026-12-28: Netflix shut its player as its tab came back, an hour into a pause. Play ran the video it had left
    /// behind, without sound.
    @Test func aPlayerShutWhilePausedIsStartedByItsSite() {
        let shut = "video.muted = false; video.volume = 1; video.paused = false; fire('timeupdate', { target: video }); video.paused = true; pass(5000); video.volume = 0; video.muted = true; video.mediaKeys = {}; fire('volumechange', { target: video }); pass(3000)"
        let button = "answers = false; var pressed = 0, loaded = 0; var play = new Element('button', 'Play'); play.getBoundingClientRect = () => ({ left: 460, top: 260, right: 540, bottom: 340, width: 80, height: 80 }); play.click = () => { pressed++; }; buttons = [play]; var location = { hostname: 'www.netflix.com', reload() { loaded++; } };"
        for press in ["space()", "click()", "atlastTell(true)", "video.play()"] {
            let c = start(button + PlayerAnswers.script)
            func count(_ script: String) -> String { c.evaluateScript(script + "; pressed + ' ' + loaded").toString() }
            #expect(paused(c, after: shut))
            #expect(count("0") == "0 0") // paused by you: not started for you
            #expect(paused(c, after: "\(press); pass(600); pass(1600)"), "\(press)")
            #expect(count("0") == "1 0", "\(press)")
            // Its button gave it its sound back.
            #expect(!paused(c, after: "video.muted = false; video.volume = 1; fire('volumechange', { target: video }); video.play(); pass(9000)"), "\(press)")
            #expect(count("0") == "1 0", "\(press)")
            // Its button does nothing: the page is loaded again.
            #expect(count("\(shut); \(press); pass(600); pass(8000)") == "2 1", "\(press)")
        }
    }

    /// Pressed by you, the site's button isn't pressed again; and if it did nothing, the page is loaded again.
    @Test func theButtonOfAShutPlayerIsPressedOnce() {
        let c = start("answers = false; var pressed = 0, loaded = 0; var play = new Element('button', 'Play'); play.click = () => { pressed++; }; play.getBoundingClientRect = () => ({ left: 460, top: 260, right: 540, bottom: 340, width: 80, height: 80 }); buttons = [play]; var location = { hostname: 'www.netflix.com', reload() { loaded++; } };" + PlayerAnswers.script)
        #expect(paused(c, after: "fire('timeupdate', { target: video }); video.pause(); pass(5000); video.mediaKeys = {}; video.volume = 0; video.muted = true; fire('volumechange', { target: video }); pass(3000); click(play); pass(600); pass(2000)"))
        #expect(c.evaluateScript("pressed + ' ' + loaded").toString() == "0 0")
        #expect(c.evaluateScript("pass(8000); pressed + ' ' + loaded").toString() == "0 1")
    }

    @Test func turnedDownBySomeOtherSiteItStillPlays() {
        let c = start("answers = false;" + PlayerAnswers.script)
        #expect(paused(c, after: "fire('timeupdate', { target: video }); video.pause(); pass(5000); video.mediaKeys = {}; video.volume = 0; video.muted = true; fire('volumechange', { target: video }); pass(3000)"))
        #expect(!paused(c, after: "space(); pass(600)"))
    }
}

@Suite struct SafariVersionTests {
    @Test func itsThisMacsOwn() {
        #expect(Atlast.safariVersion("26.6.2", mac: (26, 6)) == "26.6.2")
        #expect(Atlast.safariVersion("26.4", mac: (26, 3)) == "26.4")
        #expect(Atlast.safariVersion(nil, mac: (26, 6)) == "26.6")
        #expect(Atlast.safariVersion("beta 3", mac: (27, 0)) == "27.0")
        #expect(Atlast.userAgent.contains(" Version/\(Atlast.safariVersion) Safari/605.1.15"))
        #expect(Atlast.safariVersion.hasPrefix("26.") || Atlast.safariVersion > "27")
    }
}
