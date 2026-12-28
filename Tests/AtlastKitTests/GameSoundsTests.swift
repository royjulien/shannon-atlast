import Foundation
import JavaScriptCore
import Testing
@testable import AtlastKit

/// Both sides of GameSounds, on a pretend page with pretend sound outputs, shared as WebKit shares them: one for each
/// number of speakers, there as long as somebody holds it.
@MainActor
@Suite struct GameSoundsTests {
    private static let page = """
    var window = this, now = 0, timers = [], listeners = {}, said = [], made = 0, outputs = {};
    var Date = { now: () => now };
    var setTimeout = (run, wait) => { timers.push({ at: now + wait, run }); };
    var pass = ms => { now += ms; for (const t of timers) if (t.run && t.at <= now) { const run = t.run; t.run = null; run(); } };
    var addEventListener = (type, run) => (listeners[type] ||= []).push(run);
    class Event { constructor(type) { this.type = type; } }
    var dispatchEvent = e => { for (const run of listeners[e.type] || []) run(e); return true; };
    var document = { hidden: false, addEventListener };
    var hide = on => { document.hidden = on; dispatchEvent(new Event('visibilitychange')); };
    window.webkit = { messageHandlers: { atlastSounds: { postMessage: words => said.push(words.split(' ')[1]) } } };
    var hold = n => { outputs[n] ||= { n: 0, id: ++made }; outputs[n].n++; return outputs[n].id; }, drop = n => { if (!--outputs[n].n) delete outputs[n]; };
    class AudioContext {
      constructor(options) { this.options = options; this.state = 'suspended'; this.listeners = []; const c = this; let count = 2; this.output = hold(2);
        this.destination = { get channelCount() { return count; }, set channelCount(n) { if (n === count) return; c.output = hold(n); drop(count); count = n; } }; }
      addEventListener(type, run) { this.listeners.push(run); }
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

    @Test func saysYouAreBackOnlyAfterAWhile() {
        let c = start()
        func said(_ script: String) -> String { c.evaluateScript("said = []; \(script); said.join()").toString() }
        #expect(said("hide(true); pass(60000); hide(false)") == "") // no output
        #expect(said("var a = new window.AudioContext(); a.become('running'); hide(true); pass(5000); hide(false)") == "on")
        #expect(said("hide(true); pass(60000); hide(false)") == "back")
    }

    /// One left on the old output would keep it, and hand it to all the others when they come back to it.
    @Test func allOfThemGetANewOutput() {
        let c = start()
        let first = c.evaluateScript("var a = new window.AudioContext(), b = new window.AudioContext(); a.become('running'); a.output").toInt32()
        #expect(c.evaluateScript("b.output").toInt32() == first)
        c.evaluateScript("dispatchEvent(new Event('atlastsoundsnew')); pass(300)")
        let second = c.evaluateScript("a.output").toInt32()
        #expect(second != first)
        #expect(c.evaluateScript("b.output").toInt32() == second)
        #expect(c.evaluateScript("a.destination.channelCount + b.destination.channelCount").toInt32() == 4)
        // The page asked for something else meanwhile: it keeps that.
        #expect(c.evaluateScript("dispatchEvent(new Event('atlastsoundsnew')); a.destination.channelCount = 6; pass(300); a.destination.channelCount").toInt32() == 6)
    }

    @Test func whenANewOneIsNeeded() {
        #expect(!GameSounds.needsNewOutput(age: 10, wasAway: false, playing: false))
        #expect(GameSounds.needsNewOutput(age: 10, wasAway: true, playing: false))
        #expect(GameSounds.needsNewOutput(age: 601, wasAway: false, playing: false))
        #expect(!GameSounds.needsNewOutput(age: 601, wasAway: true, playing: true)) // not in the middle of a sound
    }
}
