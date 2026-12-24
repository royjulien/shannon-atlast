#if DEBUG
import AppKit

/// A copy of Shannon that opens as on a Mac that never had it, every time, to try the first steps
/// (scripts/onboarding.sh). Its settings, chats, profiles and AIs are its own, and are thrown away each time it
/// opens. Its AIs are stand-ins (scripts/onboarding/ai) unless you pick your own in its menu: installing one takes
/// a few seconds and downloads nothing, signing in goes to a page of its own, and no message leaves the Mac.
@MainActor
enum FirstRunCopy {
    nonisolated static let id = "com.julienroy.shannon.onboarding"
    /// Only the app the script makes, by its own name: what's thrown away can never be yours.
    nonisolated static let on = Bundle.main.bundleIdentifier == id

    /// What the Mac it pretends to be has on it.
    enum Mac: String, CaseIterable {
        case new, signedOut, claude, chatgpt, everything, mine

        var title: String {
            switch self {
            case .new: "Nothing Yet"
            case .signedOut: "Claude, Not Signed In"
            case .claude: "Claude, Ready"
            case .chatgpt: "Only ChatGPT, Ready"
            case .everything: "Every AI, Ready"
            case .mine: "My Own AIs (For Real)"
            }
        }

        fileprivate var installed: [String] {
            switch self {
            case .new, .mine: []
            case .signedOut, .claude: ["claude"]
            case .chatgpt: ["codex"]
            case .everything: ["claude", "codex", "grok", "gemini"]
            }
        }
        fileprivate var signedIn: [String] { self == .signedOut ? [] : installed }
    }

    nonisolated private static let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Shannon Onboarding")
    nonisolated private static let choice = folder.appending(path: "mac")
    nonisolated private static let ai = folder.appending(path: "ai")

    static var mac: Mac { (try? String(contentsOf: choice, encoding: .utf8)).flatMap { Mac(rawValue: $0) } ?? .new }
    /// Its AIs are stand-ins.
    nonisolated static let standIns = on && ProcessInfo.processInfo.environment["SHANNON_AI_HOME"] != nil

    /// Your Mac quits it and opens it again to give it your files: that once, it goes on where it was.
    static func goOnAfterReopening() { if on { FileManager.default.createFile(atPath: again.path, contents: nil) } }
    nonisolated private static let again = folder.appending(path: "again")

    /// Before anything reads a setting or a file: a clean start.
    static func start() {
        guard on else { return }
        let fm = FileManager.default, browserSettings = "app.atlast.browser.shannon-onboarding"
        let reopened = (try? fm.attributesOfItem(atPath: again.path)[.modificationDate] as? Date).map { Date.now.timeIntervalSince($0) < 600 } ?? false
        try? fm.removeItem(at: again)
        if !reopened {
            // Passwords brought over from your Chrome to try it: they're in the keychain, by profile.
            for profile in (try? fm.contentsOfDirectory(atPath: folder.appending(path: "browser/Profiles").path)) ?? [] {
                for service in ["app.atlast.test.passwords", "app.atlast.test.cards"] {
                    SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: profile] as CFDictionary)
                }
            }
            for part in ["shannon", "browser", "ai"] { try? fm.removeItem(at: folder.appending(path: part)) }
            UserDefaults.standard.removePersistentDomain(forName: id)
            UserDefaults.standard.removePersistentDomain(forName: browserSettings)
            // Where WebKit keeps its profiles' sign-ins.
            try? fm.removeItem(at: fm.homeDirectoryForCurrentUser.appending(path: "Library/WebKit/\(id)"))
        }
        for (key, value) in ["SHANNON_SUPPORT_DIR": folder.appending(path: "shannon").path, "ATLAST_SUPPORT_DIR": folder.appending(path: "browser").path,
                             "ATLAST_DEFAULTS": browserSettings, "ATLAST_TEST": "1"] { setenv(key, value, 1) }
        for part in ["shannon", "browser", "ai/bin", "ai/.claude", "ai/signed-in"] {
            try? fm.createDirectory(at: folder.appending(path: part), withIntermediateDirectories: true)
        }
        guard mac != .mine else { return }
        setenv("SHANNON_AI_HOME", ai.path, 1)
        setenv("SHANNON_CLAUDE", ai.appending(path: "bin/claude").path, 1)
        setenv("CLAUDE_CONFIG_DIR", ai.appending(path: ".claude").path, 1)
        // A new Mac's terminal: none of your own settings in it, and the stand-ins found first.
        setenv("ZDOTDIR", ai.path, 1)
        try? "export PATH=\"\(ai.path)/bin:/usr/bin:/bin:/usr/sbin:/sbin\"\n".write(to: ai.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        guard !reopened else { return }
        mac.installed.forEach(install)
        for name in mac.signedIn { fm.createFile(atPath: ai.appending(path: "signed-in/\(name)").path, contents: nil) }
    }

    static func install(_ program: String) {
        guard let standIn = Bundle.main.url(forResource: "ai", withExtension: nil) else { return }
        let target = ai.appending(path: "bin/\(program)")
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.copyItem(at: standIn, to: target)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
    }

    // MARK: What happened

    /// Writes down each press, and how long it waited for the window: `diary.txt` in the copy's folder. For "I pressed
    /// it and nothing happened": whether the press came late, or came and did nothing.
    static func keepDiary() {
        guard on else { return }
        let file = folder.appending(path: "diary.txt")
        try? "Opened \(Date.now.formatted(date: .abbreviated, time: .standard))\n".write(to: file, atomically: true, encoding: .utf8)
        func write(_ line: String) {
            guard let handle = try? FileHandle(forWritingTo: file) else { return }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data((Date.now.formatted(date: .omitted, time: .standard) + " " + line + "\n").utf8))
            try? handle.close()
        }
        let start = ProcessInfo.processInfo.systemUptime
        _ = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { event in
            MainActor.assumeIsolated {
                let late = ProcessInfo.processInfo.systemUptime - event.timestamp, at = event.locationInWindow, window = event.window
                let hit = window?.contentView?.superview?.hitTest(at).map { String("\(type(of: $0))".prefix(40)) } ?? "nothing"
                let step = Onboarding.shared.going ? "step \(Onboarding.shared.step.rawValue + 1)" : "after the steps"
                write("\(event.type == .leftMouseDown ? "press" : "let go") at \(Int(at.x)),\(Int((window?.frame.height ?? 0) - at.y)) \(step), waited \(Int(late * 1000)) ms, on \(hit), front \(NSApp.isActive), key \(window?.isKeyWindow == true)")
            }
            return event
        }
        Thread.detachNewThread {
            while true {
                let asked = ProcessInfo.processInfo.systemUptime, answered = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { answered.signal() }
                answered.wait()
                let took = ProcessInfo.processInfo.systemUptime - asked
                if took > 0.4, asked - start > 3 { write(String(format: "the window didn't answer for %.1f s", took)) }
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
    }

    // MARK: Its menu

    /// Opens again as new, on that Mac.
    static func open(as mac: Mac) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? mac.rawValue.write(to: choice, atomically: true, encoding: .utf8)
        // Once this one is gone. What it was started with (behind, for a test) goes on.
        let env = ProcessInfo.processInfo.environment, kept = ["SHANNON_BACKGROUND", "SHANNON_DEBUG", "SHANNON_DEBUG_ID"].compactMap { key in env[key].map { "--env \(key)=\($0)" } }
        let again = Process()
        again.executableURL = URL(fileURLWithPath: "/bin/sh")
        again.arguments = ["-c", "while kill -0 \(getpid()) 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \(env["SHANNON_BACKGROUND"] == nil ? "" : "-g") -n \(kept.joined(separator: " ")) \"$0\"", Bundle.main.bundlePath]
        try? again.run()
        (NSApp.delegate as? AppDelegate)?.quitWithoutAsking = true
        RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
    }

    static func menu() -> NSMenuItem {
        let menu = NSMenu(title: "Try It")
        menu.addItem(TryItem("Start Over", key: "0") { open(as: mac) })
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Start Over on a Mac With"))
        for mac in Mac.allCases {
            let item = TryItem(mac.title) { open(as: mac) }
            item.state = mac == Self.mac ? .on : .off
            menu.addItem(item)
        }
        let top = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        top.submenu = menu
        return top
    }

    private final class TryItem: NSMenuItem {
        private let run: () -> Void
        init(_ title: String, key: String = "", _ run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(go), keyEquivalent: key)
            keyEquivalentModifierMask = [.command, .shift]
            target = self
        }
        required init(coder: NSCoder) { fatalError() }
        @objc private func go() { run() }
    }
}
#endif
