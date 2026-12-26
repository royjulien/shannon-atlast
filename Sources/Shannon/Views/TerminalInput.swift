import AppKit
import SwiftUI

/// Chat's message field. It keeps the Mac's own cursor, which carries dictation's microphone and its
/// language menu (drawing a cursor of our own took both away). ⏎ submits, ⌥⏎ or ⇧⏎ adds a line, esc calls `onEscape`. Grows to `maxLines`, then scrolls.
struct TerminalInput: NSViewRepresentable {
    @Binding var text: String
    var font: NSFont
    var maxLines = 8
    /// Bump to put the keyboard here.
    var focusRequest = 0
    var onSubmit: () -> Void
    var onEscape: () -> Void
    /// Keys for the completion list and the suggestion; return true to take the key.
    var onKey: (InputKey) -> Bool = { _ in false }
    /// While set, keys go to this view instead (Claude's terminal, for a dialog Chat shows).
    var keyTarget: NSView?
    /// Files dropped on the field attach to the message instead of typing their path.
    var onDropFiles: ([URL]) -> Void = { _ in }
    /// The field got the keyboard, or lost it.
    var onFocusChange: (Bool) -> Void = { _ in }
    /// Set while the field holds text not yet settled (dictation as you speak): it isn't in `text` until
    /// it settles, but the field isn't empty, so a placeholder mustn't show over it.
    var composing: Binding<Bool> = .constant(false)
    /// What was deleted from the field: ⌘Z brings it back once the field is empty.
    var cleared: String?

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = CaretFollowingScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        let view = BlockCursorTextView()
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.font = font
        view.textColor = Theme.text
        view.typingAttributes = [.font: font, .foregroundColor: Theme.text]
        view.onComposing = context.coordinator.composingChanged
        view.string = text
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? BlockCursorTextView else { return }
        context.coordinator.parent = self
        // Here alone: SwiftUI updates a view as soon as it's made.
        view.onSubmit = onSubmit
        view.onEscape = onEscape
        view.onKey = onKey
        view.keyTarget = keyTarget
        view.onDropFiles = onDropFiles
        view.onFocusChange = onFocusChange
        view.cleared = cleared
        view.insertionPointColor = Theme.accent
        if view.font != font {
            view.font = font
            view.typingAttributes = [.font: font, .foregroundColor: Theme.text]
        }
        // Never while dictation (or an input method) holds text not yet settled: setting the string would
        // throw away what you're saying.
        if !view.hasMarkedText(), view.string != text {
            view.string = text
            // Its steps back were about the text that was there.
            if let storage = view.textStorage { view.undoManager?.removeAllActions(withTarget: storage) }
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0)) // after a completion
        }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
    }

    /// As tall as its text, from one line up to `maxLines`. Measured on a copy of the text:
    /// sizing the field's own text container to each width SwiftUI tries (an unlimited one
    /// among them) could leave it that wide when SwiftUI then reused a cached size, and a
    /// long message drew as one line and the field shrank to one line while you typed.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        guard let view = scroll.documentView as? NSTextView, let storage = view.textStorage else { return nil }
        let width = proposal.width ?? 400
        // An unlimited width is answered as such (the field stretches), and measured at its own.
        let current = scroll.contentSize.width > 0 ? scroll.contentSize.width : 400
        let measured = width.isFinite && width > 0 ? width : current
        let line = context.coordinator.measurer.line(for: font)
        let used = max(line, context.coordinator.measurer.height(of: storage, width: measured))
        return CGSize(width: width, height: min(used, line * CGFloat(maxLines)).rounded(.up))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TerminalInput
        var focusRequest = -1
        let measurer = TextMeasurer()
        init(_ parent: TerminalInput) { self.parent = parent }

        func composingChanged(_ on: Bool) {
            if parent.composing.wrappedValue != on { parent.composing.wrappedValue = on }
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }
    }
}

/// Keeps the caret in view when the field changes size: narrower, its lines rewrap and
/// the caret could end up below what the field shows.
final class CaretFollowingScrollView: NSScrollView {
    private var lastSize = NSSize.zero

    override func tile() {
        super.tile()
        guard contentSize != lastSize else { return }
        lastSize = contentSize
        DispatchQueue.main.async { [weak self] in
            guard let view = self?.documentView as? NSTextView else { return }
            view.scrollRangeToVisible(view.selectedRange())
        }
    }
}

/// Lays out a copy of a text at a given width, away from the view that shows it.
final class TextMeasurer {
    // TextKit 2, as the field itself lays out: TextKit 1 makes some lines a fraction shorter, and a field
    // shorter than its text scrolls by that fraction, which also keeps macOS from showing dictation's
    // microphone and language menu at the cursor (it hides them while the cursor is scrolled out of view).
    private let content = NSTextContentStorage()
    private let layout = NSTextLayoutManager()
    private let container = NSTextContainer()
    private var font: NSFont?
    private var lineHeight: CGFloat = 0

    init() {
        container.lineFragmentPadding = 0
        layout.textContainer = container
        content.addTextLayoutManager(layout)
    }

    /// Heights already measured for this text, by width: SwiftUI asks the same widths again
    /// and again, and a long text takes a while to lay out.
    private var heights: [CGFloat: CGFloat] = [:]
    private var text = NSAttributedString()

    func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
        if !self.text.isEqual(to: text) { self.text = NSAttributedString(attributedString: text); heights = [:] }
        if let known = heights[width] { return known }
        let height = measure(text, width: width)
        if heights.count > 32 { heights = [:] }
        heights[width] = height
        return height
    }

    /// One line in this font, as the field lays it out.
    func line(for font: NSFont) -> CGFloat {
        if font != self.font {
            self.font = font
            lineHeight = measure(NSAttributedString(string: "X", attributes: [.font: font]), width: 1000)
        }
        return lineHeight
    }

    private func measure(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
        content.textStorage?.setAttributedString(text)
        container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: layout.documentRange)
        return layout.usageBoundsForTextContainer.height
    }
}

enum InputKey { case up, down, tab, right, enter, escape }

/// The field's text view: Chat's keys, dropped and pasted files, and text still being dictated.
final class BlockCursorTextView: CoverableTextView {
    var onSubmit: (() -> Void)?
    var onEscape: (() -> Void)?
    var onKey: ((InputKey) -> Bool)?
    weak var keyTarget: NSView?
    var onDropFiles: (([URL]) -> Void)?
    var onFocusChange: ((Bool) -> Void)?
    /// Text not yet settled (dictation as you speak, a Japanese or Chinese word being typed) came or went.
    var onComposing: ((Bool) -> Void)?

    /// Never a fraction taller than the field around it: TextKit lays an empty line out up to a point taller
    /// than the field is sized for, and a field taller than its window scrolls by that sliver. macOS then
    /// takes the cursor for scrolled out of view and hides dictation's microphone and language menu.
    override func setFrameSize(_ newSize: NSSize) {
        var size = newSize
        if let clip = superview as? NSClipView, size.height > clip.bounds.height, size.height - clip.bounds.height < 1.5 {
            size.height = clip.bounds.height
        }
        super.setFrameSize(size)
        if let clip = superview as? NSClipView, size.height <= clip.bounds.height, clip.bounds.origin != .zero {
            clip.scroll(to: .zero)
            enclosingScrollView?.reflectScrolledClipView(clip)
        }
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onComposing?(hasMarkedText())
    }

    override func unmarkText() {
        super.unmarkText()
        onComposing?(hasMarkedText())
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        onComposing?(hasMarkedText())
    }

    var cleared: String?

    /// ⌘Z. The Mac's own takes back the last step, and only while the field stays: this brings back the whole text,
    /// also after another chat, or a restart.
    @objc func undo(_ sender: Any?) {
        guard string.isEmpty, let cleared else { undoManager?.undo(); return }
        super.insertText(cleared, replacementRange: NSRange(location: 0, length: 0))
    }

    @objc func redo(_ sender: Any?) { undoManager?.redo() }

    private func mayUndo(_ action: Selector?) -> Bool? {
        switch action {
        case #selector(undo(_:)): (string.isEmpty && cleared != nil) || undoManager?.canUndo == true
        case #selector(redo(_:)): undoManager?.canRedo == true
        default: nil
        }
    }

    // Told a beat later: the keyboard can move while SwiftUI is updating its views.
    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        DispatchQueue.main.async { [weak self] in self?.onFocusChange?(true) }
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        DispatchQueue.main.async { [weak self] in self?.onFocusChange?(false) }
        return true
    }

    // NSTextView types a dropped file's path; Chat attaches it instead.
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        super.acceptableDragTypes + DroppedFiles.pasteboardTypes
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        DroppedFiles.canRead(sender.draggingPasteboard) ? .copy : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        DroppedFiles.canRead(sender.draggingPasteboard) ? .copy : super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let onDropFiles, DroppedFiles.canRead(sender.draggingPasteboard) else {
            return super.performDragOperation(sender)
        }
        DroppedFiles.read(sender.draggingPasteboard, done: onDropFiles)
        return true
    }

    /// A copied picture (a screenshot, "Copy Image") or Finder file, which ⌘V attaches. Copied
    /// text that also carries a picture of itself (spreadsheet cells) stays text.
    private var pastesFiles: Bool {
        let pasteboard = NSPasteboard.general
        guard onDropFiles != nil, isEditable, DroppedFiles.canRead(pasteboard) else { return false }
        return pasteboard.availableType(from: [.fileURL]) != nil || pasteboard.availableType(from: [.string]) == nil
    }

    override func paste(_ sender: Any?) {
        // A dialog that takes your keys takes this too (a sign-in code).
        if let target = keyTarget as? ShannonTerminalView, NSPasteboard.general.string(forType: .string) != nil {
            return target.paste(sender ?? self)
        }
        guard pastesFiles, let onDropFiles else { super.paste(sender); return }
        DroppedFiles.read(.general, done: onDropFiles)
    }

    // A plain-text view turns Paste off when there's only a picture to paste.
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        mayUndo(item.action) ?? (item.action == #selector(paste(_:)) && pastesFiles ? true : super.validateMenuItem(item))
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        mayUndo(item.action) ?? (item.action == #selector(paste(_:)) && pastesFiles ? true : super.validateUserInterfaceItem(item))
    }

    override func keyDown(with event: NSEvent) {
        if let target = keyTarget as? ShannonTerminalView, !event.modifierFlags.contains(.command) {
            target.sendKey(event)
            return
        }
        let mods = event.modifierFlags.intersection([.shift, .option, .command, .control])
        let keys: [UInt16: InputKey] = [126: .up, 125: .down, 48: .tab, 124: .right, 36: .enter, 76: .enter, 53: .escape]
        if mods.isEmpty, !hasMarkedText(), let key = keys[event.keyCode],
           key != .right || selectedRange().location == (string as NSString).length,
           onKey?(key) == true { return }
        switch event.keyCode {
        case 36, 76: // Return, Enter
            if mods.contains(.option) || mods.contains(.shift) {
                insertNewlineIgnoringFieldEditor(nil)
            } else if !hasMarkedText() {
                onSubmit?()
            } else {
                super.keyDown(with: event)
            }
        case 53: // Esc
            onEscape?()
        default:
            super.keyDown(with: event)
        }
    }
}
