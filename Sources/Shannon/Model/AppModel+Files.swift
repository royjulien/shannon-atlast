import UniformTypeIdentifiers
import AppKit
import AtlastKit
import ShannonCore

/// Files opened from Chat, in an editor pane below Claude.
extension AppModel {
    /// The pane's editor, made the first time it's shown. It lives as long as its pane,
    /// so unsaved edits survive switching tabs.
    func fileEditor(_ paneID: UUID, path: String) -> FileEditorView {
        if let e = fileEditors[paneID], e.path == path { return e }
        fileEditors[paneID]?.stop()
        let e = FileEditorView(path: path, font: editorFont)
        e.onFocus = { [weak self, weak e] in
            guard let self, let e, let id = fileEditors.first(where: { $0.value === e })?.key else { return }
            focusPane(id)
        }
        fileEditors[paneID] = e
        return e
    }

    func editorState(_ paneID: UUID) -> FileEditorState? { fileEditors[paneID]?.state }

    var editorFont: NSFont {
        NSFont(descriptor: sessions.profile.font.fontDescriptor, size: sessions.fontSize) ?? sessions.profile.font
    }

    /// What a click on a file link does; the others are in its menu (right-click), and "edit" by the
    /// links to files that open elsewhere (a web page).
    enum FileOpening { case open, edit, finder, downloads, copyPath }

    /// How a file opens on a plain click, as you'd expect from double-clicking it: text and code in
    /// Shannon's editor below, a web page in the browser, an archive or installer "downloaded" (in your
    /// Downloads, shown in Finder), a folder in Finder, an app started, anything else in its own app.
    enum Opening: Equatable { case editor, browser, download, app }

    nonisolated static func opening(for path: String) -> Opening {
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
        if isFolder.boolValue { return .app } // a folder in Finder, an app bundle started
        if isWebPage(path) { return .browser }
        let ext = (path as NSString).pathExtension.lowercased()
        if ["ts", "tsx", "mts", "cts"].contains(ext) { return .editor } // TypeScript, not a video
        let type = UTType(filenameExtension: ext)
        if ["zip", "dmg", "pkg", "mpkg", "gz", "tgz", "bz2", "xz", "7z", "rar", "tar"].contains(ext)
            || type.map({ $0.conforms(to: .archive) || $0.conforms(to: .diskImage) }) == true { return .download }
        // Images, PDFs, video, audio: their viewer (Preview…).
        if opensInViewer(path) { return .app }
        guard let type, !ext.isEmpty else { return .editor } // Makefile, .env, LICENSE: text
        let text: [UTType] = [.text, .sourceCode, .json, .xml, .yaml, .propertyList, .script, .shellScript]
        if text.contains(where: { type.conforms(to: $0) }) || type.identifier.hasPrefix("dyn.") { return .editor }
        return .app // Word, Excel, Keynote…: their app
    }

    /// Whether Shannon's editor makes sense for it at all (not an app, a folder, an image or an archive).
    nonisolated static func editable(_ path: String) -> Bool {
        switch opening(for: path) {
        case .editor, .browser: true
        case .download: false
        case .app:
            !FileManager.default.fileExists(atPath: path + "/") && !opensInViewer(path) && (try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)))
                .flatMap { try? $0.read(upToCount: 4096) }.map { !$0.contains(0) } == true
        }
    }

    /// Opens a file Claude named (a path, maybe relative to Claude's folder, maybe ending in
    /// `:line`). A plain click opens it as `opening(for:)` says; `how` picks another way: Shannon's
    /// editor below `paneID` (it shows the file if the tab has it open already, an editor pane without
    /// unsaved edits takes it, otherwise a new pane opens), Finder, or a copy in Downloads.
    /// ⌘-click (or `outside`) opens it outside Shannon: a web page in your browser, anything else in its own app.
    func openFile(_ reference: String, from paneID: UUID, outside: Bool = false, as how: FileOpening = .open) {
        guard let tab = layout.location(ofPane: paneID)?.tab else { return }
        let folder = agents[paneID]?.cwd ?? sessions.currentDirectory(of: paneID) ?? tab.pane(paneID)?.cwd
        // Named from where it works by now, else from where it started.
        guard let (path, line) = agents[paneID]?.workFolder.flatMap({ Self.resolveFile(reference, in: $0) }) ?? Self.resolveFile(reference, in: folder) else { NSSound.beep(); return }
        let url = URL(fileURLWithPath: path)
        if outside || (how == .open && NSApp.currentEvent?.modifierFlags.contains(.command) == true) {
            Self.openOutside(path)
            return
        }
        switch how {
        case .finder: NSWorkspace.shared.activateFileViewerSelecting([url]); return
        case .downloads: Self.download(url); return
        case .copyPath:
            NSPasteboard.copy(path)
            return
        case .edit: if !Self.editable(path) { NSSound.beep(); return }
        case .open:
            switch Self.opening(for: path) {
            case .editor: break
            case .browser: WebBrowser.open(url); return
            case .download: Self.download(url); return
            case .app: Self.openInItsApp(path); return
            }
        }

        let target: UUID
        if let open = tab.paneIDs.first(where: { tab.pane($0)?.filePath == path }) {
            target = open
        } else if let clean = tab.paneIDs.first(where: { tab.pane($0)?.filePath != nil && editorState($0)?.dirty != true }) {
            target = clean
        } else {
            guard let new = splitPane(paneID, toward: .down) else { return }
            if let path = layout.location(ofPane: new)?.tab.paneTree.pathToSplit(holding: new) {
                setPaneRatio(0.45, at: path, inTab: tab.id) // the file gets a bit more than half
            }
            target = new
        }
        updatePane(target) { $0.filePath = path; $0.cwd = (path as NSString).deletingLastPathComponent }
        focusPane(target)
        fileEditor(target, path: path).show(line: line)
    }

    /// As a browser downloads: a copy in your Downloads folder (the same one again if it's there already),
    /// shown in Finder. A file already in Downloads is only shown.
    nonisolated static func download(_ file: URL) {
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
        let shown: URL
        if file.deletingLastPathComponent().standardizedFileURL.path == downloads.standardizedFileURL.path {
            shown = file
        } else {
            let name = file.deletingPathExtension().lastPathComponent, ext = file.pathExtension
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
            var copy = downloads.appending(path: file.lastPathComponent)
            var n = 2
            // Another file of that name: "Kit 2.zip"; the same file again: that one.
            while FileManager.default.fileExists(atPath: copy.path),
                  (try? copy.resourceValues(forKeys: [.fileSizeKey]))?.fileSize != size {
                copy = downloads.appending(path: "\(name) \(n)" + (ext.isEmpty ? "" : "." + ext))
                n += 1
            }
            if !FileManager.default.fileExists(atPath: copy.path) {
                do { try FileManager.default.copyItem(at: file, to: copy) } catch { NSSound.beep(); return }
            }
            shown = copy
        }
        NSWorkspace.shared.activateFileViewerSelecting([shown])
    }

    /// .html, .htm, .xhtml: a page to look at in a browser, not only to edit.
    nonisolated static func isWebPage(_ path: String) -> Bool {
        ["html", "htm", "xhtml"].contains((path as NSString).pathExtension.lowercased())
    }

    /// A web page in Atlast, Chrome or Safari (even if .html opens in an editor on your Mac),
    /// anything else in the app that opens it.
    static func openOutside(_ path: String) {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        if isWebPage(path) {
            WebBrowser.open(url)
        } else {
            openInItsApp(url.path)
        }
    }

    /// As a double-click does. An app, or a file that acts like one, says what it is first: the link's words can say
    /// anything, and a project from someone else brings its own files, which macOS doesn't check.
    static func openInItsApp(_ path: String) {
        let url = URL(fileURLWithPath: path)
        func go() { if url.pathExtension.lowercased() == "app" { OtherApp.launch(url) } else { OtherApp.open(url) } }
        guard OpensLikeAnApp.check(path) else { return go() }
        Task {
            switch await Dialogs.shared.choose("Open “\(url.lastPathComponent)”?", "It can run programs on your Mac. Open it only if you know who made it.\n\n\(path)",
                                               ["Cancel", "Show in Finder", "Open"], danger: true) {
            case 1: NSWorkspace.shared.activateFileViewerSelecting([url])
            case 2: go()
            default: break
            }
        }
    }

    nonisolated static func opensInViewer(_ path: String) -> Bool {
        guard let type = UTType(filenameExtension: (path as NSString).pathExtension.lowercased()) else { return false }
        return [UTType.image, .pdf, .movie, .audio].contains { type.conforms(to: $0) }
    }

    /// An absolute path and an optional line from "Sources/App.swift:12", "~/x.md" or a
    /// file URL; nil unless it names something that exists. A name that isn't in `folder`
    /// itself ("synonyms.json") can be a file further down (`FileFinder`).
    nonisolated static func resolveFile(_ reference: String, in folder: String?) -> (String, Int?)? {
        var s = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: s), url.isFileURL { s = url.path }
        var line: Int?
        // "file.swift:12" or "file.swift:12:5"
        if let m = s.range(of: #":(\d+)(:\d+)?$"#, options: .regularExpression) {
            line = Int(s[m].dropFirst().split(separator: ":").first ?? "")
            s = String(s[..<m.lowerBound])
        }
        guard !s.isEmpty else { return nil }
        s = (s as NSString).expandingTildeInPath
        let relative = s.hasPrefix("/") ? nil : s
        if let relative {
            guard let folder else { return nil }
            s = (folder as NSString).appendingPathComponent(relative)
        }
        s = (s as NSString).standardizingPath
        if FileManager.default.fileExists(atPath: s) { return (s, line) }
        // A file named without its folders: look under Claude's folder.
        if let relative, let folder, !relative.hasPrefix("../"),
           let found = FileFinder.shared.find(relative, in: folder) {
            return (((folder as NSString).appendingPathComponent(found) as NSString).standardizingPath, line)
        }
        return nil
    }

    /// Before closing panes that show files: offers to save unsaved edits. True to go ahead.
    func confirmUnsaved(in paneIDs: [UUID], window: NSWindow?) async -> Bool {
        let dirty = paneIDs.compactMap { fileEditors[$0] }.filter { $0.state.dirty }
        guard !dirty.isEmpty else { return true }
        let names = dirty.map { ($0.path as NSString).lastPathComponent }
        let answer = await Dialogs.shared.choose(dirty.count == 1 ? "Save your changes to \(names[0])?" : "Save your changes to \(dirty.count) files?",
            (dirty.count == 1 ? "" : names.joined(separator: ", ") + "\n\n") + "Without saving, your edits are lost.",
            ["Cancel", "Don’t save", "Save"], in: window)
        switch answer {
        case 2: return dirty.allSatisfy { $0.save() }
        case 1: return true
        default: return false
        }
    }

    func hasUnsaved(_ paneIDs: [UUID]) -> Bool { paneIDs.contains { fileEditors[$0]?.state.dirty == true } }

    func confirmUnsaved(in tabs: [TerminalTab], window: NSWindow?) async -> Bool { await confirmUnsaved(in: tabs.flatMap(\.paneIDs), window: window) }

    // MARK: Closing what's running

    /// What closing these panes would stop: Claudes in the middle of an answer, and other programs running.
    /// A Claude that's idle or waiting for you isn't counted: it picks up where it was when it's resumed. Nor
    /// is Claude itself as a program, whatever starts it (`caffeinate claude …`), when Shannon can't tell
    /// what it's doing: it resumes the same way.
    func interrupted(by paneIDs: [UUID]) -> (working: [AIProvider], commands: [String]) {
        var working: [AIProvider] = [], commands: [String] = []
        for pane in paneIDs {
            if cloud(pane) != nil { continue } // it goes on without this Mac
            if let agent = agents[pane] {
                let ai = agent.ai ?? .claude
                if agent.status == .busy { working.append(ai) }
                else if agent.backgroundWork { commands.append("what \(ai.name) left running in the background") }
            } else if let command = sessions.runningCommand(of: pane), !Self.isClaude(command) { commands.append(command) }
        }
        return (working, Array(Set(commands)).sorted())
    }

    /// "ChatGPT is still working", "Claude and ChatGPT are still working".
    static func stillWorking(_ working: [AIProvider]) -> String {
        let names = AIProvider.allCases.filter(working.contains).map(\.name)
        return names.formatted(.list(type: .and)) + (names.count == 1 ? " is" : " are") + " still working"
    }

    /// A program in quotes; what Claude left running, in words.
    static func named(_ command: String) -> String { command.hasPrefix("what ") ? command : "“\(command)”" }

    /// "claude", "caffeinate -i claude --resume …", "/opt/homebrew/bin/claude".
    static func isClaude(_ command: String) -> Bool {
        command.split(separator: " ").prefix(4).contains { $0 == "claude" || $0.hasSuffix("/claude") }
    }

    /// Asks before stopping anything. Nothing running: no question.
    func confirmClosing(_ paneIDs: [UUID], title: String, window: NSWindow?) async -> Bool {
        let (working, commands) = interrupted(by: paneIDs)
        guard !working.isEmpty || !commands.isEmpty else { return true }
        var text: [String] = []
        if working.count == 1 { text.append("\(Self.stillWorking(working)) in it. You can open the session again later, but this answer stops here.") }
        if working.count > 1 { text.append("\(Self.stillWorking(working)) in \(working.count) of them. You can open the sessions again later, but these answers stop here.") }
        if !commands.isEmpty { text.append("This stops \(commands.map(Self.named).formatted(.list(type: .and))).") }
        return await Dialogs.shared.confirm(title, text.joined(separator: " "), action: "Stop and close", danger: true, in: window)
    }

    /// A new name for a session; empty gives back the one it makes itself.
    func askName(of tab: TerminalTab) {
        let window = windowID(containingTab: tab.id).flatMap(nsWindow)
        Task {
            guard let name = await Dialogs.shared.prompt("Rename session", "Leave it empty for the name it gives itself.",
                                                         initial: tab.customTitle ?? tab.displayTitle, action: "Rename", in: window) else { return }
            rename(tab: tab.id, to: name.isEmpty || name == tab.autoTitle ? nil : name)
        }
    }

    func nsWindow(_ windowID: UUID) -> NSWindow? { NSApp.windows.first { ($0 as? TerminalWindow)?.windowID == windowID } }
}
