import AppKit
import SwiftTerm
import SwiftUI
import SystemConfiguration
import ShannonCore

/// SwiftTerm view with hooks for bell, output activity and appearance changes.
final class ShannonTerminalView: LocalProcessTerminalView {
    var onBell: (() -> Void)?
    var onOutput: (() -> Void)?
    /// Took the keyboard (clicked, or focused by us): its pane is now the tab's focused one.
    /// Called by `TerminalWindow`.
    var onFocus: (() -> Void)?

    override func bell(source: Terminal) {
        onBell?()
    }

    /// Return went to its program: typed, or sent from Chat. What its AI does next is an answer to someone.
    var onReturn: (() -> Void)?

    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        if data.contains(13) { onReturn?() }
        super.send(source: source, data: data)
    }

    /// A link to a file, clicked or picked from its menu: opened as Chat opens one (`AppModel.openFile`).
    var onFileLink: ((String, AppModel.FileOpening) -> Void)?
    /// The folder its program runs in, for links relative to it.
    var currentFolder: (() -> String?)?

    /// Web links open in Shannon (see `WebBrowser`), links to files as in Chat: opened, not edited.
    override func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        if let url = URL(string: link), WebBrowser.isWeb(url) {
            WebBrowser.open(url)
        } else if let file = Self.filePath(link), let onFileLink {
            onFileLink(file, .open)
        } else if let url = URL(string: link), url.scheme != nil {
            WebBrowser.open(url)
        }
    }

    // MARK: Pasting

    /// What's copied can hold keys (a page's Copy button puts what it likes there): only its text goes in.
    override func paste(_ sender: Any) {
        // Without text it's still a paste: an AI then looks for a picture.
        guard let text = NSPasteboard.general.string(forType: .string), TypedText.pasted(text) != text else { return super.paste(sender) }
        pasteText(text)
    }

    /// Text as a paste, where the program asked to be told of one.
    func pasteText(_ text: String) {
        let bracketed = getTerminal().bracketedPasteMode
        if bracketed { send(txt: "\u{1b}[200~") }
        send(txt: TypedText.pasted(text))
        if bracketed { send(txt: "\u{1b}[201~") }
    }

    /// A program can put text on the clipboard (OSC 52: a copy made in tmux, or on another Mac). It can't read it: what
    /// you copied last may be a password, and the program at the other end of an ssh is anyone's.
    private func keepClipboardPrivate() {
        getTerminal().registerOscHandler(code: 52) { [weak self] data in
            guard let self, let mark = data.firstIndex(of: UInt8(ascii: ";")),
                  let copied = Data(base64Encoded: Data(data[data.index(after: mark)...])) else { return }
            clipboardCopy(source: self, content: copied)
        }
    }

    /// "file:///x/y.html", "/x/y.html", "~/y.html" or "out/y.html" (from the folder it runs in): the file it names.
    static func filePath(_ link: String) -> String? {
        if let url = URL(string: link), url.isFileURL { return url.path }
        if link.hasPrefix("/") || link.hasPrefix("~/") { return link }
        if !link.isEmpty, URL(string: link)?.scheme == nil { return link.removingPercentEncoding ?? link }
        return nil
    }

    // MARK: Links a program shows (OSC 8), with its mouse on

    /// A program that takes the mouse (Codex, Claude Code) gets every click, so a click on a link it shows
    /// opened its own viewer (a web page as code to edit, an app as "not a file"). A plain click on a link
    /// is Shannon's: it opens it; right-click gives the other ways.
    private var pressedLink: String?

    private func link(at event: NSEvent) -> String? {
        let terminal = getTerminal()
        // The cell size as SwiftTerm measures it: the font's line height, the width of a "W".
        let height = ceil(CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font))
        let width = font.advancement(forGlyph: font.glyph(withName: "W")).width
        guard height > 0, width > 0 else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        let col = Int(point.x / width), row = Int((frame.height - point.y) / height)
        guard (0..<terminal.cols).contains(col), (0..<terminal.rows).contains(row) else { return nil }
        return terminal.link(at: .screen(Position(col: col, row: row)), mode: .explicitOnly)
    }

    override func mouseDown(with event: NSEvent) {
        pressedLink = nil
        if event.clickCount == 1, event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty,
           let link = link(at: event) {
            pressedLink = link
            window?.makeFirstResponder(self)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if pressedLink != nil { return }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if let pressed = pressedLink {
            pressedLink = nil
            if link(at: event) == pressed { requestOpenLink(source: self, link: pressed, params: [:]) }
            return
        }
        super.mouseUp(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        if let link = link(at: event), let file = Self.filePath(link), let onFileLink {
            NSMenu.popUpContextMenu(FileLinkMenu.make(file, path: AppModel.resolveFile(file, in: currentFolder?())?.0, act: onFileLink),
                                    with: event, for: self)
            return
        }
        super.rightMouseDown(with: event)
    }

    /// SwiftTerm paints the default background through `layer.backgroundColor`,
    /// which is a no-op if set before the layer exists; re-apply once hosted.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let bg = nativeBackgroundColor
        nativeBackgroundColor = bg
    }

    /// How many times something was drawn: the same number, the same screen.
    private(set) var writes = 0
    private var lastWrite = Date.distantPast
    /// In the middle of drawing: a screen comes in pieces, and between two of them it's half of one.
    var isDrawing: Bool { drawing || getTerminal().synchronizedOutputActive }
    private var drawing = false
    /// Over once nothing has come for a moment. Looked at in turn on the main queue, not by the clock alone: after
    /// a second of other work the next piece is there, and not drawn yet.
    private func settle() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            if Date().timeIntervalSince(lastWrite) < 0.05 { settle() } else { drawing = false }
        }
    }

    /// Drawn by Shannon itself, not by what runs here.
    func show(_ text: String) {
        feed(text: text)
        writes += 1
    }

    func clear() {
        getTerminal().resetToInitialState()
        writes += 1
    }

    private var lastOutputSignal = Date.distantPast
    #if DEBUG
    private static let logsOutput = ProcessInfo.processInfo.environment["SHANNON_LOG_OUTPUT"] == "1"
    #endif

    /// Every chunk from the pty. Only output that contains a line break counts as
    /// activity: full-screen redraws (tmux's status-line clock, a TUI repainting a
    /// cell) are cursor-addressed and carry none, so they no longer re-mark a tab
    /// moments after you left it. Measured: idle tmux redraw 133 B / 0 LF, a
    /// printed line inside tmux 31 B / 1 LF. Throttled, since chunks can arrive
    /// thousands of times a second.
    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        writes += 1
        lastWrite = Date()
        if !drawing { drawing = true; settle() }
        #if DEBUG
        if Self.logsOutput {
            let lf = slice.reduce(0) { $1 == 10 ? $0 + 1 : $0 }
            DebugLog.write("output \(slice.count)B lf=\(lf)")
        }
        #endif
        guard slice.contains(10) else { return }
        let now = Date()
        if now.timeIntervalSince(lastOutputSignal) > 0.5 {
            lastOutputSignal = now
            onOutput?()
        }
    }

    // MARK: - Dropping files

    /// Files dragged in from Finder are typed as shell-escaped paths, like Terminal.app.
    /// Sent as a bracketed paste when the app asked for one, so Claude Code attaches
    /// a dropped image instead of reading its path as keystrokes.
    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        keepClipboardPrivate()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
        keepClipboardPrivate()
    }

    private func droppedURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedURLs(sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = droppedURLs(sender)
        guard !urls.isEmpty else { return false }
        let base = dropBaseDirectory?()
        let text = urls.map { Self.shellEscaped(Self.shortPath($0.path, relativeTo: base)) }.joined(separator: " ") + " "
        pasteText(text)
        window?.makeFirstResponder(self)
        return true
    }

    /// The folder the program in front works in (Claude's, else the shell's), so a file
    /// dropped from inside it is typed as `src/main.swift` rather than its full path.
    var dropBaseDirectory: (() -> String?)?

    static func shortPath(_ path: String, relativeTo base: String?) -> String {
        guard let base, base != "/" else { return path }
        let prefix = base.hasSuffix("/") ? base : base + "/"
        return path.hasPrefix(prefix) && path.count > prefix.count ? String(path.dropFirst(prefix.count)) : path
    }

    /// Backslash-escapes everything but a safe set, so `My File (1).png` stays one word.
    static func shellEscaped(_ path: String) -> String {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "/._-+,:@%"))
        return path.unicodeScalars.map { safe.contains($0) ? String($0) : "\\" + String($0) }.joined()
    }

    // MARK: - Mac text-editing keys

    /// What a text field does on these keys, as the bytes shells, readline and Claude
    /// Code understand (iTerm2's "Natural Text Editing"). SwiftTerm leaves most of them
    /// unhandled when Option isn't Meta, and sends ⌘← as a word jump. Called by
    /// `TerminalWindow` (SwiftTerm's `keyDown` can't be overridden).
    func handleTextEditingKey(_ event: NSEvent) -> Bool {
        guard let bytes = Self.textEditingBytes(for: event) else { return false }
        selection.active = false
        send(bytes)
        return true
    }

    /// Types a key from another view (Chat showing Claude's dialog) as the bytes a
    /// terminal sends for it. Not through `keyDown`: that interprets keys with the
    /// first responder's input context, which isn't this view.
    func sendKey(_ event: NSEvent) {
        let app = getTerminal().applicationCursor
        let arrows: [UInt16: String] = [126: "A", 125: "B", 124: "C", 123: "D"]
        if let a = arrows[event.keyCode] { send(txt: (app ? "\u{1b}O" : "\u{1b}[") + a); return }
        switch event.keyCode {
        case 36, 76: send(txt: "\r")
        case 53: send(txt: "\u{1b}")
        case 48: send(txt: event.modifierFlags.contains(.shift) ? "\u{1b}[Z" : "\t")
        case 51: send(txt: "\u{7f}")
        case 117: send(txt: "\u{1b}[3~")
        case 115: send(txt: "\u{1b}[H")
        case 119: send(txt: "\u{1b}[F")
        case 116: send(txt: "\u{1b}[5~")
        case 121: send(txt: "\u{1b}[6~")
        default:
            if let chars = event.characters, !chars.isEmpty { send(txt: chars) }
        }
    }

    static func textEditingBytes(for event: NSEvent) -> [UInt8]? {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard let key = event.charactersIgnoringModifiers?.unicodeScalars.first.map({ Int($0.value) }) else { return nil }
        let esc: UInt8 = 0x1b
        let csi: [UInt8] = [esc, 0x5b]
        switch (mods, key) {
        case (.option, NSLeftArrowFunctionKey): return [esc, 0x62]                     // ESC b: word left
        case (.option, NSRightArrowFunctionKey): return [esc, 0x66]                    // ESC f: word right
        case (.command, NSLeftArrowFunctionKey): return [0x01]                         // ^A: line start
        case (.command, NSRightArrowFunctionKey): return [0x05]                        // ^E: line end
        case (.option, 0x7f): return [esc, 0x7f]                                       // ESC DEL: delete word left
        case (.command, 0x7f): return [0x15]                                           // ^U: delete to line start
        case (.option, NSDeleteFunctionKey): return [esc, 0x64]                        // ESC d: delete word right
        case (.command, NSDeleteFunctionKey): return [0x0b]                            // ^K: delete to line end
        // Selecting: xterm's modified arrows, for programs that select text (shells ignore them).
        case ([.option, .shift], NSLeftArrowFunctionKey): return csi + Array("1;4D".utf8)
        case ([.option, .shift], NSRightArrowFunctionKey): return csi + Array("1;4C".utf8)
        case ([.command, .shift], NSLeftArrowFunctionKey): return csi + Array("1;2H".utf8)
        case ([.command, .shift], NSRightArrowFunctionKey): return csi + Array("1;2F".utf8)
        default: return nil
        }
    }
}

/// One shell in one pane of a tab. Owns the view for the pane's whole life so it
/// survives tab switches and moves between windows.
@MainActor
final class TerminalSession: NSObject, LocalProcessTerminalViewDelegate {
    /// The tab's id for its own pane. Changes when this pane inherits the tab's id
    /// because the tab's own pane was closed (see `SessionRegistry.rekey`).
    var paneID: UUID
    let view: ShannonTerminalView
    private(set) var shellTitle: String?
    private(set) var currentDirectory: String?
    private(set) var foregroundProcess: String?
    private(set) var isRunning = false
    /// Claude Code session in the foreground, if any.
    private(set) var agent: AgentSnapshot?
    /// Claude is running but hasn't started its chat: it asks something first (trust this folder, resume a long
    /// chat from a summary), only in the terminal. Set once that has stood there a while, so a Claude starting up isn't it.
    private(set) var claudeAsksFirst = false
    /// What to persist so this Claude session can be resumed after a restart.
    var agentRef: AgentSessionRef? {
        guard let agent, let id = agent.sessionID else { return nil }
        if let ai = agent.ai {
            var ref = AgentSessionRef(sessionID: id, title: agent.title, arguments: [], cwd: agent.cwd)
            ref.ai = ai
            ref.launch = AIAccounts.shared.command(ai)
            return ref
        }
        return AgentSessionRef(sessionID: id, title: agent.title, arguments: claude.arguments, cwd: agent.cwd)
    }
    private let claude = ClaudeWatcher()
    /// ChatGPT's Codex, Grok or Gemini, when one of them runs here instead of Claude.
    private let otherAI = OtherAIWatcher()
    /// Set while a tmux client is in front: the session it shows (persisted for after a restart).
    private(set) var tmuxSession: TmuxSessionRef?
    private let tmux = TmuxProbe()
    /// How ChatGPT, Grok or Gemini was last started here, as a command.
    private(set) var lastAICommand: String?
    /// Says something in ChatGPT's chat once it runs again here.
    func tellNextTime(_ notice: AIScreen.Notice) { otherAI.tellNextTime(notice) }
    /// The Claude process last seen here. Gone from the front isn't gone: it may be
    /// suspended or in another tmux window, and then it can still be resumed.
    private var lastAgentPID: pid_t = 0
    var claudeProcess: pid_t? { lastAgentPID > 0 ? lastAgentPID : nil }
    var agentStillRunning: Bool { lastAgentPID > 0 && kill(lastAgentPID, 0) == 0 }

    var onChange: ((TerminalSession) -> Void)?
    /// Another command runs in front (`commandLine`).
    var onCommand: ((TerminalSession) -> Void)?
    /// Terminal.app-style process part: "caffeinate ◂ claude --dangerously-skip-permissions", or "-zsh".
    private(set) var commandLine: String?
    private var lastGlyphStatus: AgentStatus?
    var onExit: ((TerminalSession, Int32?) -> Void)?
    var onBell: ((TerminalSession) -> Void)?
    var onOutput: ((TerminalSession) -> Void)?
    var onReturn: ((TerminalSession) -> Void)?
    var onFocus: ((TerminalSession) -> Void)?
    /// A link to a file in its output, clicked or picked from its menu.
    var onFileLink: ((TerminalSession, String, AppModel.FileOpening) -> Void)?

    private var pollTimer: Timer?
    private var reportedOnce = false
    private let shellPath: String

    init(paneID: UUID, profile: TerminalProfile, fontSize: CGFloat?) {
        self.paneID = paneID
        self.shellPath = Self.userShell()
        self.view = ShannonTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
        super.init()
        view.processDelegate = self
        view.wantsLayer = true
        profile.apply(to: view, fontSize: fontSize)
        view.onBell = { [weak self] in self.map { $0.onBell?($0) } }
        view.onOutput = { [weak self] in self.map { $0.onOutput?($0) } }
        view.onFocus = { [weak self] in self.map { $0.onFocus?($0) } }
        view.onReturn = { [weak self] in self.map { $0.onReturn?($0) } }
        view.onFileLink = { [weak self] link, how in self.map { $0.onFileLink?($0, link, how) } }
        view.currentFolder = { [weak self] in self?.agent?.cwd ?? self?.currentDirectory }
        // Only the shell's or Claude's folder is known. Under tmux the shell's folder is the
        // client's, not the pane's; ssh or a REPL may be elsewhere entirely: full paths there.
        view.dropBaseDirectory = { [weak self] in
            guard let self else { return nil }
            if let cwd = agent?.cwd { return cwd }
            return tmuxSession == nil && runningCommand == nil ? currentDirectory : nil
        }
        tmux.onAnswer = { [weak self] in self?.poll() }
    }

    func start(cwd: String?) {
        guard !isRunning else { return }
        var isDir: ObjCBool = false
        let dir = cwd.flatMap { FileManager.default.fileExists(atPath: $0, isDirectory: &isDir) && isDir.boolValue ? $0 : nil }
            ?? Self.homeDirectory
        currentDirectory = dir
        let shellName = (shellPath as NSString).lastPathComponent
        view.startProcess(executable: shellPath, args: [], environment: Self.environment(shell: shellPath),
                          execName: "-" + shellName, // leading dash = login shell, like Terminal.app
                          currentDirectory: dir)
        isRunning = true
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        // Not synchronously: start() runs inside SwiftUI's updateNSView.
        DispatchQueue.main.async { [weak self] in self?.poll() }
    }

    /// Kills the shell. Callbacks are dropped first: an exit we caused must not
    /// feed back into the model (e.g. closing tabs while the app quits).
    func terminate() {
        onExit = nil
        onChange = nil
        onCommand = nil
        onFocus = nil
        pollTimer?.invalidate()
        pollTimer = nil
        // As closing a terminal's window does. A shell at its prompt ignores the SIGTERM that SwiftTerm sends: it
        // stayed, and the AI in it with it, for as long as Shannon was open.
        let shell = shellPid
        if isRunning, shell > 1 {
            kill(shell, SIGHUP)
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) { waitpid(shell, nil, WNOHANG) }
        }
        if isRunning { view.terminate() }
        isRunning = false
    }

    var shellPid: pid_t { view.process?.shellPid ?? 0 }

    /// Name of a non-shell command running in the foreground, e.g. "vim".
    /// What's on Claude Code's prompt line (the "❯" row under its top rule) when nothing
    /// was typed there: the grey suggestion Claude offers, read off the screen.
    /// How many "[Image #N]" Claude Code's input box holds: a pasted image's path becomes one
    /// once Claude has read the file. Nil when the box isn't on screen.
    /// The screen as text, top to bottom. Read again only once something was drawn, or it was resized:
    /// every chat's is looked at each second, and most are still. Always the program's own screen, wherever you've
    /// scrolled to.
    func screenRows() -> [String] {
        let t = view.getTerminal(), now = [view.writes, t.cols, t.rows]
        if let screen, screen.of == now { return screen.rows }
        let rows = t.liveLines().map { $0?.words ?? "" }
        screen = (now, rows)
        return rows
    }
    private var screen: (of: [Int], rows: [String])?

    func pastedImageCount() -> Int? {
        let lines = screenRows()
        // The box: from the "❯" line under a rule, to the next rule.
        guard let start = lines.indices.reversed().first(where: { i in
            i > 0 && lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("❯") && lines[i - 1].contains("──")
        }) else { return nil }
        let end = lines[start...].firstIndex { $0.contains("──") } ?? lines.count
        return lines[start..<end].joined(separator: "\n").components(separatedBy: "[Image").count - 1
    }

    func promptSuggestion() -> String? {
        let rows = screenRows()
        guard let box = AIScreen.claudeField(rows) else { return nil }
        let line = rows[box].trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("❯") else { return nil }
        let text = line.dropFirst().trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    /// Whether the AI's message field is on screen. Its dialogs (pickers, panels, `/btw`'s answer) take its place.
    var showsField: Bool { AIScreen.read(screenRows(), by: agent?.ai ?? .claude).state == .field }

    /// Another AI can be written to: its field is up. Over anything else the Return would answer that: Grok's
    /// first question, whether you trust the folder, took a message for a yes.
    var takesMessage: Bool { agent?.ai == nil || showsField }

    /// What has stood where the AI's message field should be, looked at once a second.
    private var covered = CoveredField()

    /// What the AI's screen shows. While it loads there's only the command that started it: nothing of its own yet.
    private func read(_ rows: [String], by ai: AIProvider) -> AIScreen {
        let screen = AIScreen.read(rows, by: ai)
        guard screen.state == .other, !covered.fieldSeen,
              AIScreen.isOnlyStarted(rows, arguments: ai == .claude ? claude.arguments : otherAI.arguments) else { return screen }
        return AIScreen(.blank)
    }

    /// The word Claude Code's spinner shows while it works ("Cogitating…"), read off the
    /// screen above its message box, so Chat knows it started before its files say so.
    func claudeActivity() -> String? {
        if agent?.ai != nil { return nil }
        let rows = screenRows()
        let spinners: Set<Character> = ["·", "✢", "✳", "✶", "✻", "✽", "*", "∗"]
        // The message box's top rule: the spinner sits a few rows above it.
        guard let box = AIScreen.claudeField(rows) else { return nil }
        for row in stride(from: box - 2, through: max(0, box - 14), by: -1) {
            let trimmed = rows[row].trimmingCharacters(in: .whitespaces)
            guard let first = trimmed.first, spinners.contains(first),
                  let dots = trimmed.firstIndex(of: "…") else { continue }
            let word = trimmed[trimmed.index(after: trimmed.startIndex)...dots].trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty, word.count < 40 else { continue }
            return word
        }
        return nil
    }

    /// What an AI shows in place of its message field, for Chat to show too.
    struct OpenDialog: Equatable {
        let ai: AIProvider
        /// The rows as drawn, with their colors, and as text.
        let rows: [AttributedString]
        let text: [String]
        /// Keys it says you can press.
        let keys: [KeyHint]
        /// A panel you opened yourself (Claude's /model, /config).
        var isPanel = false
        /// Not a question Shannon recognises: whatever is there.
        var isOther = false
        /// It's updating itself: nothing to answer.
        var isUpdating = false

        /// It as a question with numbered answers. Asked for several times a second by whatever shows it, so
        /// the last few are kept: a box is only read again once it says something else.
        @MainActor var ask: ClaudeAsk? {
            let box = Box(ai: ai, text: text)
            if let known = Self.read.first(where: { $0.box == box }) { return known.ask }
            let ask = ClaudeAsk(rows: text, by: ai)
            Self.read.insert((box, ask), at: 0)
            if Self.read.count > 12 { Self.read.removeLast() }
            return ask
        }
        private struct Box: Equatable { let ai: AIProvider, text: [String] }
        @MainActor private static var read: [(box: Box, ask: ClaudeAsk?)] = []
        /// Gemini's sign-in, which has a card of its own.
        @MainActor var geminiSignIn: GeminiSignIn? { ai == .google ? GeminiSignIn(rows: text, by: ai) : nil }
        /// Antigravity's first question, before it has ever run, and the one about a folder: with cards of their own too.
        var terms: AntigravityStart.Terms? { if ai == .antigravity, case .terms(let terms)? = AntigravityStart(onScreen: text) { terms } else { nil } }
        var trust: AntigravityTrust? { ai == .antigravity ? AntigravityTrust(rows: text) : nil }
        /// The same, when it's simple enough to show as the app's own; a panel shows as it's drawn.
        @MainActor var simpleAsk: ClaudeAsk? { isPanel ? nil : ask.flatMap { $0.isSimple ? $0 : nil } }
    }

    /// The AI's open dialog: a question, a panel (pickers, `/btw`), or anything else that stands where its
    /// message field should be. Nil while the field shows. `waiting`: it says it waits for you (or you must
    /// not write to it now), so whatever is there counts at once; else it must have been there a moment.
    ///
    /// While the screen is being drawn it's what it was just before: Claude counts down in some of its questions and
    /// draws them again every second, and half a question was shown as "Claude shows this". `now`: as it is this
    /// moment, to answer it.
    func openDialog(waiting: Bool, now: Bool = false) -> OpenDialog? {
        if !now, let last = lastDialog, last.waiting == waiting, view.isDrawing, Date().timeIntervalSince(last.at) < 1.5 { return last.dialog }
        let dialog = readDialog(waiting: waiting)
        if !now || !view.isDrawing { lastDialog = (dialog, waiting, Date()) }
        return dialog
    }
    private var lastDialog: (dialog: OpenDialog?, waiting: Bool, at: Date)?

    /// Once its screen is whole, or after a moment.
    func drawn() async {
        for _ in 0..<30 where view.isDrawing { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func readDialog(waiting: Bool) -> OpenDialog? {
        let ai = agent?.ai ?? .claude
        let t = view.getTerminal()
        let lines = t.liveLines()
        let text = lines.map { $0?.words ?? "" }
        let screen = read(text, by: ai)
        let updating = screen.state == .other && ai.isUpdating(onScreen: text)
        switch screen.state {
        case .field, .blank: return nil
        case .panel, .question: break
        case .other:
            guard !screen.rows.isEmpty else { return nil }
            if updating || (ai == .claude ? waiting : ai.question(onScreen: text) != nil) { break }
            guard covered.shows() else { return nil }
        }
        return OpenDialog(ai: ai, rows: screen.rows.map { lines[$0].map(Self.attributed) ?? AttributedString() },
                          text: Array(text[screen.rows]), keys: screen.keys,
                          isPanel: screen.state == .panel, isOther: screen.state == .other, isUpdating: updating)
    }

    /// Its message field still has what you sent, or that's nowhere on its screen.
    func holds(_ sent: String) -> Bool { AIScreen.holds(screenRows(), by: agent?.ai ?? .claude, sent) }
    func shows(_ sent: String) -> Bool { AIScreen.shows(screenRows(), by: agent?.ai ?? .claude, sent) }
    /// No message has reached it yet, as far as its screen says.
    var isNewChat: Bool { AIScreen.isNewChat(screenRows(), by: agent?.ai ?? .claude) }

    /// What the terminal shows under your last message, for when the conversation has no answer to show. Not what
    /// it had said before, which the conversation has.
    func lastSaid(to sent: String?, before conversation: [String]) -> OpenDialog? {
        let ai = agent?.ai ?? .claude
        let t = view.getTerminal()
        let lines = t.liveLines()
        let text = lines.map { $0?.words ?? "" }
        guard let rows = AIScreen.said(text, by: ai, sent: sent), !AIScreen.repeats(Array(text[rows]), conversation) else { return nil }
        return OpenDialog(ai: ai, rows: rows.map { lines[$0].map(Self.attributed) ?? AttributedString() }, text: Array(text[rows]), keys: [], isOther: true)
    }

    /// Notes what stands in the field's place, and marks an AI that waits there as waiting: what isn't in its
    /// own files (an update to install, a session to pick up from a summary) is only on its screen.
    private func noteField(_ agent: inout AgentSnapshot?) {
        guard let now = agent else { return }
        let ai = now.ai ?? .claude
        let rows = screenRows()
        noteFoldedQuestions(&agent, rows, ai)
        if passColors(rows, ai) { return }
        if now.status == .waiting, isPutOff?(now.waitingFor) == true { // left for later: quiet until you take it up again
            agent?.status = .idle
            agent?.waitingFor = nil
            return
        }
        makeRoom(rows, ai)
        let screen = read(rows, by: ai)
        // Working, Claude redraws its whole screen: a moment without its box says nothing. Nor that it has had one:
        // opening an earlier chat, it says it works before it draws anything.
        let state = now.status == .busy && screen.state == .other ? .blank : screen.state
        covered.note(state, rows[screen.rows])
        if ai == .claude { agent?.starts = claude.starts(now, rows: rows, fieldIsUp: screen.state == .field) }
        guard now.status == .idle else { return }
        if state == .other, ai.isUpdating(onScreen: rows) { agent?.status = .busy; return }
        if state == .question || (state == .other && covered.waits()) {
            let asked = ai == .claude ? nil : ai.question(onScreen: rows)
            if isPutOff?(asked) == true { return } // left for later: quiet until you take it up again
            agent?.status = .waiting
            agent?.waitingFor = asked
        }
    }

    /// Claude leaves out the top of a question taller than its terminal ("↑ 9 more lines"): what it wants to run.
    /// While nobody looks at that terminal it gets the rows it lacks, and Claude draws all of it. Shown again,
    /// the terminal takes the size of its place.
    private func makeRoom(_ rows: [String], _ ai: AIProvider) {
        guard ai == .claude, let missing = AIScreen.linesLeftOut(rows), view.isHidden || view.superview == nil, rows.count > 0 else { return }
        let wanted = min(rows.count + missing + 2, 160)
        guard wanted > rows.count else { return }
        view.setFrameSize(NSSize(width: view.frame.width, height: (view.frame.height / CGFloat(rows.count) * CGFloat(wanted)).rounded(.up)))
    }

    /// Whether Chat may open the questions ChatGPT folds away while it works: you read this chat there, and
    /// nothing is on its way into the field.
    var mayOpenQuestions: (() -> Bool)?
    /// Whether you said "Not now" to what it asks before it starts.
    var isPutOff: ((String?) -> Bool)?
    private var openings = 0

    /// ChatGPT asked while it goes on working, and its terminal only says "2 questions": opened, they're a question
    /// like any other. In the terminal you open them yourself; there, and if it won't open, the chat needs you.
    private func noteFoldedQuestions(_ agent: inout AgentSnapshot?, _ rows: [String], _ ai: AIProvider) {
        guard AIScreen.foldsQuestions(rows, by: ai) else { openings = 0; return }
        if openings < 4, let mayOpenQuestions, mayOpenQuestions() {
            openings += 1
            view.send(txt: AIScreen.openQuestions)
            return
        }
        agent?.status = .waiting
        agent?.waitingFor = "something, while it works"
    }

    /// Antigravity's very first screen asks for the colors of a terminal. In Chat there's none to color: its own are kept, as they're
    /// picked already. In the terminal you choose. True while that's being done.
    private func passColors(_ rows: [String], _ ai: AIProvider) -> Bool {
        guard ai == .antigravity, AntigravityStart(onScreen: rows) == .colors else { colorsPassed = 0; return false }
        guard colorsPassed < 4, let mayOpenQuestions, mayOpenQuestions() else { return false }
        colorsPassed += 1
        view.send(txt: "\r")
        return true
    }
    private var colorsPassed = 0

    private static func attributed(_ line: BufferLine) -> AttributedString {
        var out = AttributedString()
        var run = ""
        var runAttribute: Attribute?
        func flush() {
            guard let a = runAttribute, !run.isEmpty else { return }
            var piece = AttributedString(run)
            let inverse = a.style.contains(.inverse)
            var fg = color(inverse ? a.bg : a.fg) ?? (inverse ? Theme.terminal : Theme.text)
            if a.style.contains(.dim) { fg = fg.withAlphaComponent(0.6) }
            piece.swiftUI.foregroundColor = SwiftUI.Color(nsColor: fg)
            if let bg = color(inverse ? a.fg : a.bg) ?? (inverse ? Theme.text : nil) {
                piece.swiftUI.backgroundColor = SwiftUI.Color(nsColor: bg)
            }
            if a.style.contains(.bold) { piece.inlinePresentationIntent = .stronglyEmphasized }
            out += piece
            run = ""
        }
        let width = line.getTrimmedLength()
        for i in 0..<width {
            let cell = line[i]
            guard cell.width > 0 else { continue } // the second half of a wide character
            if cell.attribute != runAttribute { flush(); runAttribute = cell.attribute }
            let c = cell.getCharacter()
            run.append(c == "\u{0}" ? " " : c)
        }
        flush()
        return out
    }

    /// A cell color as an NSColor; nil for the terminal's own default.
    private static func color(_ c: Attribute.Color) -> NSColor? {
        switch c {
        case .trueColor(let r, let g, let b):
            return NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        case .ansi256(let code):
            return xterm(Int(code))
        case .defaultColor, .defaultInvertedColor:
            return nil
        }
    }

    /// The standard xterm 256-color palette.
    private static func xterm(_ code: Int) -> NSColor {
        let basic: [UInt32] = [0x000000, 0xCD3131, 0x0DBC79, 0xE5E510, 0x2472C8, 0xBC3FBC, 0x11A8CD, 0xE5E5E5,
                               0x666666, 0xF14C4C, 0x23D18B, 0xF5F543, 0x3B8EEA, 0xD670D6, 0x29B8DB, 0xFFFFFF]
        if code < 16 { return NSColor(hex: basic[code]) }
        if code >= 232 { let v = CGFloat(8 + (code - 232) * 10) / 255; return NSColor(srgbRed: v, green: v, blue: v, alpha: 1) }
        let i = code - 16
        func level(_ n: Int) -> CGFloat { n == 0 ? 0 : CGFloat(55 + n * 40) / 255 }
        return NSColor(srgbRed: level(i / 36), green: level(i / 6 % 6), blue: level(i % 6), alpha: 1)
    }

    /// The terminal's text, scrollback included, one string per row.
    func bufferLines() -> [String] {
        String(decoding: view.getTerminal().getBufferAsData(), as: UTF8.self).components(separatedBy: "\n")
    }

    var runningCommand: String? {
        guard isRunning, let pgid = ProcessInspector.foregroundGroup(ptyFD: view.process.childfd),
              pgid != shellPid else { return nil }
        return ProcessInspector.commandName(of: pgid)
    }

    /// Title shown when the user has not renamed the tab.
    var autoTitle: String {
        let folder = currentDirectory.map(Self.prettyFolder) ?? "Terminal"
        if let agent {
            return agent.title ?? "\((agent.ai ?? .claude).name) in \(folder)"
        }
        let base: String
        switch shellTitle.flatMap({ ShellTitle.classify($0, localHostNames: Self.localHostNames) }) {
        case .remote(let host, let path)?: base = "\(host): \(Self.prettyFolder(path))"
        case .custom(let t)?: base = t
        case .localPrompt?, nil: base = folder
        }
        if let cmd = foregroundProcess, !base.contains(cmd) { return "\(cmd) in \(base)" }
        return base
    }

    /// This Mac's names, as it knows them itself: `ProcessInfo.hostName` asks the network, and held the whole app
    /// until it answered.
    private static let localHostNames: [String] = {
        var name = [CChar](repeating: 0, count: 256)
        gethostname(&name, name.count - 1)
        return [String(cString: name), SCDynamicStoreCopyLocalHostName(nil) as String?, SCDynamicStoreCopyComputerName(nil, nil) as String?].compactMap { $0 }
    }()

    private var gate = LookGate()

    /// Looks at what runs here, in the background, then takes the answer.
    private func poll() {
        guard isRunning, gate.ask() else { return }
        look()
    }

    private func look() {
        ProcessLook.take(.init(shell: shellPid, shellPath: shellPath, tmuxPane: tmux.pane?.panePID, notAI: otherAI.resting)) { [weak self] look in
            guard let self else { return }
            let again = gate.back()
            // The shell it was about may be gone by now.
            if isRunning, look.question.shell == shellPid { take(look) }
            if again { isRunning ? self.look() : (gate = LookGate()) }
        }
    }

    private func take(_ look: ProcessLook) {
        // The tmux pane changed while it looked at the one before: the next look is on its way.
        if look.question.tmuxPane != tmux.pane?.panePID, tmux.pane != nil { return }
        let cwd = look.cwd ?? currentDirectory
        // A tmux client in front: follow the pane it shows instead (its own foreground
        // group and the title its program set), and remember the session.
        var agentGroup = look.agentGroup
        var title = shellTitle
        var newTmux: TmuxSessionRef?
        if look.inTmux, let client = look.group, let tty = ProcessInspector.ttyName(ptyMaster: view.process.childfd) {
            tmux.refresh(clientPID: client, clientTTY: tty)
            if let pane = tmux.pane {
                newTmux = TmuxSessionRef(session: pane.session, socketArgs: tmux.socketArgs)
                title = pane.title
            } else {
                agentGroup = nil
            }
        } else {
            tmux.reset()
        }
        var newAgent = claude.update(look, group: agentGroup, terminalTitle: title, titleNeedsRecord: look.inTmux)
        if newAgent != nil { lastAgentPID = claude.pid }
        if newAgent == nil {
            newAgent = otherAI.update(look, group: agentGroup, cwd: cwd) { screenRows() }
            if newAgent != nil {
                lastAgentPID = otherAI.pid
                lastAICommand = AISessionMatch.command(otherAI.arguments)
            }
        }
        noteField(&newAgent)
        var asksFirst = false
        if newAgent == nil, agentGroup != nil, look.agentCommand == "claude" {
            let rows = screenRows(), screen = read(rows, by: .claude)
            covered.note(screen.state, rows[screen.rows])
            if screen.state == .question, let asking = claude.asking(cwd: cwd) {
                newAgent = asking // Chat shows what it asks
            } else {
                // A sign-in can go on moving: after a while it counts all the same.
                asksFirst = screen.state == .other && (covered.waits() || covered.shows(for: 30))
            }
        } else if newAgent == nil {
            covered = CoveredField()
        }
        if look.commandLine != commandLine {
            commandLine = look.commandLine
            onCommand?(self)
        }
        // Always report the first poll: a tab that starts in its folder and whose shell
        // never sets a title would otherwise keep the placeholder name.
        if !reportedOnce || cwd != currentDirectory || look.command != foregroundProcess || newAgent != agent || newTmux != tmuxSession
            || asksFirst != claudeAsksFirst {
            reportedOnce = true
            claudeAsksFirst = asksFirst
            currentDirectory = cwd
            foregroundProcess = look.command
            agent = newAgent
            tmuxSession = newTmux
            onChange?(self)
        }
    }

    // MARK: - LocalProcessTerminalViewDelegate

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        MainActor.assumeIsolated {
            let now = ClaudeTitle.parse(title), was = shellTitle.flatMap(ClaudeTitle.parse)
            shellTitle = title
            // Spinner frames arrive several times a second: nothing else changed.
            if let now, let was, now == was { return }
            let glyphStatus = now?.status
            let statusFlipped = glyphStatus != lastGlyphStatus
            lastGlyphStatus = glyphStatus
            // Only a busy/idle flip needs a re-read.
            if statusFlipped, glyphStatus != nil { poll() }
            onChange?(self)
        }
    }

    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        MainActor.assumeIsolated {
            // OSC 7 sends a file:// URL.
            guard let directory else { return }
            let path = URL(string: directory)?.path ?? directory
            guard !path.isEmpty, path != currentDirectory else { return }
            currentDirectory = path
            onChange?(self)
        }
    }

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        MainActor.assumeIsolated {
            isRunning = false
            pollTimer?.invalidate()
            onExit?(self, exitCode)
        }
    }

    // MARK: - Environment

    static func userShell() -> String {
        if let pw = getpwuid(getuid()), let sh = pw.pointee.pw_shell {
            let s = String(cString: sh)
            if FileManager.default.isExecutableFile(atPath: s) { return s }
        }
        return ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    }

    static func environment(shell: String) -> [String] {
        let inherited = ProcessInfo.processInfo.environment
        var env: [String: String] = [:]
        // CLAUDE_CONFIG_DIR: the app watches Claude's files there, so the shells' `claude` must use it too.
        for key in ["HOME", "USER", "LOGNAME", "PATH", "TMPDIR", "SSH_AUTH_SOCK", "__CF_USER_TEXT_ENCODING", "CLAUDE_CONFIG_DIR", "SHANNON_BACKGROUND",
                    "ATLAST_SUPPORT_DIR"] { // the last, so a dev copy's tools talk to its own browser
            if let v = inherited[key] { env[key] = v }
        }
        #if DEBUG
        // A test copy with stand-in AIs: its shells find those, never the real ones.
        if inherited["SHANNON_AI_HOME"] != nil, let own = inherited["ZDOTDIR"] { env["ZDOTDIR"] = own }
        #endif
        env["HOME"] = Self.homeDirectory
        env["USER"] = env["USER"] ?? NSUserName()
        env["LOGNAME"] = env["LOGNAME"] ?? NSUserName()
        // Last, so your own settings go first: Claude Code's installer puts it there, and a new Mac's terminal doesn't look.
        env["PATH"] = (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin") + ":" + Self.homeDirectory + "/.local/bin"
        env["SHELL"] = shell
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["LANG"] = inherited["LANG"] ?? "en_US.UTF-8"
        // Claude browses in Atlast: without this, "Claude in Chrome" joins every session when it's on by
        // default in Claude Code. (`claude --chrome` still turns it on, if you ask for it.)
        env["CLAUDE_CODE_ENABLE_CFC"] = "false"
        env["BROWSER"] = ClaudeAccount.browserCommand // pages the tools open, and Claude's sign-in
        env["TERM_PROGRAM"] = "Shannon"
        env["TERM_PROGRAM_VERSION"] = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        return env.map { "\($0.key)=\($0.value)" }
    }

    /// `$HOME` when set, like a shell, else the account's home. (`NSHomeDirectory()`
    /// ignores `$HOME`; honouring it lets the README demo run in a clean home folder.)
    static let homeDirectory: String = {
        if let h = ProcessInfo.processInfo.environment["HOME"], !h.isEmpty { return h }
        return NSHomeDirectory()
    }()

    static func prettyFolder(_ path: String) -> String {
        if path == homeDirectory || path == "~" { return "~" }
        if path == "/" { return "/" }
        return (path as NSString).lastPathComponent
    }
}

private extension BufferLine {
    /// As text, up to its last cell with something in it.
    var words: String { AIScreen.row((0..<getTrimmedLength()).lazy.map { (self[$0].getCharacter(), Int(self[$0].width)) }) }
}
