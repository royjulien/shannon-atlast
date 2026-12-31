import Foundation
import WebKit

/// The `run` tool: a whole job in one call. Claude writes a short async JavaScript program against a small
/// page API (go to, click, type, wait, read) and Atlast runs it here, step after step, at the browser's own
/// speed, instead of one model turn per click. The program lives in the app, not in the page, so it keeps
/// going across page loads and tabs. Each step is the same one the single tools do, the pointer and
/// "Claude is …" line included.
@MainActor
final class BrowserScript {
    private let session: Session
    private let browser: Browser
    private let engine = ScriptEngine()
    private var tab: BrowserTab
    private var stopped: String?
    private var finish: CheckedContinuation<(ok: Bool, value: String), Never>?
    private var steps = 0
    /// Its steps under way: stopped with it, and so is a question one of them asked you.
    private var going: [Int: Task<Void, Never>] = [:]

    /// How long a program may run, by default and at most.
    static let usualLimit: Double = 120
    static let longestLimit: Double = 900

    private init(session: Session, browser: Browser, tab: BrowserTab) {
        self.session = session
        self.browser = browser
        self.tab = tab
    }

    static func run(_ code: String, timeout: Double, session: Session, browser: Browser, tab: BrowserTab) async -> [String: Any] {
        let script = BrowserScript(session: session, browser: browser, tab: tab)
        return await script.start(code, timeout: min(max(timeout, 1), longestLimit))
    }

    private func start(_ code: String, timeout: Double) async -> [String: Any] {
        let began = Date.now
        let outcome = await withTaskCancellationHandler { await withCheckedContinuation { (done: CheckedContinuation<(ok: Bool, value: String), Never>) in
            finish = done
            // Pausing it, or closing the chat, stops it at once, even when it asks for nothing. So does its time limit,
            // which doesn't run while it waits for you.
            Task { @MainActor [weak self] in
                var left = timeout, last = Date.now
                while let self, finish != nil {
                    do { try ClaudeTools.gate(session) } catch { return end(ok: false, (error as? ToolError)?.message ?? "Stopped.") }
                    if session.question == nil { left -= Date.now.timeIntervalSince(last) }
                    last = .now
                    guard left > 0 else {
                        return end(ok: false, "Stopped after \(Int(timeout)) s. Pass a longer timeout (up to \(Int(Self.longestLimit))) if it needs more.")
                    }
                    try? await Task.sleep(for: .seconds(min(left, 0.3)))
                }
            }
            // Held until it's over: the engine answers to it.
            engine.start(prelude: Self.prelude, code: code, step: { id, op, json in self.call(id, op, json) }, done: { ok, value in self.end(ok: ok, value) })
        } } onCancel: {
            Task { @MainActor in self.end(ok: false, "Stopped.") }
        }
        let logs = engine.logs
        engine.stop(stopped ?? "Over.")
        going = [:]
        let seconds = Date.now.timeIntervalSince(began)
        var out: [String] = []
        out.append((outcome.ok ? "Done" : "Failed") + " in \(String(format: "%.1f", seconds)) s, \(steps) step\(steps == 1 ? "" : "s").")
        if !outcome.ok { out.append("Error: " + outcome.value) }
        else if outcome.value != "null" { out.append("Result: " + String(outcome.value.prefix(20_000)) + (outcome.value.count > 20_000 ? " … (cut)" : "")) }
        if !logs.isEmpty { out.append("Log:\n" + logs.joined(separator: "\n")) }
        // Where it ended up, so the next step needs no snapshot.
        if let page = try? await ClaudeTools.page(tab, full: !outcome.ok) { out.append(page) }
        if session.tabs.contains(where: { $0 === tab }) { session.activeTabID = tab.id }
        return outcome.ok ? ClaudeTools.text(out.joined(separator: "\n\n")) : ClaudeTools.error(out.joined(separator: "\n\n"))
    }

    private func end(ok: Bool, _ value: String) {
        guard let done = finish else { return }
        finish = nil
        // Over by itself, what it started without waiting for goes on (a last click).
        if !ok {
            stopped = value
            going.values.forEach { $0.cancel() }
        }
        done.resume(returning: (ok, value))
    }

    // MARK: The bridge

    private func call(_ id: Int, _ op: String, _ json: String) {
        let args = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        going[id] = Task { @MainActor in
            defer { going[id] = nil }
            do {
                let value = try await self.perform(op, args)
                self.reply(id, ok: true, value)
            } catch let failure as ToolError {
                self.reply(id, ok: false, failure.message)
            } catch let refusal as ProfileRefusal {
                self.reply(id, ok: false, refusal.message)
            } catch {
                self.reply(id, ok: false, error.localizedDescription)
            }
        }
    }

    private func reply(_ id: Int, ok: Bool, _ value: Any?) {
        guard finish != nil else { return }
        let encoded: String
        if let value, JSONSerialization.isValidJSONObject(["v": value]),
           let data = try? JSONSerialization.data(withJSONObject: ["v": value]) {
            encoded = String(decoding: data, as: UTF8.self)
        } else {
            encoded = "{\"v\":null}"
        }
        engine.answer(id, ok: ok, ok ? encoded : (value as? String ?? "failed"))
    }

    // MARK: What a program can do

    private func target(_ args: [String: Any]) throws -> BrowserTab {
        guard let ref = args["tab"] as? String, !ref.isEmpty else { return tab }
        guard let found = session.tabs.first(where: { $0.claudeRef == ref }) else { throw ToolError(message: "No tab \(ref).") }
        return found
    }

    /// A ref for what the program names: a ref (e12), "css=…", or what a person would read on it.
    private func ref(_ wanted: Any?, in tab: BrowserTab) async throws -> String {
        guard let wanted = wanted as? String, !wanted.isEmpty else { throw ToolError(message: "Say what to act on: a ref like e12, visible text, or css=…") }
        if wanted.range(of: #"^e\d+$"#, options: .regularExpression) != nil { return wanted }
        guard let found = try await ClaudeTools.value(tab, Automation.find, ["target": wanted]) as? String else {
            throw ToolError(message: "Nothing on the page matches “\(wanted)”.")
        }
        return found
    }

    private func perform(_ op: String, _ args: [String: Any]) async throws -> Any? {
        if let stopped { throw ToolError(message: stopped) }
        try ClaudeTools.gate(session)
        steps += 1
        let tab = try target(args)
        tab.wakeForUse()
        if op != "open", op != "sleep" { try ClaudeTools.gate(tab) }
        switch op {
        case "goto":
            try await ClaudeTools.go(tab, to: args["url"] as? String ?? "", session: session)
            await ClaudeTools.settle(tab, max: 8, navigating: true)
            return tab.url?.absoluteString
        case "click", "type", "select", "press", "waitFor", "scroll":
            var step = args
            step["action"] = ["select": "type", "waitFor": "wait_for"][op] ?? op
            let aimed = ["click", "type", "select"].contains(op) || op == "press" && args["target"] != nil
            if aimed { step["ref"] = try await ref(args["target"], in: tab) }
            try await ClaudeTools.perform(step, in: tab, session: session, browser: browser)
            return nil
        case "text":
            return try await ClaudeTools.value(tab, "return (document.body?.innerText || '').slice(0, 200000)")
        case "snapshot":
            return try await ClaudeTools.page(tab, full: true)
        case "table":
            return try await ClaudeTools.value(tab, Automation.table, ["selector": args["selector"] as? String ?? ""])
        case "eval":
            // The page's own world, as eval_js: its variables and frameworks are there.
            return try await ClaudeTools.pageCode(tab, args["code"] as? String ?? "", ["arg": args["arg"] ?? NSNull()], upTo: Self.longestLimit)
        case "info":
            return ["url": tab.url?.absoluteString ?? "", "title": tab.displayTitle, "tab": tab.claudeRef ?? ""]
        case "open":
            return try await ClaudeTools.open(args["url"] as? String, session: session, browser: browser, max: 8).claudeRef
        case "close":
            browser.close(tab)
            return nil
        case "sleep":
            steps -= 1
            let ms = min(max((args["ms"] as? NSNumber)?.doubleValue ?? 0, 0), 60_000)
            try? await Task.sleep(for: .milliseconds(Int(ms)))
            return nil
        default:
            throw ToolError(message: "Unknown step \(op).")
        }
    }

    /// The API a program sees.
    static let prelude = """
    let __next = 0; const __pending = new Map();
    function __req(op, args) {
      return new Promise((resolve, reject) => {
        const id = ++__next; __pending.set(id, { resolve, reject });
        __swift(id, op, JSON.stringify(args || {}));
      });
    }
    function __resolve(id, ok, value) {
      const p = __pending.get(id); if (!p) return; __pending.delete(id);
      ok ? p.resolve(JSON.parse(value).v) : p.reject(Object.assign(new Error(value), { __step: true }));
    }
    function __page(tab) {
      return {
        get tab() { return tab; },
        goto: (url) => __req('goto', { tab, url }),
        back: () => __req('goto', { tab, url: 'back' }),
        reload: () => __req('goto', { tab, url: 'reload' }),
        click: (target, o) => __req('click', Object.assign({ tab, target }, o)),
        type: (target, text, o) => __req('type', Object.assign({ tab, target, text: String(text) }, o)),
        select: (target, option, o) => __req('select', Object.assign({ tab, target, text: String(option) }, o)),
        press: (key, target, o) => __req('press', Object.assign({ tab, key, target }, o)),
        waitFor: (text, o) => __req('waitFor', Object.assign({ tab, text: String(text) }, o)),
        scroll: (direction) => __req('scroll', { tab, direction: direction || 'down' }),
        text: () => __req('text', { tab }),
        snapshot: () => __req('snapshot', { tab }),
        table: (selector) => __req('table', { tab, selector }),
        eval: (code, arg) => __req('eval', { tab, code: typeof code === 'function' ? 'return (' + code + ')(arg)' : String(code), arg }),
        info: () => __req('info', { tab }),
        close: () => __req('close', { tab }),
      };
    }
    const page = __page(null);
    const browser = { open: async (url) => __page(await __req('open', { url })), tab: (ref) => __page(ref) };
    const sleep = (ms) => __req('sleep', { ms });
    const log = (...parts) => __log(parts.map(p => typeof p === 'string' ? p : JSON.stringify(p)).join(' '));
    const console = { log, info: log, warn: log, error: log };
    """
}
