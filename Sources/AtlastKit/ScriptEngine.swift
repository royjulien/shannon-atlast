import Foundation
import JavaScriptCore

/// Where a `run` program's JavaScript runs: a thread of its own. A program that never lets go (`while (true) {}`)
/// would otherwise take the whole app with it; here it's stopped when its time is up.
final class ScriptEngine: @unchecked Sendable {
    typealias Step = @MainActor (_ id: Int, _ op: String, _ json: String) -> Void
    typealias Done = @MainActor (_ ok: Bool, _ value: String) -> Void

    /// What the thread that may be stuck, and the ones that aren't, both read.
    private final class Shared: @unchecked Sendable {
        private let lock = NSLock()
        private var over = false
        private var lines: [String] = []
        private var why = ""
        let began = ScriptEngine.memory()

        private var ended: (@Sendable (Bool, String) -> Void)?

        /// Told once, however it ends.
        func whenOver(_ then: @escaping @Sendable (Bool, String) -> Void) { lock.withLock { ended = then } }
        func tell(_ ok: Bool, _ value: String) {
            let then = lock.withLock { defer { ended = nil }; return ended }
            then?(ok, value)
        }

        func stop(_ reason: String) {
            lock.withLock { if !over { over = true; why = reason } }
            tell(false, reason)
        }
        var isOver: Bool { lock.withLock { over } }
        var reason: String { lock.withLock { why } }
        func log(_ line: String) { lock.withLock { lines.append(line); if lines.count > 200 { lines.removeFirst() } } }
        var logs: [String] { lock.withLock { lines } }
    }

    private let shared = Shared()
    private let queue = DispatchQueue(label: "Shannon run program", qos: .userInitiated)
    /// Only on the queue.
    private var context: JSContext?
    private var waiting = 0

    /// Steps a program may have asked for and not yet got: past that it isn't waiting for any.
    private static let mostSteps = 200
    private static let mostMemory: UInt64 = 1_500_000_000

    var logs: [String] { shared.logs }

    /// `prelude` turns `__swift(id, op, json)`, `__log(line)` and `__resolve(id, ok, json)` into what a program sees.
    func start(prelude: String, code: String, step: @escaping Step, done: @escaping Done) {
        shared.whenOver { ok, value in DispatchQueue.main.async { MainActor.assumeIsolated { done(ok, value) } } }
        queue.async { [self] in
            let context = JSContext()!
            self.context = context
            Self.limit(context.jsGlobalContextRef, Unmanaged.passUnretained(shared).toOpaque())
            let shared = shared
            context.exceptionHandler = { _, error in
                shared.tell(false, shared.isOver ? shared.reason : error.flatMap { $0.toString() } ?? "error")
            }
            let finished: @convention(block) (Bool, String) -> Void = { shared.tell($0, $1) }
            let log: @convention(block) (String) -> Void = { shared.log(String($0.prefix(2000))) }
            let call: @convention(block) (Int, String, String) -> Void = { [weak self] id, op, json in
                guard let self else { return }
                guard waiting < Self.mostSteps else { return give(id, ok: false, "Too many steps at once: await each one.") }
                waiting += 1
                DispatchQueue.main.async { MainActor.assumeIsolated { step(id, op, json) } }
            }
            context.setObject(finished, forKeyedSubscript: "__done" as NSString)
            context.setObject(log, forKeyedSubscript: "__log" as NSString)
            context.setObject(call, forKeyedSubscript: "__swift" as NSString)
            context.evaluateScript(prelude)
            context.evaluateScript("(async () => {\n" + code + "\n})().then(r => __done(true, r === undefined ? 'null' : JSON.stringify(r)), e => __done(false, (e && e.message) ? e.message + (!e.__step && e.line > 1 ? ' (line ' + (e.line - 1) + ')' : '') : String(e)))")
        }
    }

    /// A step's answer.
    func answer(_ id: Int, ok: Bool, _ value: String) {
        queue.async { [self] in
            guard !shared.isOver else { return }
            waiting -= 1
            give(id, ok: ok, value)
        }
    }

    private func give(_ id: Int, ok: Bool, _ value: String) {
        context?.objectForKeyedSubscript("__resolve")?.call(withArguments: [id, ok, value])
    }

    /// Whatever it's doing, it ends there.
    func stop(_ reason: String) {
        shared.stop(reason)
        queue.async { [self] in context = nil }
    }

    /// Once it does nothing any more.
    func whenFree(_ then: @escaping @Sendable () -> Void) { queue.async(execute: then) }

    // MARK: Stopping what doesn't stop

    private typealias Asked = @convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool
    private typealias SetLimit = @convention(c) (JSContextGroupRef?, Double, Asked?, UnsafeMutableRawPointer?) -> Void

    private static let setLimit = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit").map { unsafeBitCast($0, to: SetLimit.self) }

    /// JavaScriptCore asks after a quarter of a second of running whether to go on. Asked only while the program runs,
    /// and then the engine, which has `shared`, is held by its queue.
    private static func limit(_ context: JSContextRef?, _ shared: UnsafeMutableRawPointer) {
        setLimit?(JSContextGetGroup(context), 0.25, { context, info in
            guard let info else { return true }
            let shared = Unmanaged<Shared>.fromOpaque(info).takeUnretainedValue()
            let now = ScriptEngine.memory()
            if now > shared.began, now - shared.began > ScriptEngine.mostMemory { shared.stop("Stopped: it used too much memory.") }
            if shared.isOver { return true }
            ScriptEngine.limit(context, info) // it asks once each time it's told to
            return false
        }, shared)
    }

    private static func memory() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let got = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return got == KERN_SUCCESS ? info.phys_footprint : 0
    }
}
