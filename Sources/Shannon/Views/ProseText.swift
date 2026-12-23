import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// A run of Claude's Markdown (headings, paragraphs, lists, quotes, rules) as one native
/// text view, so a selection can run across lines, list items and paragraphs. SwiftUI's
/// selectable `Text` stops at its own edge, and those were one `Text` each.
struct ProseText: NSViewRepresentable {
    let blocks: [MarkdownBlock]
    var scale = ReaderZoom.shared.scale
    /// A folder's file listing being ready makes links of the file names it finds.
    @ObservedObject private var files = FileFinder.shared

    func makeNSView(context: Context) -> ProseTextView {
        // TextKit 1, for the line rects ProseTextView draws quote bars and rules from.
        let view = ProseTextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        // Links are the text's own color, underlined; what runs or edits something isn't underlined.
        view.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        view.delegate = context.coordinator
        view.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor] // keeps the text's colors
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Clicks on file links open the file (`AppModel.opening(for:)`; ⌘-click: outside Shannon), "edit"
    /// next to one that opens elsewhere opens it in the editor below Claude; web links open in Shannon
    /// (`WebBrowser`). Right-click a file link for the other ways.
    final class Coordinator: NSObject, NSTextViewDelegate {
        var openFile: ((String) -> Void)?
        var openOutside: ((String) -> Void)?
        var fileAction: ((String, AppModel.FileOpening) -> Void)?
        var run: ((String, Bool) -> Void)?
        let measurer = TextMeasurer()

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            if let url = link as? URL, url.scheme == ProseText.runScheme {
                let command = String(url.absoluteString.dropFirst(ProseText.runScheme.count + 1)).removingPercentEncoding ?? ""
                run?(command, false)
                return true
            }
            if let url = link as? URL, url.scheme == ProseText.editScheme {
                fileAction?(String(url.absoluteString.dropFirst(ProseText.editScheme.count + 1)).removingPercentEncoding ?? "", .edit)
                return true
            }
            if let url = link as? URL, WebBrowser.isWeb(url) {
                WebBrowser.open(url)
                return true
            }
            guard let url = link as? URL, url.scheme == ProseText.fileScheme else { return false }
            let reference = String(url.absoluteString.dropFirst(ProseText.fileScheme.count + 1)).removingPercentEncoding ?? ""
            openFile?(reference)
            return true
        }
    }

    static let fileScheme = "shannon-file"
    static let runScheme = "shannon-run"
    static let editScheme = "shannon-edit"

    /// The file a link at `index` names, if it's a file link.
    static func fileReference(_ link: Any?) -> String? {
        guard let url = link as? URL, url.scheme == fileScheme else { return nil }
        return String(url.absoluteString.dropFirst(fileScheme.count + 1)).removingPercentEncoding
    }

    func updateNSView(_ view: ProseTextView, context: Context) {
        let actions = context.environment.readerActions
        context.coordinator.openFile = actions.openFile
        context.coordinator.openOutside = actions.openOutside
        context.coordinator.fileAction = actions.fileAction
        view.fileAction = actions.fileAction
        context.coordinator.run = actions.run
        let folder = actions.openFile == nil ? nil : actions.folder
        let canRun = actions.run != nil
        guard view.shown != blocks || view.shownScale != scale || view.shownFolder != folder || view.shownCanRun != canRun
                || view.shownFiles != files.version else { return }
        let selection = view.selectedRanges
        view.textStorage?.setAttributedString(Self.text(blocks, scale: scale, folder: folder, canRun: canRun))
        // Text arriving while you select keeps your selection.
        if let length = view.textStorage?.length,
           selection.allSatisfy({ NSMaxRange($0.rangeValue) <= length }) {
            view.selectedRanges = selection
        }
        view.shown = blocks
        view.shownScale = scale
        view.shownFolder = folder
        view.shownCanRun = canRun
        view.shownFiles = files.version
    }

    /// Measured on a copy of the text: sizing the view's own text container to each width
    /// SwiftUI tried made the view lay its text out again, which asked SwiftUI to measure it
    /// again, at another width, without end (Shannon froze after a resize).
    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: ProseTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0, let storage = view.textStorage else { return nil }
        return CGSize(width: width, height: ceil(context.coordinator.measurer.height(of: storage, width: width)))
    }

    // MARK: Building the text

    /// Space between blocks, here and between text views (MarkdownView).
    static let blockSpacing: CGFloat = 12

    /// `folder`: Claude's, for file paths in code spans and links, which become links that
    /// open the file (nil: no file links).
    @MainActor static func text(_ blocks: [MarkdownBlock], scale: CGFloat, folder: String? = nil, canRun: Bool = false) -> NSAttributedString {
        let out = NSMutableAttributedString()
        // The system font, as Atlast; code spans stay monospaced (inline).
        func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
            .systemFont(ofSize: size * scale, weight: weight)
        }
        func paragraph(_ edit: (NSMutableParagraphStyle) -> Void) -> NSMutableParagraphStyle {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = ReaderStyle.lineSpacing * scale
            style.paragraphSpacing = blockSpacing * scale
            edit(style)
            return style
        }
        func append(_ text: NSAttributedString, _ style: NSParagraphStyle) {
            let line = NSMutableAttributedString(attributedString: text)
            line.append(NSAttributedString(string: "\n"))
            line.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.length))
            out.append(line)
        }
        let body = font(14)

        for block in blocks {
            switch block {
            case .heading(let level, let text):
                let size: CGFloat = level == 1 ? 18 : level == 2 ? 16 : 14
                append(inline(text, font: font(size, .semibold), scale: scale, folder: folder, canRun: canRun), paragraph { $0.paragraphSpacingBefore = 4 })
            case .paragraph(let text):
                append(inline(text, font: body, scale: scale, folder: folder, canRun: canRun), paragraph { _ in })
            case .list(let items):
                // Markers right-aligned in a column as wide as the widest, text after it,
                // wrapped lines lined up with the text.
                let markerFont = font(14)
                let column = max(9 * scale, items.map { ($0.marker as NSString).size(withAttributes: [.font: markerFont]).width }.max() ?? 0)
                for (i, item) in items.enumerated() {
                    let lead = CGFloat(item.indent) * 18
                    let line = NSMutableAttributedString(string: "\t" + item.marker + "\t",
                                                         attributes: [.font: markerFont, .foregroundColor: item.marker.first?.isNumber == true ? Look.muted : Look.faint])
                    line.append(inline(item.text, font: body, scale: scale, folder: folder, canRun: canRun))
                    append(line, paragraph {
                        $0.tabStops = [NSTextTab(textAlignment: .right, location: lead + column),
                                       NSTextTab(textAlignment: .left, location: lead + column + 8 * scale)]
                        $0.headIndent = lead + column + 8 * scale
                        $0.paragraphSpacing = (i == items.count - 1 ? blockSpacing : 5) * scale
                    })
                }
            case .quote(let text):
                let italic = NSFontManager.shared.convert(body, toHaveTrait: .italicFontMask)
                let line = NSMutableAttributedString(attributedString: inline(text, font: italic, scale: scale, folder: folder, canRun: canRun))
                line.addAttribute(.proseMark, value: ProseMark.quote.rawValue, range: NSRange(location: 0, length: line.length))
                append(line, paragraph { $0.firstLineHeadIndent = 14; $0.headIndent = 14 })
            case .rule:
                append(NSAttributedString(string: " ", attributes: [.font: font(6), .proseMark: ProseMark.rule.rawValue]), paragraph { _ in })
            case .code, .table:
                break // drawn as their own views
            }
        }
        if out.length > 0 { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) } // last newline
        return out
    }

    /// Bold, italics, code spans (monospaced) and links (underlined), from inline Markdown.
    /// `canRun`: a code span that's a command (`bash scripts/x.sh`) gets "▶ Run" after it,
    /// which runs it in a terminal below Claude, as a code block's Run button does.
    @MainActor static func inline(_ text: String, font: NSFont, scale: CGFloat, folder: String? = nil, canRun: Bool = false) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.text]
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return NSAttributedString(string: text, attributes: base)
        }
        let out = NSMutableAttributedString()
        for run in parsed.runs {
            var attrs = base
            let intent = run.inlinePresentationIntent ?? []
            var runFont = font
            if intent.contains(.stronglyEmphasized) { runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .boldFontMask) }
            if intent.contains(.emphasized) { runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .italicFontMask) }
            if intent.contains(.code) {
                runFont = .monospacedSystemFont(ofSize: 13 * scale, weight: .regular)
            }
            if intent.contains(.strikethrough) { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            attrs[.font] = runFont
            let piece = String(parsed[run.range].characters)
            if let link = run.link {
                // A link to a file (relative, or file://) opens it below; others go to the browser.
                if link.scheme == nil || link.isFileURL,
                   let file = fileLink(link.isFileURL ? link.path : link.relativeString.removingPercentEncoding ?? link.relativeString, folder, spaces: true) {
                    attrs[.link] = file
                } else {
                    // "[usage](claude.ai/settings)" means the web page too.
                    attrs[.link] = link.scheme == nil ? WebAddress.url(whole: link.relativeString) ?? link : link
                }
            } else if intent.contains(.code), !piece.contains("://"), let file = fileLink(piece, folder) {
                attrs[.link] = file // `Sources/App.swift:12`
            }
            if attrs[.link] != nil { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            let drawn = NSMutableAttributedString(string: piece, attributes: attrs)
            // A web address written out, plain or as code (`http://127.0.0.1:8741/`), opens like any link.
            if attrs[.link] == nil {
                for found in WebAddress.find(in: piece) {
                    drawn.addAttributes([.link: found.url, .underlineStyle: NSUnderlineStyle.single.rawValue], range: found.range)
                }
            }
            out.append(drawn)
            // A file that opens elsewhere (a web page in the browser) but is text also gets "edit", to
            // change it in the editor below.
            if let file = attrs[.link] as? URL, file.scheme == fileScheme, let folder {
                let reference = String(file.absoluteString.dropFirst(fileScheme.count + 1))
                if let (path, _) = AppModel.resolveFile(reference.removingPercentEncoding ?? reference, in: folder),
                   AppModel.opening(for: path) == .browser, let url = URL(string: editScheme + ":" + reference) {
                    out.append(NSAttributedString(string: " ", attributes: base))
                    out.append(NSAttributedString(string: "✎ Edit", attributes: [
                        .font: NSFont.systemFont(ofSize: 12 * scale, weight: .medium),
                        .foregroundColor: Theme.textMuted, .link: url,
                        .toolTip: "Edit it below (the link opens it). Right-click a link for more.",
                    ]))
                }
            }
            if canRun, intent.contains(.code), run.link == nil, let command = ShellCommand.inlineRunnable(piece),
               let encoded = command.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
               let url = URL(string: runScheme + ":" + encoded) {
                out.append(NSAttributedString(string: " ", attributes: base))
                out.append(NSAttributedString(string: "▶ Run", attributes: [
                    .font: NSFont.systemFont(ofSize: 12 * scale, weight: .medium),
                    .foregroundColor: Theme.textMuted, .link: url,
                    .toolTip: "Run it in a terminal below the chat. Claude hears how it went",
                ]))
            }
        }
        return out
    }

    /// A link that opens `reference` below Claude, if it names a file in or under `folder`.
    private static func fileLink(_ reference: String, _ folder: String?, spaces: Bool = false) -> URL? {
        guard let folder, spaces || !reference.contains(" "), reference.count < 400,
              AppModel.resolveFile(reference, in: folder) != nil,
              let encoded = reference.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: fileScheme + ":" + encoded)
    }
}

enum ProseMark: Int { case quote, rule }

extension NSAttributedString.Key {
    /// Marks a quote (a bar on its left) or a rule (a line across), drawn by ProseTextView.
    static let proseMark = NSAttributedString.Key("ShannonProseMark")
}

final class ProseTextView: NSTextView {
    var fileAction: ((String, AppModel.FileOpening) -> Void)?
    var shown: [MarkdownBlock]?
    var shownScale: CGFloat = 0
    var shownFolder: String?
    var shownCanRun = false
    var shownFiles = -1

    /// A click on a link works even while Shannon is in the background, as buttons do.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        guard let event, let storage = textStorage, storage.length > 0 else { return false }
        let i = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        return i < storage.length && storage.attribute(.link, at: i, effectiveRange: nil) != nil
    }

    /// Its height comes from `sizeThatFits`; don't let AppKit grow it on its own.
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let storage = textStorage, let layout = layoutManager, let container = textContainer else { return }
        storage.enumerateAttribute(.proseMark, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let raw = value as? Int, let mark = ProseMark(rawValue: raw) else { return }
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var box = NSRect.null
            layout.enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, _, _ in box = box.union(line) }
            guard !box.isNull else { return }
            switch mark {
            case .quote:
                Theme.textFaint.setFill()
                NSRect(x: 0, y: box.minY, width: 3, height: box.height - ((storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacing ?? 0)).fill()
            case .rule:
                Theme.hairline.setFill()
                NSRect(x: 0, y: (box.minY + 3).rounded(), width: container.size.width, height: 1).fill()
            }
        }
    }

    /// Plain text, with list items as written ("39. St. Lawrence"), not the tabs that line
    /// them up here.
    override func copy(_ sender: Any?) {
        let text = selectedRanges.map { (string as NSString).substring(with: $0.rangeValue) }.joined(separator: "\n")
        let lines = text.components(separatedBy: "\n").map { line in
            // "\t39.\tSt. Lawrence", or "39.\tYukon" when the selection starts past the first tab.
            var item = line.hasPrefix("\t") ? String(line.dropFirst()) : line
            if let tab = item.firstIndex(of: "\t") { item.replaceSubrange(tab...tab, with: " ") }
            return item
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    /// Right-click a file link: every way to open it.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let storage = textStorage, storage.length > 0, let fileAction else { return super.menu(for: event) }
        let i = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        guard i < storage.length, let reference = ProseText.fileReference(storage.attribute(.link, at: i, effectiveRange: nil)) else {
            return super.menu(for: event)
        }
        return FileLinkMenu.make(reference, path: AppModel.resolveFile(reference, in: shownFolder)?.0, act: fileAction)
    }

    /// Clicking elsewhere in the conversation clears the selection, as in other text.
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { setSelectedRange(NSRange(location: 0, length: 0)) }
        return resigned
    }
}
