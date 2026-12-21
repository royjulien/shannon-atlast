/// How a folder is written: "~/Documents/apps" for one in your home.
@MainActor enum Folder {
    static func short(_ path: String) -> String {
        let home = TerminalSession.homeDirectory
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
