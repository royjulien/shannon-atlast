import Foundation
import JavaScriptCore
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
    private let context: JSContext
    private var tab: BrowserTab
    private var logs: [String] = []
    private var stopped: String?
    private var finish: CheckedContinuation<(ok: Bool, value: String), Never>?
    private var steps = 0

    /// How long a program may run, by default and at most.
    static let usualLimit: Double = 120
    static let longestLimit: Double = 900

    private init(session: Session, browser: Browser, tab: BrowserTab) {
        self.session = session
        self.browser = browser
        self.tab = tab
        context = JSContext()!
    }

    static func run(_ code: String, timeout: Double, session: Session, browser: Browser, tab: BrowserTab) async -> [String: Any] {
        let script = BrowserScript(session: session, browser: browser, tab: tab)
        return await script.start(code, timeout: min(max(timeout, 1), longestLimit))
    }

    private func start(_ code: String, timeout: Double) async -> [String: Any] {
        let began = Date.now
        install()
        let outcome = await withCheckedContinuation { (done: CheckedContinuation<(ok: Bool, value: String), Never>) in
            finish = done
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                self?.end(ok: false, "Stopped after \(Int(timeout)) s. Pass a longer timeout (up to \(Int(Self.longestLimit))) if it needs more.")
            }
            context.evaluateScript("(async () => {\n" + code + "\n})().then(r => __done(true, r === undefined ? 'null' : JSON.stringify(r)), e => __done(false, (e && e.message) ? e.message + (!e.__step && e.line > 1 ? ' (line ' + (e.line - 1) + ')' : '') : String(e)))")
        }
        let seconds = Date.now.timeIntervalSince(began)
        var out: [String] = []
        out.append((outcome.ok ? "Done" : "Failed") + " in \(String(format: "%.1f", seconds)) s, \(steps) step\(steps == 1 ? "" : "s").")
        if !outcome.ok { out.append("Error: " + outcome.value) }
        else if outcome.value != "null" { out.append("Result: " + String(outcome.value.prefix(20_000)) + (outcome.value.count > 20_000 ? " … (cut)" : "")) }
        if !logs.isEmpty { out.append("Log:\n" + logs.suffix(200).joined(separator: "\n")) }
        // Where it ended up, so the next step needs no snapshot.
        if let page = try? await ClaudeTools.page(tab, full: !outcome.ok) { out.append(page) }
        session.activeTabID = tab.id
        return outcome.ok ? ClaudeTools.text(out.joined(separator: "\n\n")) : ClaudeTools.error(out.joined(separator: "\n\n"))
    }

    private func end(ok: Bool, _ value: String) {
        guard let done = finish else { return }
        finish = nil
        if !ok { stopped = value }
        done.resume(returning: (ok, value))
    }

    // MARK: The bridge

    private func install() {
        context.exceptionHandler = { [weak self] _, exception in
            let message = exception?.toString() ?? "error"
            MainActor.assumeIsolated { self?.end(ok: false, message) }
        }
        let done: @convention(block) (Bool, String) -> Void = { [weak self] ok, value in
            MainActor.assumeIsolated { self?.end(ok: ok, value) }
        }
        let log: @convention(block) (String) -> Void = { [weak self] line in
            MainActor.assumeIsolated { self?.logs.append(String(line.prefix(2000))) }
        }
        let call: @convention(block) (Int, String, String) -> Void = { [weak self] id, op, json in
            MainActor.assumeIsolated { self?.call(id, op, json) }
        }
        context.setObject(done, forKeyedSubscript: "__done" as NSString)
        context.setObject(log, forKeyedSubscript: "__log" as NSString)
        context.setObject(call, forKeyedSubscript: "__swift" as NSString)
        context.evaluateScript(Self.prelude)
    }

    private func call(_ id: Int, _ op: String, _ json: String) {
        let args = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        Task { @MainActor in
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
        context.objectForKeyedSubscript("__resolve")?.call(withArguments: [id, ok, ok ? encoded : (value as? String ?? "failed")])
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
        if session.paused { throw ToolError(message: "The user paused you in the browser.") }
        steps += 1
        let tab = try target(args)
        var step = args
        switch op {
        case "goto":
            try ClaudeTools.go(tab, to: args["url"] as? String ?? "", session: session)
            await ClaudeTools.settle(tab, max: 8, navigating: true)
            return tab.url?.absoluteString
        case "click", "type", "select", "press":
            if op != "press" || args["target"] != nil { step["ref"] = try await ref(args["target"], in: tab) }
            step["action"] = op
            if op == "select" { step["action"] = "type" }
            try await ClaudeTools.perform(step, in: tab, session: session, browser: browser)
            return nil
        case "waitFor":
            step["action"] = "wait_for"
            try await ClaudeTools.perform(step, in: tab, session: session, browser: browser)
            return nil
        case "scroll":
            step["action"] = "scroll"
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
            do {
                return try await tab.webView.callAsyncJavaScript(args["code"] as? String ?? "", arguments: ["arg": args["arg"] ?? NSNull()],
                                                                 in: nil, contentWorld: .page)
            } catch {
                let message = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription
                throw ToolError(message: message)
            }
        case "info":
            return ["url": tab.url?.absoluteString ?? "", "title": tab.displayTitle, "tab": tab.claudeRef ?? ""]
        case "open":
            let profile = try await session.settleProfile()
            let made = browser.makeTab(in: profile, session: session)
            session.add(made)
            if let input = args["url"] as? String, let url = Atlast.url(from: input) {
                session.record("Opening \(url.host() ?? input)")
                made.webView.load(URLRequest(url: url))
                await ClaudeTools.settle(made, max: 8, navigating: true)
            }
            return made.claudeRef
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
