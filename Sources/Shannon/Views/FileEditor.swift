import AppKit
import AtlastKit
import SwiftUI

/// What the bar above a file shows: unsaved changes, a change on disk, a problem.
@MainActor @Observable
final class FileEditorState {
    let path: String
    /// Edited since it was opened or saved.
    var dirty = false
    /// The file changed on disk while you had unsaved edits: reload or keep yours.
    var changedOnDisk = false
    /// It can't be shown (missing, a folder, not text) or couldn't be saved.
    var problem: String?
    var readOnly = false
    var lines = 0

    init(path: String) { self.path = path }
}

/// A file open in a pane, over its terminal: its text in the terminal's font, colored by
/// language, with line numbers. ⌘S saves; ⌘F finds; ⌘Z undoes. Follows the file on disk:
/// when Claude (or anything) changes it and you have no unsaved edits, it reloads.
@MainActor
final class FileEditorView: NSView {
    let state: FileEditorState
    var path: String { state.path }
    /// Typing or clicking here focuses this pane.
    var onFocus: (() -> Void)?

    let textView: CodeTextView
    private let scroll = NSScrollView()
    private let ruler: LineNumberRuler
    private var bar: NSHostingView<FileEditorBar>!
    private var language: String?
    private var diskStamp: (date: Date?, size: Int)?
    private var watch: Timer?
    private var highlightTask: Task<Void, Never>?
    private var edits = 0
    private var waiting: (() -> Void)?

    static let barHeight: CGFloat = 26
    /// Bigger files open read-only and without colors.
    static let editLimit = 4 * 1024 * 1024
    static let highlightLimit = 400_000

    init(path: String, font: NSFont) {
        state = FileEditorState(path: path)
        textView = CodeTextView(usingTextLayoutManager: false)
        ruler = LineNumberRuler(textView: textView)
        super.init(frame: .zero)
        language = SyntaxColors.language(ofPath: path)

        textView.font = font
        textView.textColor = Theme.text
        textView.backgroundColor = Theme.terminal
        textView.insertionPointColor = Theme.accent
        textView.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.editor = self

        // Views don't clip by default: the ruler would draw over the panes around it.
        clipsToBounds = true
        ruler.clipsToBounds = true
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.terminal
        scroll.borderType = .noBorder
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        addSubview(scroll)

        bar = NSHostingView(rootView: FileEditorBar(state: state, editor: self))
        addSubview(bar)

        load()
        NotificationCenter.default.addObserver(self, selector: #selector(textChanged),
                                               name: NSText.didChangeNotification, object: textView)
        NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged),
                                               name: NSTextView.didChangeSelectionNotification, object: textView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        bar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: Self.barHeight)
        scroll.frame = NSRect(x: 0, y: Self.barHeight, width: bounds.width, height: max(0, bounds.height - Self.barHeight))
        showWaiting()
    }

    /// Puts the cursor in the file, on this line if there is one, as soon as the file is on screen: its pane is drawn
    /// at once or a moment later.
    func show(line: Int?) {
        waiting = { [weak self] in
            guard let self else { return }
            window?.makeFirstResponder(textView)
            if let line { reveal(line: line) }
        }
        showWaiting()
    }

    private func showWaiting() {
        guard let show = waiting, window != nil, scroll.frame.height > 0 else { return }
        waiting = nil
        DispatchQueue.main.async(execute: show)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watch?.invalidate()
        guard window != nil else { return }
        checkDisk()
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDisk() }
        }
    }

    func stop() {
        watch?.invalidate()
        highlightTask?.cancel()
    }

    func setFont(_ font: NSFont) {
        guard textView.font != font else { return }
        textView.font = font
        ruler.needsDisplay = true
    }

    // MARK: - Reading and saving

    private static func stamp(_ path: String) -> (date: Date?, size: Int)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        return (a[.modificationDate] as? Date, (a[.size] as? NSNumber)?.intValue ?? 0)
    }

    /// Reads the file into the view; keeps the selection and scroll position on a reload.
    func load(keepPlace: Bool = false) {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else {
            show(problem: "This file doesn't exist (any more)."); return
        }
        guard !isFolder.boolValue else { show(problem: "This is a folder."); return }
        guard let data = FileManager.default.contents(atPath: path) else { show(problem: "This file can't be read."); return }
        guard let text = String(data: data, encoding: .utf8) else { show(problem: "This isn't a text file."); return }
        let selection = textView.selectedRanges
        let scrolled = scroll.contentView.bounds.origin
        state.problem = nil
        state.readOnly = data.count > Self.editLimit
        textView.isEditable = !state.readOnly
        textView.string = text
        textView.undoManager?.removeAllActions()
        diskStamp = Self.stamp(path)
        state.dirty = false
        state.changedOnDisk = false
        ruler.textDidChange()
        highlight(now: true)
        if keepPlace {
            let length = (text as NSString).length, kept = selection.filter { NSMaxRange($0.rangeValue) <= length }
            textView.selectedRanges = kept.isEmpty ? [NSValue(range: NSRange(location: 0, length: 0))] : kept
            scroll.contentView.scroll(to: scrolled)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    private func show(problem: String) {
        state.problem = problem
        state.readOnly = true
        textView.isEditable = false
        textView.string = ""
        ruler.textDidChange()
    }

    @discardableResult
    func save() -> Bool {
        guard !state.readOnly else { return false }
        do {
            // In place, not a swap: the file keeps its permissions and links.
            try Data(textView.string.utf8).write(to: URL(fileURLWithPath: path))
        } catch {
            state.problem = "Couldn't save: \(error.localizedDescription)"
            return false
        }
        diskStamp = Self.stamp(path)
        state.dirty = false
        state.changedOnDisk = false
        state.problem = nil
        return true
    }

    /// Reloads when the file changed on disk, unless you have unsaved edits (then the bar asks).
    private func checkDisk() {
        guard state.problem == nil || diskStamp == nil else { return }
        let now = Self.stamp(path)
        guard now?.date != diskStamp?.date || now?.size != diskStamp?.size else { return }
        if now == nil { if diskStamp != nil { show(problem: "This file was deleted or moved."); diskStamp = nil }; return }
        if state.dirty { state.changedOnDisk = true; diskStamp = now } else { load(keepPlace: true) }
    }

    /// Selects a line (1-based) and scrolls it to the middle.
    func reveal(line: Int) {
        let text = textView.string as NSString
        var start = 0, current = 1
        while current < line, start < text.length {
            let r = text.lineRange(for: NSRange(location: start, length: 0))
            start = NSMaxRange(r)
            current += 1
        }
        let range = text.lineRange(for: NSRange(location: min(start, text.length), length: 0))
        textView.setSelectedRange(NSRange(location: range.location, length: 0))
        textView.scrollRangeToVisible(range)
        textView.showFindIndicator(for: range.length > 0 ? NSRange(location: range.location, length: range.length - (text.substring(with: range).hasSuffix("\n") ? 1 : 0)) : range)
    }

    // MARK: - Editing

    /// The caret's line number is brighter.
    @objc private func selectionChanged() { ruler.needsDisplay = true }

    @objc private func textChanged() {
        state.dirty = true
        edits += 1
        ruler.textDidChange()
        highlight(now: false)
    }

    /// Colors the text off the main thread, a moment after you stop typing. As temporary
    /// attributes: they never reach the file, the undo stack, or the text you copy.
    private func highlight(now: Bool) {
        highlightTask?.cancel()
        guard let layout = textView.layoutManager else { return }
        let text = textView.string
        let all = NSRange(location: 0, length: (text as NSString).length)
        guard all.length <= Self.highlightLimit else {
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
            return
        }
        let language = language
        let version = edits
        highlightTask = Task { [weak self] in
            if !now { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled else { return }
            let spans = await Task.detached(priority: .userInitiated) {
                SyntaxColors.spans(text, language: language)
            }.value
            guard let self, !Task.isCancelled, version == edits, let layout = textView.layoutManager else { return }
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
            for (range, color) in spans where NSMaxRange(range) <= all.length {
                if let color { layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: range) }
                else { layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range) }
            }
        }
    }

    /// What Tab inserts: the file's own indentation (a tab, or 2 or 4 spaces).
    lazy var indentUnit: String = {
        var tabs = 0, two = 0, four = 0
        for line in textView.string.split(separator: "\n", omittingEmptySubsequences: true).prefix(2000) {
            if line.hasPrefix("\t") { tabs += 1 }
            else if line.hasPrefix("    ") { four += 1 }
            else if line.hasPrefix("  ") { two += 1 }
        }
        if tabs > two + four { return "\t" }
        return two > four ? "  " : "    "
    }()
}

/// The editor's text: keeps the indentation on Return, indents with the file's own unit,
/// saves on ⌘S.
final class CodeTextView: CoverableTextView {
    weak var editor: FileEditorView?

    @objc func saveFile(_ sender: Any?) { editor?.save() }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(saveFile(_:)) { return editor?.state.readOnly == false }
        return super.validateMenuItem(item)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { editor?.onFocus?() }
        return became
    }

    override func insertNewline(_ sender: Any?) {
        let text = string as NSString
        let caret = selectedRange().location
        let line = text.lineRange(for: NSRange(location: min(caret, text.length), length: 0))
        let head = text.substring(with: NSRange(location: line.location, length: caret - line.location))
        let indent = head.prefix { $0 == " " || $0 == "\t" }
        insertText("\n" + indent, replacementRange: selectedRange())
    }

    override func insertTab(_ sender: Any?) {
        insertText(editor?.indentUnit ?? "\t", replacementRange: selectedRange())
    }
}

/// Line numbers down the editor's left side, in the faint text color.
final class LineNumberRuler: NSRulerView {
    private weak var text: NSTextView?
    /// Where each line starts, for the first visible line's number.
    private var starts: [Int] = [0]

    init(textView: NSTextView) {
        text = textView
        super.init(scrollView: nil, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 40
    }

    required init(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func textDidChange() {
        guard let text else { return }
        // Its characters all at once: one by one out of the text view takes fifteen times as long, at every key.
        let string = text.string as NSString
        var units = [unichar](repeating: 0, count: string.length)
        string.getCharacters(&units, range: NSRange(location: 0, length: units.count))
        var out = [0]
        for (i, unit) in units.enumerated() where unit == 10 { out.append(i + 1) }
        starts = out
        (text as? CodeTextView)?.editor?.state.lines = out.count
        let digits = max(3, String(out.count).count)
        let width = CGFloat(digits) * ((text.font?.maximumAdvancement.width) ?? 7) * 0.85 + 16
        if abs(width - ruleThickness) > 0.5 { ruleThickness = width }
        needsDisplay = true
    }

    private func line(at location: Int) -> Int {
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= location { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        Theme.terminal.setFill()
        bounds.fill()
        guard let text, let layout = text.layoutManager, let container = text.textContainer else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: max(9, (text.font?.pointSize ?? 13) - 2), weight: .regular)
        let caretLine = line(at: text.selectedRange().location)
        let visible = text.visibleRect
        let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let chars = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let string = text.string as NSString
        var n = line(at: chars.location)
        var index = starts[n]
        let inset = text.textContainerInset.height
        func draw(_ number: Int, top: CGFloat, height: CGFloat) {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: number - 1 == caretLine ? Theme.textMuted : Theme.textFaint]
            let label = NSAttributedString(string: "\(number)", attributes: attrs)
            let size = label.size()
            let y = convert(NSPoint(x: 0, y: top + inset), from: text).y + (height - size.height) / 2
            label.draw(at: NSPoint(x: ruleThickness - size.width - 8, y: y))
        }
        while index <= NSMaxRange(chars), index < string.length {
            let glyph = layout.glyphIndexForCharacter(at: index)
            let frag = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil, withoutAdditionalLayout: true)
            draw(n + 1, top: frag.minY, height: frag.height)
            index = NSMaxRange(string.lineRange(for: NSRange(location: index, length: 0)))
            n += 1
        }
        // The empty last line after a final newline.
        if index >= string.length, string.length == 0 || string.hasSuffix("\n") {
            let extra = layout.extraLineFragmentRect
            if extra.height > 0 { draw(n + 1, top: extra.minY, height: extra.height) }
        }
    }
}

/// The strip above a file: its name and folder, unsaved changes, what happened on disk,
/// Save and Reveal.
struct FileEditorBar: View {
    let state: FileEditorState
    weak var editor: FileEditorView?

    var body: some View {
        HStack(spacing: 8) {
            if state.dirty {
                Circle().fill(Color(Theme.amber)).frame(width: 7, height: 7).help("Unsaved changes")
            }
            // The name and folder are in the pane's header.
            Text(kind + (state.problem == nil ? ", \(state.lines) line\(state.lines == 1 ? "" : "s")" : ""))
                .font(Theme.ui(12))
                .foregroundStyle(Color(Theme.textFaint))
                .lineLimit(1)
            if state.readOnly, state.problem == nil {
                Text("Can’t be changed").font(Theme.ui(12)).foregroundStyle(Color(Theme.textFaint))
            }
            Spacer(minLength: 6)
            if let problem = state.problem {
                Text(problem).font(Theme.ui(12)).foregroundStyle(Color(Theme.amber)).lineLimit(1)
            } else if state.changedOnDisk {
                Text("Changed on disk").font(Theme.ui(12)).foregroundStyle(Color(Theme.amber))
                Button("Reload") { editor?.load(keepPlace: true) }.buttonStyle(.look(.plain, height: 24))
                    .help("Load the file as it is on disk; your unsaved edits are lost")
            }
            if state.dirty {
                Button("Save") { editor?.save() }.buttonStyle(.look(.plain, height: 24))
            }
            LookIcon("arrow.up.forward.app", "Open in its app", size: 13, box: 24) {
                OtherApp.open(URL(fileURLWithPath: state.path))
            }
            LookIcon("folder", "Show in Finder", size: 13, box: 24) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: state.path)])
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(Theme.terminal))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(Theme.hairline)).frame(height: 1) }
    }

    private var kind: String {
        let ext = (state.path as NSString).pathExtension
        return ext.isEmpty ? "Plain text" : ext.uppercased()
    }
}
