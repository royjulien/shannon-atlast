import AppKit

/// Atlast used to be an app of its own. Inside Shannon it keeps the same folder, settings and
/// passwords, but WebKit keeps each profile's cookies and logins under the app's bundle id: those are
/// copied over once, so every site you were signed in to in Atlast still is.
@MainActor
enum Moving {
    static let atlastID = "app.atlast.browser"
    private static let doneKey = "movedIntoShannon.websiteData"

    /// Before the first browser loads its profiles.
    static func prepare() {
        guard !Atlast.isTestCopy, let me = Bundle.main.bundleIdentifier, me != atlastID else { return }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: atlastID).first {
            guard askToQuit(running) else { return }
        }
        guard !Atlast.defaults.bool(forKey: doneKey) else { return }
        let library = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/WebKit")
        let from = library.appending(path: "\(atlastID)/WebsiteDataStore")
        let to = library.appending(path: "\(me)/WebsiteDataStore")
        let fm = FileManager.default
        guard let stores = try? fm.contentsOfDirectory(atPath: from.path) else {
            Atlast.defaults.set(true, forKey: doneKey)
            return
        }
        try? fm.createDirectory(at: to, withIntermediateDirectories: true)
        var failed = false
        for store in stores where UUID(uuidString: store) != nil {
            let target = to.appending(path: store)
            // WebKit already made this one here. Its cookies are added to it instead (see SignIns.recover).
            guard !fm.fileExists(atPath: target.path) else { continue }
            do { try fm.copyItem(at: from.appending(path: store), to: target) } catch { failed = true }
        }
        if !failed { Atlast.defaults.set(true, forKey: doneKey) }
    }

    /// Atlast still open would edit the same tabs and profiles as Shannon: offers to quit it.
    private static func askToQuit(_ atlast: NSRunningApplication) -> Bool {
        let alert = NSAlert()
        alert.messageText = "The Atlast app is part of Shannon now"
        alert.informativeText = "Your tabs, profiles and sign-ins open here. Quit the Atlast app so the two don't both change them."
        alert.addButton(withTitle: "Quit Atlast")
        alert.addButton(withTitle: "Keep It Open")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        atlast.terminate()
        // Give it a moment to save its tabs and let go of its files.
        let deadline = Date().addingTimeInterval(4)
        while !atlast.isTerminated, Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        return atlast.isTerminated
    }
}
