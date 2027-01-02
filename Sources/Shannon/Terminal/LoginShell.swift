import Foundation

/// Your shell, started the way macOS's Terminal does.
struct LoginShell {
    /// The one of your account.
    let path: String = {
        let account = getpwuid(getuid())?.pointee.pw_shell.map { String(cString: $0) }
        if let account, FileManager.default.isExecutableFile(atPath: account) { return account }
        return ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    }()

    /// With a dash before its name, a shell reads the settings of one you log in with.
    var loginName: String { "-" + Self.folderName(path) }

    /// Kept from what Shannon was started with. Claude's folder is, because Shannon reads Claude's files there; the last
    /// two are for copies of Shannon being tested, so the tools in them talk to their own.
    private static let kept = ["PATH", "TMPDIR", "SSH_AUTH_SOCK", "__CF_USER_TEXT_ENCODING", "CLAUDE_CONFIG_DIR",
                               "SHANNON_BACKGROUND", "ATLAST_SUPPORT_DIR"]

    /// What it's started with, each as `NAME=value`.
    var environment: [String] {
        let mine = ProcessInfo.processInfo.environment
        var its = mine.filter { Self.kept.contains($0.key) }
        #if DEBUG
        // A test copy with stand-in AIs: its shells find those, never the real ones.
        if mine["SHANNON_AI_HOME"] != nil, let own = mine["ZDOTDIR"] { its["ZDOTDIR"] = own }
        #endif
        for name in ["USER", "LOGNAME"] { its[name] = mine[name] ?? NSUserName() }
        // Last, so your own settings go first: Claude Code's installer puts it there, and a new Mac's terminal doesn't look.
        its["PATH"] = "\(mine["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"):\(Self.home)/.local/bin"
        its["LANG"] = mine["LANG"] ?? "en_US.UTF-8"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        its.merge(["HOME": Self.home, "SHELL": path, "TERM": "xterm-256color", "COLORTERM": "truecolor",
                   "TERM_PROGRAM": "Shannon", "TERM_PROGRAM_VERSION": version ?? "dev",
                   "BROWSER": ClaudeAccount.browserCommand, // pages the tools open, and Claude's sign-in
                   // Claude browses in Atlast: without this, "Claude in Chrome" joins every session when it's on by
                   // default in Claude Code. (`claude --chrome` still turns it on, if you ask for it.)
                   "CLAUDE_CODE_ENABLE_CFC": "false"]) { $1 }
        return its.map { $0 + "=" + $1 }
    }

    // MARK: Folders

    /// Yours. `$HOME` goes first, as in a shell, and `NSHomeDirectory()` doesn't look at it: a copy of Shannon can be
    /// given a clean one.
    static let home = ProcessInfo.processInfo.environment["HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()

    static func isFolder(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// What a folder is called: "~" for your own.
    static func folderName(_ path: String) -> String { path == home ? "~" : (path as NSString).lastPathComponent }
}
