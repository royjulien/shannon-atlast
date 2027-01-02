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
    /// It can be another than the one it named: you click where you need to be.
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
        if Task.isCancelled { throw ToolError(message: "Stopped.") }
    }

    /// The AI's own code, in the page.
    static func pageCode(_ tab: BrowserTab, _ code: String, _ arguments: [String: Any] = [:], upTo limit: Double) async throws -> Any? {
        await catchUp(tab)
        try gate(tab)
        tab.guestCode.starts(on: tab.webView.url?.host()?.site ?? "")
        let value: Any?
        do {
            value = try await PageAnswer.wait(upTo: limit) {
                // Over when the page says so: stopped waiting for, it's still running there.
                defer { tab.guestCode.ends() }
                return try await tab.webView.callAsyncJavaScript(code, arguments: arguments, in: nil, contentWorld: .page)
            }
        } catch let failure as ToolError {
            throw failure
        } catch {
            throw ToolError(message: (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription)
        }
        try gate(tab)
        return value
    }
}

/// A page's answer to a script. A page that's stuck, or a promise that never settles, gives none, and the AI would
/// wait for it for good: past the time limit, or once what asked is stopped, that's the answer.
@MainActor
final class PageAnswer {
    private var waiting: CheckedContinuation<Void, Never>?
    private var result: Result<Any?, any Error>?

    static func wait(upTo limit: Double, _ ask: @escaping @MainActor () async throws -> Any?) async throws -> Any? {
        let answer = PageAnswer()
        await withTaskCancellationHandler {
            await withCheckedContinuation { waiting in
                answer.waiting = waiting
                Task { @MainActor in
                    do { answer.give(.success(try await ask())) } catch { answer.give(.failure(error)) }
                }
                Task { @MainActor [weak answer] in
                    try? await Task.sleep(for: .seconds(limit))
                    answer?.give(.failure(ToolError(message: "The page didn't answer in \(Int(limit)) s. It may be stuck: reload it, or open it again.")))
                }
                // Stopped before it began.
                if Task.isCancelled { answer.give(.failure(ToolError(message: "Stopped."))) }
            }
        } onCancel: {
            Task { @MainActor in answer.give(.failure(ToolError(message: "Stopped."))) }
        }
        return try answer.result?.get()
    }

    private func give(_ result: Result<Any?, any Error>) {
        guard let waiting else { return }
        self.waiting = nil
        self.result = result
        waiting.resume()
    }
}

/// Which files on this Mac an AI's tabs may show without asking you: its own project's, and what programs made in
/// the Mac's folders for temporary files. A page can show any file, whatever the AI's own rules let it read.
enum AIFiles {
    /// The file as it's loaded, and the folder its page can show others from: the project's, or the file's own.
    static func reach(_ url: URL, folders: [String], home: String = NSHomeDirectory()) -> (file: URL, folder: URL) {
        guard let path = real(url.path) else { return (url, url) }
        func opens(_ folder: String) -> (URL, URL) {
            let folder = URL(fileURLWithPath: folder, isDirectory: true)
            // Reached through a link, it's named as it is: its folder is what's opened.
            guard url.path != path, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return (url, folder) }
            parts.path = path
            return (parts.url ?? url, folder)
        }
        if let folder = folders.first(where: { allows(url, folder: $0, home: home, temporary: []) }).flatMap(real) { return opens(folder) }
        let beside = (path as NSString).deletingLastPathComponent
        // Not everything in your home folder, or in the one all programs share.
        if real(home).map({ holds(beside, $0) }) != false || ["/private/tmp", "/private/var/tmp"].contains(beside) { return (url, url) }
        return opens(beside)
    }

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
    /// Its project's folder and the one its chat works in. What it says of itself counts only where Shannon can't tell.
    var folders: [String] {
        guard let caller else { return [] }
        return AppState.shared.profileKeeper?.folders(of: caller) ?? [caller.folder].compactMap { $0 }
    }

    /// Whether it may show this address: any but a file outside its project, which you're asked about.
    func mayShow(_ url: URL) -> Bool {
        !url.isFileURL || AIFiles.allows(url, folder: nil) || folders.contains { AIFiles.allows(url, folder: $0) } || allowedFiles.contains(url.standardizedFileURL.path)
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
