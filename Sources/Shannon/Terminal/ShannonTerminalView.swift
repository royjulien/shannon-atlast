import AppKit
import ShannonCore
import SwiftTerm

/// SwiftTerm's terminal, with what a Mac app adds to it: links and files open in Shannon, a file dropped on it is typed,
/// and the keys for moving in text do as in any text field.
final class ShannonTerminalView: LocalProcessTerminalView {
    /// What happens in it that others want to know.
    enum News {
        case bell
        /// Something was printed, not just drawn again (`printed`).
        case printed
        /// It took the keyboard, clicked or by our doing. `TerminalWindow` says so.
        case focused
        /// Return went to its program, typed or sent from Chat: what an AI does next is an answer to someone.
        case returned
        /// A link to a file was clicked, or picked from its menu; it opens as in Chat (`AppModel.openFile`).
        case fileLink(String, AppModel.FileOpening)
    }

    var tell: ((News) -> Void)?
    /// The folder of the program in front: a link can be relative to it.
    var linkFolder: () -> String? = { nil }
    /// The same when it's sure, else nil: a file dropped from inside it is typed as `src/main.swift`.
    var dropFolder: () -> String? = { nil }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        registerForDraggedTypes([.fileURL])
        keepClipboardPrivate()
    }

    /// SwiftTerm puts its background on its layer, which isn't there until it's in a window: set again then.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let paper = nativeBackgroundColor
        nativeBackgroundColor = paper
    }

    override func bell(source: Terminal) { tell?(.bell) }

    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        if data.contains(UInt8(ascii: "\r")) { tell?(.returned) }
        super.send(source: source, data: data)
    }

    /// Web links open in Shannon (see `WebBrowser`), links to files as in Chat: opened, not edited.
    override func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        let url = URL(string: link)
        if let url, WebBrowser.isWeb(url) { WebBrowser.open(url) }
        else if let file = Self.filePath(link), let tell { tell(.fileLink(file, .open)) }
        else if let url, url.scheme != nil { WebBrowser.open(url) }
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
        if let link = link(at: event), let file = Self.filePath(link), let tell {
            NSMenu.popUpContextMenu(FileLinkMenu.make(file, path: AppModel.resolveFile(file, in: linkFolder())?.0, act: { tell(.fileLink($0, $1)) }),
                                    with: event, for: self)
            return
        }
        super.rightMouseDown(with: event)
    }

    // MARK: What's drawn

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

    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        writes += 1
        lastWrite = Date()
        if !drawing { drawing = true; settle() }
        printed(slice)
    }

    /// Whether what came is something new to read, which marks a chat you're not looking at. A line that ended is; a
    /// screen drawn again in place (tmux's clock, a counter) has no end of line in it. Output comes in thousands of
    /// pieces a second: said twice a second at most.
    private func printed(_ piece: ArraySlice<UInt8>) {
        #if DEBUG
        if Self.logsOutput { DebugLog.write("output \(piece.count)B lf=\(piece.count { $0 == Self.lineEnd })") }
        #endif
        guard piece.contains(Self.lineEnd), lastWrite.timeIntervalSince(lastPrint) > 0.5 else { return }
        lastPrint = lastWrite
        tell?(.printed)
    }

    private var lastPrint = Date.distantPast
    private static let lineEnd = UInt8(ascii: "\n")
    #if DEBUG
    private static let logsOutput = ProcessInfo.processInfo.environment["SHANNON_LOG_OUTPUT"] == "1"
    #endif

    // MARK: Files dropped on it

    private func files(in drag: NSDraggingInfo) -> [String] {
        let urls = drag.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (urls as? [URL] ?? []).map(\.path)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { files(in: sender).isEmpty ? [] : .copy }

    /// Typed as you would, one word each. As a paste, when the program knows of those: Claude Code then takes a
    /// picture for what it is.
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = files(in: sender), folder = dropFolder()
        guard !files.isEmpty else { return false }
        pasteText(files.map { ShellWord.escaped(ShellWord.path($0, from: folder)) + " " }.joined())
        window?.makeFirstResponder(self)
        return true
    }

    // MARK: Keys

    /// Takes a key that moves or deletes in text, for the program to do it. SwiftTerm leaves most of them out unless
    /// Option is Meta, and has ⌘← go one word. (Its `keyDown` can't be overridden: `TerminalWindow` calls this.)
    func movesInText(_ event: NSEvent) -> Bool {
        guard let keys = TerminalKeys.inText(event) else { return false }
        selection.active = false
        send(txt: keys)
        return true
    }

    /// Types a key pressed in another view (Chat, while it shows Claude's question). `keyDown` would have the input
    /// system of the view with the keyboard read it, which isn't this one.
    func type(_ event: NSEvent) {
        let keys = TerminalKeys.plain(event, arrowsForApp: getTerminal().applicationCursor)
        if !keys.isEmpty { send(txt: keys) }
    }
}
