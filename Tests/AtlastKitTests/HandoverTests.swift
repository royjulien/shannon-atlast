import Darwin
import Foundation
import Testing
@testable import AtlastKit

/// An AI's tabs and yours: who may read, fill and open what.
@Suite @MainActor struct HandoverTests {
    @Test func codeAnAIRanStaysUntilTheNextPage() {
        let code = GuestCode()
        #expect(code.reach(on: "a.com") == .none)
        code.starts(on: "a.com"); code.ends()
        #expect(code.reach(on: "a.com") == .untilReload)
        code.newPage(fromHistory: false)
        #expect(code.reach(on: "a.com") == .none)
        // Back brings the page back as it was.
        code.newPage(fromHistory: true)
        #expect(code.reach(on: "a.com") == .untilReload)
        code.newPage(fromHistory: false)
        // Still running when word of the new page comes: it may be running there.
        code.starts(on: "a.com")
        code.newPage(fromHistory: false)
        #expect(code.reach(on: "a.com") == .untilReload)
        code.ends()
        #expect(code.reach(on: "a.com") == .untilReload)
    }

    @Test func aPopUpCanBeReachedFromThePageThatOpenedIt() {
        let page = GuestCode(), popUp = GuestCode()
        page.starts(on: "a.com"); page.ends()
        popUp.link(to: page)
        #expect(popUp.reach(on: "a.com") == .always)
        #expect(popUp.reach(on: "accounts.example") == .none)
    }

    @Test func aFileOutsideTheProjectIsAskedFor() throws {
        let fm = FileManager.default
        let home = NSTemporaryDirectory() + "home-" + UUID().uuidString, project = home + "/code/app"
        try fm.createDirectory(atPath: project, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: home) }
        try "x".write(toFile: project + "/index.html", atomically: true, encoding: .utf8)
        try "x".write(toFile: home + "/key", atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(atPath: project + "/link", withDestinationPath: home + "/key")
        func allows(_ path: String, folder: String?) -> Bool { AIFiles.allows(URL(fileURLWithPath: path), folder: folder, home: home, temporary: []) }
        #expect(allows(project + "/index.html", folder: project))
        #expect(!allows(project + "/link", folder: project))
        #expect(!allows(project + "/../../key", folder: project))
        #expect(!allows(home + "/key", folder: project))
        #expect(!allows(home + "/key", folder: home), "your home folder isn't a project")
        #expect(!allows(home + "/key", folder: "/"))
        #expect(!allows(project + "/index.html", folder: nil))
        #expect(AIFiles.allows(URL(fileURLWithPath: project + "/index.html"), folder: nil, home: home))
    }

    @Test func aFilesPageReachesItsProjectOnly() throws {
        let fm = FileManager.default
        let home = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path + "/home-" + UUID().uuidString, project = home + "/code/app"
        for folder in [project + "/docs", home + "/reports"] { try fm.createDirectory(atPath: folder, withIntermediateDirectories: true) }
        defer { try? fm.removeItem(atPath: home) }
        for file in [project + "/docs/a.html", home + "/reports/b.html", home + "/c.html"] { try "x".write(toFile: file, atomically: true, encoding: .utf8) }
        try fm.createSymbolicLink(atPath: home + "/link", withDestinationPath: project)
        func name(_ path: String) -> String { realpath(path, nil).map { p in defer { free(p) }; return String(cString: p) } ?? path }
        func folder(_ path: String) -> String { name(AIFiles.reach(URL(fileURLWithPath: path), folders: [project], home: home).folder.path) }
        #expect(folder(project + "/docs/a.html") == name(project))
        #expect(folder(home + "/link/docs/a.html") == name(project))
        #expect(folder(home + "/reports/b.html") == name(home + "/reports"))
        #expect(folder(home + "/c.html") == name(home + "/c.html"), "not all of your home folder")
        #expect(AIFiles.reach(URL(string: "file://" + project + "/docs/a.html?x=1#y")!, folders: [project], home: home).file.absoluteString.hasSuffix("a.html?x=1#y"))
    }

    // MARK: What's filled, and kept

    @Test func aSecureLoginStaysOnSecurePages() {
        func fits(_ site: String, _ scheme: String) -> Bool { SavedLogin(site: site, username: "a", lastUsed: nil).fits(scheme: scheme) }
        #expect(fits("https://a.com", "https") && !fits("https://a.com", "http"))
        #expect(fits("http://router.local", "http") && fits("http://a.com", "https"))
        #expect(fits("a.com", "https") && !fits("a.com", "http"))
        #expect(!fits("android://hash@com.a", "https"))
        #expect(!fits("https://a.com", "ftp"))
    }

    @Test(arguments: ["password", "user_password", "Passwd", "pwd", "pass", "user-pass", "login[pass]", "pass1", "motdepasse", "mot_de_passe", "mdp", "contraseña",
                      "client_secret", "pin", "card_pin", "cvv", "cvc2", "ssn", "securityCode", "security_answer", "otp", "sms-otp", "one-time-code", "passphrase", "totp"])
    func theseAreNeverKept(_ field: String) { #expect(FormEntries.isSecret(field)) }

    @Test(arguments: ["email", "username", "passport", "passenger_name", "compass", "pincode", "shipping", "secretary", "address-line1", "q", "phone", "postal", "opinion", "bypass_road", "spinner",
                      "first_name", "company", "adopt", "option", "city"])
    func theseAreKept(_ field: String) { #expect(!FormEntries.isSecret(field)) }

    // MARK: A program

    private func run(_ code: String, stopAfter: Double? = nil) async -> (ok: Bool, value: String, logs: [String]) {
        let engine = ScriptEngine()
        if let stopAfter { Task { try? await Task.sleep(for: .seconds(stopAfter)); engine.stop("Time is up.") } }
        let out = await withCheckedContinuation { (done: CheckedContinuation<(Bool, String), Never>) in
            var waiting: CheckedContinuation<(Bool, String), Never>? = done
            engine.start(prelude: BrowserScript.prelude, code: code, step: { id, op, _ in engine.answer(id, ok: op != "click", op == "click" ? "No button." : #"{"v":"\#(op)"}"#) },
                         done: { waiting?.resume(returning: ($0, $1)); waiting = nil })
        }
        let logs = engine.logs
        engine.stop("Over.")
        return (out.0, out.1, logs)
    }

    @Test func aProgramRuns() async {
        let done = await run("log('a', {b: 1}); return [await page.text(), 1 + 1]")
        #expect(done.ok && done.value == #"["text",2]"# && done.logs == [#"a {"b":1}"#])
        let failed = await run("await page.click('Buy')")
        #expect(!failed.ok && failed.value == "No button.")
        let wrong = await run("const a = 1;\nnothing.here")
        #expect(!wrong.ok && wrong.value.contains("(line 2)"))
        #expect(await run("return (").ok == false)
    }

    /// None of these ever lets go by itself; the app goes on meanwhile, and they end.
    @Test(arguments: ["while (true) {}", "for (;;) await null", "while (true) log('x')", "while (true) page.text()", "for (;;) { try { await page.click('x') } catch {} }"])
    func aProgramThatNeverEndsIsStopped(_ code: String) async {
        let engine = ScriptEngine()
        engine.start(prelude: BrowserScript.prelude, code: code, step: { id, _, _ in engine.answer(id, ok: true, #"{"v":1}"#) }, done: { _, _ in })
        // This goes on, on the thread the app draws on, while the program spins.
        try? await Task.sleep(for: .seconds(0.8))
        engine.stop("Time is up.")
        // What waits behind it gets its turn: its thread is free again.
        await withCheckedContinuation { go in engine.whenFree { go.resume() } }
        #expect(engine.logs.count <= 200)
    }

    // MARK: The connection

    @Test func aProgramThatStopsReadingHoldsUpNobody() async {
        var ends: [Int32] = [0, 0]
        #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0)
        let other = ends[1]
        var on: Int32 = 1
        setsockopt(ends[0], SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        var lines: [String] = [], closed = 0
        let socket = LineSocket(ends[0], line: { lines.append(String(decoding: $0, as: UTF8.self)) }, closed: { closed += 1 })
        let began = Date.now
        socket.send(Data(repeating: 65, count: 20_000_000))
        #expect(Date.now.timeIntervalSince(began) < 1)
        // It can still ask, in pieces and several lines at a time.
        for piece in ["one\ntw", "o\n\nthr", "ee\nfour"] { _ = piece.withCString { write(other, $0, strlen($0)) }; try? await Task.sleep(for: .milliseconds(60)) }
        #expect(lines == ["one", "two", "three"])
        socket.close(); socket.close()
        #expect(closed == 1)
        Darwin.close(other)
    }

    @Test func theMacSaysWhoIsThere() async throws {
        // Another process at the other end, started by this one.
        let path = "/tmp/shannon-\(getpid())-\(Int.random(in: 0..<99999)).sock"
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: Array(path.utf8) + [0]) }
        let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        #expect(bound == 0 && listen(fd, 1) == 0)
        defer { close(fd); unlink(path) }
        let nc = Process()
        nc.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        nc.arguments = ["-U", path]
        nc.standardInput = Pipe()
        nc.currentDirectoryURL = URL(fileURLWithPath: "/usr")
        try nc.run()
        defer { nc.terminate() }
        let peer = accept(fd, nil, nil)
        defer { close(peer) }
        let who = SocketPeer(peer)
        #expect(who?.pid == nc.processIdentifier && who?.parent == getpid() && who?.folder == "/usr")
    }
}
