import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// What changed, line by line, beside the chat: opened from the right panel's files, which stay there to go from
/// one to the next.
struct ReviewPage: View {
    let windowID: UUID
    let model: AppModel
    let review: Reviewing
    let radius: CGFloat
    @State private var page: DiffPage?
    @State private var width: CGFloat = 600

    var body: some View {
        let font = model.editorFont
        let contents = review.contents(size: font.pointSize)
        VStack(spacing: 0) {
            header
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            ZStack {
                if let page {
                    if page.files.isEmpty { empty } else {
                        DiffText(page: page, review: review, font: font, close: close)
                    }
                } else { ProgressView().controlSize(.small) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(Theme.terminal))
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: contents) { await load(font) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Changes")
    }

    private func close() { withAnimation(.snappy(duration: 0.2)) { model.closeReview(in: windowID) } }

    private var header: some View {
        let path = review.whole ?? review.current ?? page?.files.first ?? ""
        let name = (path as NSString).lastPathComponent, folder = (path as NSString).deletingLastPathComponent
        let files = review.files
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name.isEmpty ? "Changes" : name).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle)
                Text(place(folder, path: path, files: files)).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1).truncationMode(.head)
            }
            .help(path)
            Spacer(minLength: 8)
            if review.source == .here, files.contains(path), review.file(path)?.binary != true, review.file(path)?.kind != .deleted {
                LookSwitch([.init(false, "Changes", help: "Only what changed, every file"), .init(true, "Whole file", help: "This file from top to bottom, its changes marked")],
                           on: review.whole != nil, height: 30) { review.show(path, whole: $0) }
            }
            if files.count > 1, review.whole == nil || files.contains(path) {
                HStack(spacing: 0) {
                    LookIcon("chevron.up", "File before", size: 12) { review.step(-1) }
                    LookIcon("chevron.down", "Next file", size: 12) { review.step(1) }
                }
            }
            if review.source == .here, !path.isEmpty {
                Menu { FileActions(path: path, root: review.desk.root, windowID: windowID, model: model) } label: { LookIconLabel(symbol: "ellipsis", size: 13) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More for this file").accessibilityLabel("More for this file")
            }
            LookIcon("xmark", "Close the changes", keys: "Esc", size: 12, action: close)
        }
        .padding(.leading, 14).padding(.trailing, 8)
        .frame(height: 48)
        .background(.look(Look.card))
    }

    private func place(_ folder: String, path: String, files: [String]) -> String {
        var parts: [String] = []
        if case .pull(let pr) = review.source { parts.append("#\(pr.number)") }
        if let at = files.firstIndex(of: path), files.count > 1 { parts.append("\(at + 1) of \(files.count)") }
        parts.append(folder.isEmpty ? (review.desk.root as NSString).lastPathComponent : folder)
        return parts.joined(separator: " · ")
    }

    private var empty: some View {
        PanelEmpty(symbol: "checkmark.circle", title: "No changes", text: failure ?? "Everything here is as it is on \(review.desk.local?.base ?? "main").")
    }
    private var failure: String? {
        guard case .pull(let pr) = review.source, case .failed(let why) = review.desk.pulled[ProjectDesk.key(pr)] else { return nil }
        return why
    }

    private func load(_ font: NSFont) async {
        let opened = review.opened, whole = review.whole, font = Lent(font)
        var made: DiffPage
        switch review.source {
        case .here:
            guard let local = review.desk.local else { return }
            let changes = review.desk.changes, files = changes.new + changes.committed, root = review.desk.root
            made = await Task.detached(priority: .userInitiated) {
                DiffPage.make(Reviewing.diffs(files, whole: whole, opened: opened, from: local.from, root: root), font: font.value, headers: whole == nil, root: root)
            }.value
        case .pull(let pr):
            guard let pulled = review.desk.pulled[ProjectDesk.key(pr)], pulled != .reading else { return }
            let files: [FileDiff] = if case .files(let files) = pulled { files } else { [] }
            made = await Task.detached(priority: .userInitiated) {
                DiffPage.make(Reviewing.diffs(files, opened: opened), font: font.value, headers: true, root: nil)
            }.value
        }
        guard !Task.isCancelled else { return }
        made.source = review.source
        made.whole = whole
        page = made
    }
}

/// A font for the text made off the main thread: it's only read there.
private struct Lent: @unchecked Sendable {
    let value: NSFont
    init(_ value: NSFont) { self.value = value }
}

/// What a file's menu offers, in the panel and above its text.
struct FileActions: View {
    let path: String
    let root: String
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let full = root + "/" + path
        if FileManager.default.fileExists(atPath: full) {
            if AppModel.editable(full) { Button("Edit Beside the Chat") { act(.edit) } }
            Button("Open in Its App") { OtherApp.open(URL(fileURLWithPath: full)) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: full)]) }
            Divider()
        }
        Button("Copy Path") { copy(path) }
        Button("Copy Full Path") { copy(full) }
    }

    private func act(_ how: AppModel.FileOpening) {
        guard let pane = model.window(windowID)?.activeTab?.focusedPaneID else { return }
        model.closeReview(in: windowID)
        model.showChat(in: windowID)
        model.openFile(root + "/" + path, from: pane, as: how)
    }
    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// The page's text: one text view for all of it, so it scrolls, selects, copies and finds (⌘F) as any text does.
/// What you copy is the code alone; the numbers and signs are drawn beside it.
private struct DiffText: NSViewRepresentable {
    let page: DiffPage
    let review: Reviewing
    let font: NSFont
    let close: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(review) }

    func makeNSView(context: Context) -> NSScrollView {
        let text = DiffTextView(usingTextLayoutManager: false)
        text.isEditable = false
        text.isSelectable = true
        text.isRichText = true
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.drawsBackground = true
        text.backgroundColor = Theme.terminal
        text.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor]
        text.linkTextAttributes = [.foregroundColor: Look.done, .cursor: NSCursor.pointingHand]
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainer?.lineFragmentPadding = 0
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.layoutManager?.allowsNonContiguousLayout = true
        text.delegate = context.coordinator
        text.setAccessibilityLabel("Changed lines")
        let scroll = DiffScrollView()
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.terminal
        scroll.borderType = .noBorder
        scroll.contentView.postsBoundsChangedNotifications = true
        context.coordinator.watch(scroll, text)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? DiffTextView else { return }
        text.onEscape = close
        let coordinator = context.coordinator
        coordinator.review = review
        if coordinator.shown?.text !== page.text { coordinator.show(page, font: font) }
        coordinator.goIfAsked()
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) { NotificationCenter.default.removeObserver(coordinator) }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var review: Reviewing
        private(set) var shown: DiffPage?
        private weak var text: DiffTextView?
        private weak var scroll: NSScrollView?
        /// Going to a file, or wrapping the lines anew: what passes by on the way isn't where you are.
        private var going = false
        /// The line at the top, to keep there when the page gets wider or narrower.
        private var top: (row: Int, offset: CGFloat)? { didSet { remember() } }
        private var width: CGFloat = 0
        private var settling: Task<Void, Never>?

        init(_ review: Reviewing) { self.review = review }

        func watch(_ scroll: NSScrollView, _ text: DiffTextView) {
            self.scroll = scroll
            self.text = text
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
            scroll.contentView.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(sized), name: NSView.frameDidChangeNotification, object: scroll.contentView)
        }

        /// The same line stays where it was when the files change under it.
        func show(_ page: DiffPage, font: NSFont) {
            guard let text, let scroll else { return }
            let place = review.place.flatMap { $0.source == page.source && $0.whole == page.whole ? $0 : nil }
            shown = page
            going = true
            text.show(page, font: font)
            if let place, let f = page.files.firstIndex(of: place.file) {
                let row = place.row
                let end = f + 1 < page.firstRows.count ? page.firstRows[f + 1] : page.rows.count
                let same = page.rows[page.firstRows[f]..<end].firstIndex { $0.kind == row.kind && $0.number >= row.number } ?? page.firstRows[f]
                text.scroll(toRow: same, offset: place.offset, in: scroll)
                top = (same, place.offset)
            } else {
                scroll.contentView.scroll(to: .zero)
                scroll.reflectScrolledClipView(scroll.contentView)
                top = nil
            }
            going = settling != nil
        }

        /// To the file picked in the panel, once its page is here and has a size to scroll in.
        func goIfAsked() {
            guard let target = review.target, target.id != review.arrived, let shown, shown.source == review.source, shown.whole == review.whole,
                  let text, let scroll, scroll.contentView.bounds.height > 40, let file = shown.files.firstIndex(of: target.path) else { return }
            review.arrived = target.id
            going = true
            let row = shown.firstRows[file]
            text.scroll(toRow: row, offset: 0, in: scroll)
            top = (row, 0)
            // The keyboard goes with it: arrows scroll, ⌘F finds, Esc closes.
            DispatchQueue.main.async { [weak self, weak text] in
                guard let self, let text else { return }
                going = settling != nil
                if review.current != target.path { review.current = target.path }
                // Near the end it can't come to the top: it's pointed out where it is.
                if !going, shown.files.count > 1, text.firstVisibleRow()?.row != row { text.pointOut(row) }
                text.window?.makeFirstResponder(text)
            }
        }

        /// Another width wraps the lines anew: once it stays, what was at the top goes back there.
        @objc private func sized() {
            goIfAsked()
            guard let scroll, scroll.contentView.bounds.width != width else { return }
            width = scroll.contentView.bounds.width
            going = true
            settling?.cancel()
            settling = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled, let self else { return }
                settling = nil
                if let top, let text, let scroll = self.scroll { text.scroll(toRow: top.row, offset: top.offset, in: scroll) }
                going = false
            }
        }

        @objc private func moved() {
            guard !going, let shown, let at = text?.firstVisibleRow() else { return }
            // Still where the picked file was put, which may be lower on the page than its top.
            if let top, top.row == at.row, abs(top.offset - at.offset) < 1 { return }
            if let scroll, review.arrived == review.target?.id, let top, top.offset == 0, shown.firstRows.contains(top.row),
               at.row < top.row, isAtEnd(scroll) { return }
            top = at
            guard shown.files.count > 1 else { return }
            let file = shown.files[shown.rows[at.row].file]
            if review.current != file { review.current = file }
        }
        private func remember() {
            guard let shown, let top, shown.rows.indices.contains(top.row) else { return }
            let row = shown.rows[top.row]
            review.place = .init(source: shown.source, whole: shown.whole, file: shown.files[row.file], row: row, offset: top.offset)
        }
        private func isAtEnd(_ scroll: NSScrollView) -> Bool { scroll.contentView.bounds.maxY >= (scroll.documentView?.frame.height ?? 0) - 1 }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let link = link as? String, link.hasPrefix(DiffPage.showLong) else { return false }
            review.opened.insert(link.dropFirst(DiffPage.showLong.count).removingPercentEncoding ?? "")
            return true
        }
    }
}

/// Done with finding, the keyboard is on the page again, not in the chat.
private final class DiffScrollView: NSScrollView {
    override var isFindBarVisible: Bool {
        didSet {
            guard oldValue, !isFindBarVisible else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let page = documentView else { return }
                window?.makeFirstResponder(page)
            }
        }
    }
}

/// Draws each line's color, number and sign.
final class DiffTextView: NSTextView {
    static let identifier = "shannon.review"
    var onEscape: (() -> Void)?
    private var page = DiffPage()
    private var gutter: CGFloat = 56
    private var codeFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private var numbers = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)

    func show(_ page: DiffPage, font: NSFont) {
        self.page = page
        codeFont = font
        identifier = NSUserInterfaceItemIdentifier(Self.identifier)
        numbers = .monospacedDigitSystemFont(ofSize: max(9, font.pointSize - 2), weight: .regular)
        let digit = ("0" as NSString).size(withAttributes: [.font: numbers]).width
        gutter = ceil(digit * CGFloat(page.digits)) + 36
        // The same room is left on both sides of the text; its place is moved into the left one's.
        textContainerInset = NSSize(width: (gutter + 12) / 2, height: 0)
        textStorage?.setAttributedString(page.text)
        needsDisplay = true
    }

    override var textContainerOrigin: NSPoint { NSPoint(x: gutter, y: 0) }
    /// A page shorter than its window would settle a few points above the top.
    override func setFrameOrigin(_ origin: NSPoint) { super.setFrameOrigin(.zero) }

    override func cancelOperation(_ sender: Any?) { onEscape?() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onEscape?() } else { super.keyDown(with: event) }
    }

    private func row(at location: Int) -> Int? {
        guard !page.rows.isEmpty else { return nil }
        var low = 0, high = page.rows.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if page.rows[middle].start <= location { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// The line at the top of what's on screen, and how far it's scrolled past.
    func firstVisibleRow() -> (row: Int, offset: CGFloat)? {
        guard let layoutManager, let textContainer, page.text.length > 0 else { return nil }
        let y = visibleRect.minY
        let glyph = layoutManager.glyphIndex(for: NSPoint(x: 1, y: y + 1), in: textContainer)
        let location = layoutManager.characterIndexForGlyph(at: glyph)
        guard let row = row(at: location) else { return nil }
        let start = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: page.rows[row].start), effectiveRange: nil).minY
        return (row, y - start)
    }

    func scroll(toRow row: Int, offset: CGFloat, in scroll: NSScrollView) {
        guard page.rows.indices.contains(row), let layoutManager, let textContainer else { return }
        // Lines above aren't laid out until they're needed: their place is only known once they are.
        layoutManager.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(page.text.length, page.rows[row].start + 1)))
        let y = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: page.rows[row].start), effectiveRange: nil).minY + offset
        // Room for the last file to come to the top, as far as there's text for it.
        layoutManager.ensureLayout(forBoundingRect: NSRect(x: 0, y: y, width: textContainer.size.width, height: scroll.contentView.bounds.height), in: textContainer)
        sizeToFit()
        if frame.origin != .zero { setFrameOrigin(.zero) }
        let most = max(0, frame.height - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(max(0, y), most)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    func pointOut(_ row: Int) {
        guard page.rows.indices.contains(row) else { return }
        let line = (string as NSString).lineRange(for: NSRange(location: page.rows[row].start, length: 0))
        showFindIndicator(for: NSRange(location: line.location, length: max(0, line.length - 1)))
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager, let textContainer, page.text.length > 0 else { return }
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { [self] line, _, _, range, _ in
            let location = layoutManager.characterIndexForGlyph(at: range.location)
            guard let at = row(at: location) else { return }
            let row = page.rows[at], first = row.start == location
            let full = NSRect(x: 0, y: line.minY, width: bounds.width, height: line.height)
            switch row.kind {
            case .added: DiffColors.addedRow.setFill(); full.fill()
            case .removed: DiffColors.removedRow.setFill(); full.fill()
            case .header: Look.raised.setFill(); full.fill()
            case .gap: Look.line.setFill(); full.fill()
            case .context, .note, .space: break
            }
            guard first else { return }
            switch row.kind {
            case .added, .removed, .context:
                let number = NSAttributedString(string: String(row.number), attributes: [.font: numbers, .foregroundColor: Look.faint])
                // On the code's own baseline.
                let base = line.maxY + codeFont.descender
                number.draw(at: NSPoint(x: gutter - 24 - number.size().width, y: base - numbers.ascender))
                guard row.kind != .context else { return }
                let font = NSFont.monospacedSystemFont(ofSize: numbers.pointSize + 1, weight: .semibold)
                let sign = NSAttributedString(string: row.kind == .added ? "+" : "−", attributes: [
                    .font: font, .foregroundColor: row.kind == .added ? DiffColors.added : DiffColors.removed])
                sign.draw(at: NSPoint(x: gutter - 16, y: base - font.ascender))
            default: break
            }
        }
    }
}
