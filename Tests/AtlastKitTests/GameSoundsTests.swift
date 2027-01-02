import Foundation
import JavaScriptCore
import Testing
@testable import AtlastKit

/// Both sides of GameSounds, on a pretend page with pretend sound outputs, shared as WebKit shares them: one for each
/// number of speakers and rate, there as long as somebody holds it.
@MainActor
@Suite struct GameSoundsTests {
    private static let page = """
    var window = this, now = 0, closed = 0, timers = [], listeners = {}, said = [], made = 0, outputs = {};
    var Date = { now: () => now };
    var setTimeout = (run, wait) => { timers.push({ at: now + wait, run }); };
    var pass = ms => { now += ms; for (const t of timers) if (t.run && t.at <= now) { const run = t.run; t.run = null; run(); } };
    var addEventListener = (type, run) => (listeners[type] ||= []).push(run);
    class MessageChannel { constructor() { const c = this; this.port1 = {}; this.port2 = { postMessage() { setTimeout(() => c.port1.onmessage(), 0); } }; } }
    class Event { constructor(type) { this.type = type; } }
    var dispatchEvent = e => { for (const run of listeners[e.type] || []) run(e); return true; };
    var document = { hidden: false, addEventListener };
    var hide = on => { document.hidden = on; dispatchEvent(new Event('visibilitychange')); };
    window.webkit = { messageHandlers: { atlastSounds: { postMessage: words => said.push(words.split(' ')[1]) } } };
    var hold = n => { outputs[n] ||= { n: 0, id: ++made }; outputs[n].n++; return outputs[n].id; }, drop = n => { if (!--outputs[n].n) delete outputs[n]; };
    class AudioContext {
      constructor(options) { this.options = options; this.state = 'suspended'; this.listeners = []; const c = this; let count = 2; const key = n => n + '@' + (options?.sampleRate || 0); this.output = hold(key(2));
        this.reaches = true; // what's connected to it is heard: WebKit forgets it all when the number changes, until something is connected anew
        this.destination = { get channelCount() { return count; }, set channelCount(n) { if (n > 6) throw 'too many'; if (n === count) return; c.output = hold(key(n)); drop(key(count)); count = n; c.reaches = false; } }; }
      createGain() { const c = this; return { connect(to) { if (to === c.destination) c.reaches = true; }, disconnect() { c.left = (c.left || 0) + 1; } }; }
      addEventListener(type, run) { this.listeners.push(run); }
      suspend() { return Promise.resolve(); }
      close() { this.state = 'closed'; closed++; return Promise.resolve(); }
      become(state) { this.state = state; for (const run of this.listeners) run(); }
    }
    var Own = AudioContext; window.AudioContext = AudioContext; window.webkitAudioContext = AudioContext;
    """

    private func start() -> JSContext {
        let context = JSContext()!
        context.exceptionHandler = { _, error in Issue.record("\(error?.toString() ?? "?")") }
        context.evaluateScript(Self.page)
        context.evaluateScript(GameSounds.pageScript)
        context.evaluateScript(GameSounds.script)
        return context
    }

    @Test func saysWhenAnOutputRuns() {
        let c = start()
        func said(_ script: String) -> String { c.evaluateScript("said = []; \(script); said.join()").toString() }
        #expect(said("var a = new window.AudioContext({ sampleRate: 1 }), b = new window.AudioContext()") == "")
        #expect(said("a.become('running'); b.become('running')") == "on")
        #expect(said("a.become('suspended')") == "")
        #expect(said("b.become('closed')") == "off")
        #expect(said("a.become('running'); dispatchEvent(new Event('pagehide'))") == "on,off")
        #expect(said("dispatchEvent(Object.assign(new Event('pageshow'), { persisted: true }))") == "on")
    }

    /// What the app waits for, which keeps the page from sleeping: there while an output runs, over once none does.
    @Test func thePageIsHeldAwakeWhileAnOutputRuns() {
        let c = start()
        func over(_ script: String) -> Bool {
            c.evaluateScript(script + "; var over = false; window.atlastSoundsRun.then(() => over = true)")
            return c.evaluateScript("over").toBool() // a promise answers once the script before is done
        }
        #expect(!over("var a = new window.AudioContext(); a.become('running')"))
        #expect(!over("dispatchEvent(new Event('visibilitychange'))"))
        #expect(over("a.become('suspended')"))
        #expect(!over("a.become('running')"))
        #expect(over("dispatchEvent(new Event('pagehide'))"))
        #expect(!over("dispatchEvent(Object.assign(new Event('pageshow'), { persisted: true }))"))
    }

    @Test func aPageSeesItsOwnThings() {
        let c = start()
        #expect(c.evaluateScript("""
        var a = new window.AudioContext({ sampleRate: 7 }); class Mine extends window.AudioContext {}; var m = new Mine();
        a instanceof window.AudioContext && a.options.sampleRate === 7 && a.constructor === window.AudioContext && m instanceof Mine
          && m instanceof window.AudioContext && window.webkitAudioContext === window.AudioContext && !String(window.AudioContext).includes('Reflect')
        """).toBool())
    }

    /// Left alone, whatever you do with the tab, until the app asks.
    @Test func makesNoNewOutputByItself() {
        #expect(start().evaluateScript("""
        var a = new window.AudioContext(); a.become('running'); const first = a.output;
        hide(true); pass(3700000); hide(false); pass(3700000); a.output === first && made === 1 && a.destination.channelCount === 2
        """).toBool())
    }

    /// One left on the old output would keep it, and hand it to all the others when they come back to it. And none may be
    /// cut off from the new one, at any moment (chess went silent that way).
    @Test func allOfThemGetANewOutputAndStayConnected() {
        let c = start()
        func number(_ script: String) -> Int32 { c.evaluateScript(script).toInt32() }
        func yes(_ script: String) -> Bool { c.evaluateScript(script).toBool() }
        let first = number("var a = new window.AudioContext(), b = new window.AudioContext(); a.become('running'); a.output")
        #expect(number("b.output") == first)
        #expect(yes("dispatchEvent(new Event('atlastsoundsnew')); pass(1); a.reaches && b.reaches && a.output !== \(first)"))
        #expect(yes("pass(300); a.reaches && b.reaches && a.destination.channelCount === 2 && b.destination.channelCount === 2"))
        #expect(yes("a.output === b.output && a.output !== \(first) && a.left === 2 && (pass(1000), closed) === 1")) // nothing stays behind in the page
        // The page asked for something else meanwhile: it keeps that.
        #expect(number("dispatchEvent(new Event('atlastsoundsnew')); pass(1); a.destination.channelCount = 6; pass(300); a.destination.channelCount") == 6)
    }

    @Test func whenANewOneIsNeeded() {
        #expect(!GameSounds.needsNewOutput(age: 3000, isPlaying: false))
        #expect(GameSounds.needsNewOutput(age: 3601, isPlaying: false))
        #expect(!GameSounds.needsNewOutput(age: 3601, isPlaying: true)) // not in the middle of a sound
        #expect(GameSounds.needsNewOutput(age: 10801, isPlaying: true)) // but music that never stops would go quiet
    }
}
