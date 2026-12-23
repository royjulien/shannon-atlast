import AppKit
import AtlastKit
import ShannonCore

/// What the page beside the right panel shows: every changed file of a project or of a pull request, one under the
/// other, or one file whole.
@MainActor @Observable
final class Reviewing {
    enum Source: Equatable {
        /// The project's folder, as it is now.
        case here
        case pull(PullRequest)
    }

    let desk: ProjectDesk
    var source: Source
    /// The one file shown whole, its changes marked in it; nil: all the changes.
    var whole: String?
    /// The file you're at: picked in the panel, or scrolled to.
    var current: String?
    /// A file picked in the panel, to scroll to; the id tells two picks of one file apart.
    var target: (path: String, id: UUID)?
    /// The last pick the page went to, and the line at its top: there again when you come back to this chat.
    @ObservationIgnored var arrived: UUID?
    @ObservationIgnored var place: Place?
    struct Place {
        var source: Source
        var whole: String?
        var file: String
        var row: DiffPage.Row
        var offset: CGFloat
    }
    /// Long ones you asked to see.
    var opened: Set<String> = []

    init(desk: ProjectDesk, source: Source) { self.desk = desk; self.source = source }

    /// What the page is made from: when it changes, the page is made again.
    struct Contents: Equatable {
        var source: Source
        var whole: String?
        var opened: Set<String>
        var stamp: Int
        var ready: Bool
        var size: CGFloat
    }
    func contents(size: CGFloat) -> Contents {
        switch source {
        case .here: Contents(source: source, whole: whole, opened: opened, stamp: desk.local?.stamp ?? 0, ready: desk.local != nil, size: size)
        case .pull(let pr): Contents(source: source, whole: nil, opened: opened, stamp: 0, ready: desk.pulled[ProjectDesk.key(pr)] != .reading, size: size)
        }
    }

    var files: [String] {
        switch source {
        case .here: desk.changes.new.map(\.path) + desk.changes.committed.map(\.path)
        case .pull(let pr): if case .files(let files) = desk.pulled[ProjectDesk.key(pr)] { files.map(\.path) } else { [] }
        }
    }

    func file(_ path: String) -> ChangedFile? { source == .here ? desk.local?.files.first { $0.path == path } : nil }

    /// Shows a file: at its place among the changes, or whole when nothing changed in it.
    func show(_ path: String, whole asked: Bool = false) {
        whole = source == .here && (asked || !files.contains(path)) ? path : nil
        current = path
        target = (path, UUID())
    }

    func step(_ by: Int) {
        let files = files
        guard !files.isEmpty else { return }
        let at = current.flatMap(files.firstIndex) ?? 0
        show(files[(at + by + files.count) % files.count], whole: whole != nil)
    }

    /// Longer than this, a file waits to be asked for.
    nonisolated static let long = 1500

    /// The files' changes, read from git (off the main thread).
    nonisolated static func diffs(_ files: [ChangedFile], whole: String?, opened: Set<String>, from: String, root: String) -> [DiffPage.Entry] {
        let plain = ["diff", "-M", "--no-ext-diff", "--no-textconv", "--no-color", "--src-prefix=a/", "--dst-prefix=b/", "--ignore-submodules=dirty"]
        func text(_ path: String) -> String? {
            guard let data = FileManager.default.contents(atPath: root + "/" + path), data.count < 5_000_000, !data.prefix(8000).contains(0) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        if let whole {
            let file = files.first { $0.path == whole }
            if let file, !file.untracked, !file.binary, let patch = GitTools.look(plain + ["-U1000000", from, "--"] + [file.path] + (file.oldPath.map { [$0] } ?? []), in: root, timeout: 30),
               let diff = FileDiff.parse(patch).first(where: { $0.path == whole }), !diff.hunks.isEmpty {
                return [.init(path: whole, diff: diff)]
            }
            guard let text = text(whole) else { return [.init(path: whole, note: .notText)] }
            return [.init(path: whole, diff: .whole(text, path: whole, as: file?.untracked == true ? .added : .context))]
        }
        func waits(_ f: ChangedFile) -> Bool { !opened.contains(f.path) && (f.added + f.removed > long || ChangedFile.isGenerated(f.path)) }
        let read = files.filter { !$0.untracked && !$0.binary && !waits($0) }
        var byPath: [String: FileDiff] = [:]
        // A few hundred names at a time: a command line only takes so many.
        for start in stride(from: 0, to: read.count, by: 300) {
            let names = read[start..<min(start + 300, read.count)].flatMap { [$0.path] + ($0.oldPath.map { [$0] } ?? []) }
            for diff in FileDiff.parse(GitTools.look(plain + [from, "--"] + names, in: root, timeout: 30) ?? "") { byPath[diff.path] = diff }
        }
        return files.map { f in
            if f.binary { return .init(path: f.path, oldPath: f.oldPath, kind: f.kind, note: .notText) }
            if waits(f) { return .init(path: f.path, oldPath: f.oldPath, kind: f.kind, note: .long(f.added + f.removed)) }
            if f.untracked {
                guard let text = text(f.path) else { return .init(path: f.path, kind: .added, note: .notText) }
                return .init(path: f.path, diff: .whole(text, path: f.path))
            }
            return .init(path: f.path, diff: byPath[f.path] ?? FileDiff(path: f.path, oldPath: f.oldPath, kind: f.kind))
        }
    }

    /// A pull request's: they all come at once.
    nonisolated static func diffs(_ files: [FileDiff], opened: Set<String>) -> [DiffPage.Entry] {
        files.map { f in
            if f.binary { return .init(path: f.path, oldPath: f.oldPath, kind: f.kind, note: .notText) }
            if !opened.contains(f.path), f.added + f.removed > long || ChangedFile.isGenerated(f.path) {
                return .init(path: f.path, oldPath: f.oldPath, kind: f.kind, note: .long(f.added + f.removed))
            }
            return .init(path: f.path, diff: f)
        }
    }
}

/// The page's text and what each of its lines is, made off the main thread.
struct DiffPage: @unchecked Sendable {
    struct Entry: Sendable {
        enum Note: Sendable { case notText, long(Int) }
        var path: String
        var diff: FileDiff?
        var note: Note?
        init(path: String, diff: FileDiff) { self.path = path; self.diff = diff }
        init(path: String, oldPath: String? = nil, kind: ChangedFile.Kind = .modified, note: Note) {
            self.path = path; diff = FileDiff(path: path, oldPath: oldPath, kind: kind); self.note = note
        }
    }
    struct Row: Sendable {
        enum Kind: Sendable { case header, gap, context, added, removed, note, space }
        let kind: Kind
        let number: Int
        let start: Int
        let file: Int
    }

    /// What it shows, for a file picked meanwhile to wait for its own page.
    var source = Reviewing.Source.here
    var whole: String?
    var text = NSAttributedString()
    var rows: [Row] = []
    var files: [String] = []
    /// Where each file starts, in `rows`.
    var firstRows: [Int] = []
    var digits = 3

    static let showLong = "shannon-long:"

    static func make(_ entries: [Entry], font: NSFont, headers: Bool, root: String?) -> DiffPage {
        var page = DiffPage()
        let out = NSMutableAttributedString()
        let wrap = NSMutableParagraphStyle()
        wrap.lineBreakMode = .byCharWrapping
        wrap.minimumLineHeight = ceil(font.pointSize * 1.45)
        let code: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.text, .paragraphStyle: wrap]
        let title = NSMutableParagraphStyle()
        title.minimumLineHeight = 34
        title.maximumLineHeight = 34
        title.lineBreakMode = .byTruncatingMiddle
        let small = NSMutableParagraphStyle()
        small.minimumLineHeight = 14
        small.maximumLineHeight = 14
        let note = NSMutableParagraphStyle()
        note.minimumLineHeight = 30
        note.maximumLineHeight = 30
        func words(_ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor, _ style: NSParagraphStyle, raise: CGFloat = 0) -> [NSAttributedString.Key: Any] {
            [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style, .baselineOffset: raise]
        }
        func row(_ kind: Row.Kind, _ number: Int = 0) { page.rows.append(Row(kind: kind, number: number, start: out.length, file: page.files.count - 1)) }

        var widest = 0
        for entry in entries {
            guard let diff = entry.diff else { continue }
            page.files.append(entry.path)
            page.firstRows.append(page.rows.count)
            if headers {
                if page.files.count > 1 { row(.space); out.append(NSAttributedString(string: "\n", attributes: words(8, .regular, Look.muted, small))) }
                page.firstRows[page.firstRows.count - 1] = page.rows.count
                row(.header)
                let name = (entry.path as NSString).lastPathComponent, folder = (entry.path as NSString).deletingLastPathComponent
                out.append(NSAttributedString(string: name, attributes: words(13, .semibold, Look.text, title, raise: 10)))
                let was = diff.oldPath.map { "  was \($0)" } ?? (diff.kind == .deleted ? "  deleted" : diff.kind == .added ? "  new" : "")
                out.append(NSAttributedString(string: (folder.isEmpty ? "" : "  " + folder) + was + "\n", attributes: words(12, .regular, Look.muted, title, raise: 10)))
            }
            if let why = entry.note {
                row(.note)
                switch why {
                case .long(let lines):
                    out.append(NSAttributedString(string: (ChangedFile.isGenerated(entry.path) ? "Written by a program, " : "") + "\(lines.formatted()) line\(lines == 1 ? "" : "s") changed. ", attributes: words(13, .regular, Look.muted, note, raise: 8)))
                    var link = words(13, .medium, Look.done, note, raise: 8)
                    link[.link] = showLong + (entry.path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
                    out.append(NSAttributedString(string: "Show it", attributes: link))
                    out.append(NSAttributedString(string: "\n", attributes: words(13, .regular, Look.muted, note)))
                case .notText:
                    if let root, let image = picture(root + "/" + entry.path) {
                        let attachment = NSTextAttachment()
                        attachment.image = image
                        let scale = min(1, 460 / max(image.size.width, 1), 360 / max(image.size.height, 1))
                        attachment.bounds = NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
                        out.append(NSAttributedString(attachment: attachment))
                        out.append(NSAttributedString(string: "\n", attributes: words(13, .regular, Look.muted, small)))
                    } else {
                        out.append(NSAttributedString(string: (diff.kind == .deleted ? "It wasn’t text." : "This file isn’t text.") + "\n", attributes: words(13, .regular, Look.muted, note, raise: 8)))
                    }
                }
                continue
            }
            if diff.hunks.isEmpty {
                row(.note)
                out.append(NSAttributedString(string: (diff.kind == .renamed ? "Moved, nothing else changed." : diff.kind == .added ? "An empty file." : "No line changed.") + "\n", attributes: words(13, .regular, Look.muted, note, raise: 8)))
                continue
            }
            for (i, hunk) in diff.hunks.enumerated() {
                if i > 0 || (hunk.lines.first?.number ?? 1) > 1 {
                    row(.gap)
                    out.append(NSAttributedString(string: "⋯" + (hunk.heading.isEmpty ? "" : "  " + hunk.heading) + "\n", attributes: words(12, .regular, Look.muted, wrap, raise: 1)))
                }
                let start = out.length
                var plain = ""
                var changed: [(NSRange, NSColor)] = []
                var at = 0, lengths: [Int] = []
                for line in hunk.lines {
                    page.rows.append(Row(kind: line.kind == .added ? .added : line.kind == .removed ? .removed : .context, number: line.number, start: start + at, file: page.files.count - 1))
                    widest = max(widest, line.number)
                    // One line of a bundled file can be a megabyte; nobody reads past this.
                    let shown = line.text.utf16.count > 4000 ? String(line.text.prefix(4000)) + "…" : line.text
                    plain += shown + "\n"
                    lengths.append(at)
                    at += shown.utf16.count + 1
                }
                // Lines removed and added in the same place, paired: the part that differs stands out.
                var j = 0
                while j < hunk.lines.count {
                    guard hunk.lines[j].kind == .removed else { j += 1; continue }
                    let removed = j
                    while j < hunk.lines.count, hunk.lines[j].kind == .removed { j += 1 }
                    let added = j
                    while j < hunk.lines.count, hunk.lines[j].kind == .added { j += 1 }
                    guard added - removed == j - added else { continue }
                    for k in 0..<(added - removed) where hunk.lines[removed + k].text.utf16.count < 1000 && hunk.lines[added + k].text.utf16.count < 1000 {
                        guard let part = FileDiff.changedPart(old: hunk.lines[removed + k].text, new: hunk.lines[added + k].text) else { continue }
                        changed.append((NSRange(location: lengths[removed + k] + part.old.location, length: part.old.length), DiffColors.removedPart))
                        changed.append((NSRange(location: lengths[added + k] + part.new.location, length: part.new.length), DiffColors.addedPart))
                    }
                }
                let block = NSMutableAttributedString(string: plain, attributes: code)
                if block.length < 400_000 {
                    for (range, color) in SyntaxColors.spans(plain, language: SyntaxColors.language(ofPath: entry.path)) where NSMaxRange(range) <= block.length {
                        block.addAttribute(.foregroundColor, value: color ?? Theme.text, range: range)
                    }
                }
                for (range, color) in changed where range.length > 0 { block.addAttribute(.backgroundColor, value: color, range: range) }
                out.append(block)
            }
        }
        page.digits = max(3, String(widest).count)
        page.text = out
        return page
    }

    private static func picture(_ path: String) -> NSImage? {
        guard AppModel.opensInViewer(path), let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber, size.intValue < 20_000_000 else { return nil }
        guard let image = NSImage(contentsOfFile: path), image.isValid, image.size.width > 0 else { return nil }
        return image
    }
}

enum DiffColors {
    static let addedRow = NSColor.mode(dark: 0x1B3417, light: 0xE1F9E6)
    static let removedRow = NSColor.mode(dark: 0x431718, light: 0xFFEBE9)
    static let addedPart = NSColor.mode(dark: 0x2F6B2A, light: 0xA9EDB8)
    static let removedPart = NSColor.mode(dark: 0x8A2B2B, light: 0xFFC4BF)
    static let added = NSColor.mode(dark: 0x7EE787, light: 0x116329)
    static let removed = NSColor.mode(dark: 0xFF8A80, light: 0xB3261E)
}
