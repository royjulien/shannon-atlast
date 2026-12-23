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
    var body = new Element('body');
    var video = new HTMLMediaElement('video');
    Object.assign(video, { paused: false, readyState: 4, isConnected: true, ended: false, muted: false, loop: false,
      top: 0, getBoundingClientRect() { return { left: 0, top: this.top, right: 1000, bottom: this.top + 600 }; },
      play() { this.paused = false; fire('play', { target: this }); return { catch() {} }; }, pause() { this.paused = true; fire('pause', { target: this }); } });
    var document = { querySelectorAll: () => [video], activeElement: body };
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
        #expect(!paused(c, after: "answers = false; space(); pass(300)"))
        #expect(paused(c, after: "pass(300)"))
        #expect(!paused(c, after: "pass(10); space(); pass(600)"))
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
        \(PlayerAnswers.mediaKeyScript)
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
}
