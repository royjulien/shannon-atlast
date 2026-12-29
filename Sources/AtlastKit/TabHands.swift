import Foundation

// Who has one of an AI's tabs: the AI, or you, to sign in or because you took it over. specs/Handover.tla.

/// Whether code an AI ran in a page may still be there, listening to what's typed. Your saved passwords and cards
/// never go in a page like that.
@MainActor
final class GuestCode {
    /// Tabs one page opened from another can reach into each other, on the same site.
    @MainActor final class Family {
        var isLinked = false
        /// The sites an AI ran code on, in any of them.
        var sites: Set<String> = []
    }

    enum Reach { case none, untilReload, always }

    private(set) var family = Family()
    /// How many pages there have been: what you picked in one isn't for the next.
    private(set) var pages = 0
    private var running = 0
    private var inPage = false
    private var ever = false

    /// This tab was opened by a page in the other one.
    func link(to other: GuestCode) {
        family = other.family
        family.isLinked = true
    }

    func starts(on site: String) {
        running += 1
        (inPage, ever) = (true, true)
        family.sites.insert(site)
    }

    func ends() { running -= 1 }

    /// Another page. What's still running may be running in it already: word of a new page takes a moment to get here.
    /// Going back can bring a page back as it was, code and all.
    func newPage(fromHistory: Bool) {
        inPage = running > 0 || fromHistory && ever
        pages += 1
    }

    func reach(on site: String) -> Reach {
        if family.isLinked, family.sites.contains(site) { return .always }
        return inPage ? .untilReload : .none
    }
}

extension Session {
    /// The tab is yours for now: the one a question sent you to, or one you began to sign in on while it waits.
    func isYours(_ tab: BrowserTab) -> Bool { question != nil && (question?.tab == tab.id || held.contains(tab.id)) }
}

extension ClaudeTools {
    /// Asked before anything is done or read in a tab, and again before what was read is handed over: a program or a
    /// list of steps goes on for minutes, and you can pause it, take the tab, or start signing in at any moment.
    static func gate(_ tab: BrowserTab) throws {
        guard let session = tab.delegate?.session, session.tabs.contains(where: { $0 === tab }) else {
            throw ToolError(message: "This tab is the user's now: they took it over, or it was closed. Use tabs_list to see yours.")
        }
        try gate(session)
        if session.isYours(tab) { throw ToolError(message: "The user is using this tab to do what you asked. Wait for their answer, then go on.") }
    }

    static func gate(_ session: Session) throws {
        if session.state == .ended { throw ToolError(message: "The session ended.") }
        if session.paused { throw ToolError(message: "The user paused you in the browser.") }
    }

    /// The AI's own code, in the page.
    static func pageCode(_ tab: BrowserTab, _ code: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try gate(tab)
        tab.guestCode.starts(on: tab.webView.url?.host()?.site ?? "")
        defer { tab.guestCode.ends() }
        let value: Any?
        do {
            value = try await tab.webView.callAsyncJavaScript(code, arguments: arguments, in: nil, contentWorld: .page)
        } catch {
            throw ToolError(message: (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription)
        }
        try gate(tab)
        return value
    }
}

/// Which files on this Mac an AI's tabs may show without asking you: its own project's, and what programs made in
/// the Mac's folders for temporary files. A page can show any file, whatever the AI's own rules let it read.
enum AIFiles {
    static func allows(_ url: URL, folder: String?, home: String = NSHomeDirectory(), temporary: [String] = ["/private/tmp", "/private/var/folders"]) -> Bool {
        guard url.isFileURL, url.host() == nil || url.host() == "" || url.host() == "localhost", let path = real(url.path) else { return false }
        if temporary.contains(where: { holds($0, path) }) { return true }
        // A project isn't your whole home folder, or what it's in.
        guard let folder = folder.flatMap(real), let home = real(home), !holds(folder, home) else { return false }
        return holds(folder, path)
    }

    private static func holds(_ folder: String, _ path: String) -> Bool { path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/") }

    private static func real(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}

extension Session {
    /// Whether it may show this address: any but a file outside its project, which you're asked about.
    func mayShow(_ url: URL) -> Bool {
        !url.isFileURL || AIFiles.allows(url, folder: caller?.folder) || allowedFiles.contains(url.standardizedFileURL.path)
    }

    func askToShow(_ url: URL) async throws {
        guard !mayShow(url) else { return }
        guard FileManager.default.fileExists(atPath: url.path) else { throw ToolError(message: "There's no file at \(url.path).") }
        let path = url.standardizedFileURL.path, yes = "Allow", no = "Don’t allow"
        guard await ask("Let “\(rules.name)” open a file outside its project?", detail: path, choices: [yes, no], permission: true) == yes else {
            throw ToolError(message: "The user didn't allow opening \(path). It's outside this project.")
        }
        allowedFiles.insert(path)
    }
}
