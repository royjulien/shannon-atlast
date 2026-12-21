import AppKit
import SwiftUI
import ShannonCore

/// Claude's Markdown as native text: headings, lists, tables, quotes and code blocks
/// (`MarkdownBlock`), with bold, code spans and links inside each. The prose between code
/// blocks and tables is one `ProseText`, selectable across lines.
struct MarkdownView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(Self.runs(MarkdownBlock.parse(text)).enumerated()), id: \.offset) { _, run in
                switch run.first {
                case .code(let language, let code)?: CodeBlock(language: language, code: code)
                case .table(let header, let rows)?: TableBlock(header: header, rows: rows)
                default: ProseText(blocks: run)
                }
            }
        }
        .textSelection(.enabled)
    }

    /// Code blocks and tables alone, everything between them together: one text view per
    /// run of prose, so you can select across it.
    static func runs(_ blocks: [MarkdownBlock]) -> [[MarkdownBlock]] {
        var runs: [[MarkdownBlock]] = []
        var prose: [MarkdownBlock] = []
        for block in blocks {
            switch block {
            case .code, .table:
                if !prose.isEmpty { runs.append(prose); prose = [] }
                runs.append([block])
            default:
                prose.append(block)
            }
        }
        if !prose.isEmpty { runs.append(prose) }
        return runs
    }

    /// An http or https address, up to the next space.
    nonisolated(unsafe) static let address = /https?:\/\/[^\s<>`]+/

    /// Bold, italics, code spans (monospaced, blue) and links, from inline Markdown.
    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var s = try? AttributedString(markdown: text, options: options) else { return AttributedString(text) }
        // A web address written out, plain or as code (`http://127.0.0.1:8741/`), opens like any link.
        var found: [(Range<AttributedString.Index>, URL)] = []
        for run in s.runs where run.link == nil {
            let words = String(s[run.range].characters)
            for match in words.matches(of: Self.address) {
                let text = String(words[match.range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]'\""))
                guard let url = URL(string: text),
                      let start = s.characters.index(run.range.lowerBound, offsetBy: words.distance(from: words.startIndex, to: match.range.lowerBound), limitedBy: run.range.upperBound),
                      let end = s.characters.index(start, offsetBy: text.count, limitedBy: run.range.upperBound) else { continue }
                found.append((start..<end, url))
            }
        }
        for (range, url) in found { s[range].link = url }
        for run in s.runs {
            if run.inlinePresentationIntent?.contains(.code) == true {
                s[run.range].font = Theme.readerCode(12)
                s[run.range].foregroundColor = ReaderStyle.code
            }
            if run.link != nil {
                s[run.range].foregroundColor = Color(Theme.blue)
                s[run.range].underlineStyle = .single
            }
        }
        return s
    }
}

/// What the Reader lets its Markdown do: run a command Claude gave you, and tell how it went.
struct ReaderActions {
    /// Runs a command below Claude; true when it should take the keyboard (`ShellCommand.expectsYou`).
    var run: ((String, Bool) -> Void)?
    var runState: ((String) -> CommandRun?)?
    /// Tells Claude about a run still going, without waiting for its end.
    var reportNow: ((String) -> Void)?
    /// Opens a file in an editor pane below Claude (AppModel.openFile).
    var openFile: ((String) -> Void)?
    /// Opens it outside Shannon: a web page in the browser, else in its own app.
    var openOutside: ((String) -> Void)?
    /// Opens it another way than a click does: to edit, in Finder, a copy in Downloads.
    var fileAction: ((String, AppModel.FileOpening) -> Void)?
    /// Claude's folder, for the relative paths it writes.
    var folder: String?
}

extension EnvironmentValues {
    @Entry var readerActions = ReaderActions()
}

private struct CodeBlock: View {
    let language: String?
    let code: String
    @Environment(\.readerActions) private var actions

    var body: some View {
        let command = actions.run == nil ? nil : ShellCommand.runnable(language: language, code: code)
        VStack(alignment: .leading, spacing: 0) {
            if language != nil || command != nil {
                HStack(spacing: 8) {
                    if let language { Text(language).font(Theme.reader(12)).foregroundStyle(Color(Theme.textFaint)) }
                    Spacer()
                    if let command { runControls(command).font(Theme.reader(12)) }
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(SyntaxColors.highlight(code, language: language))
                    .font(Theme.readerCode(12))
                    .fixedSize()
                    .padding(10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(Theme.raisedHover))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Color(Theme.hairline)))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    /// Copy, Run, and how the last run of this command went.
    @ViewBuilder private func runControls(_ command: String) -> some View {
        let run = actions.runState?(command)
        let state = run?.state
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
        } label: { Image(systemName: "doc.on.doc") }
            .buttonStyle(.pointer)
            .foregroundStyle(Color(Theme.textMuted))
            .help("Copy")
        switch state {
        case .running:
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let s = Int(ctx.date.timeIntervalSince(run?.startedAt ?? ctx.date))
                    Text(String(format: "Running… %d:%02d", s / 60, s % 60)).monospacedDigit()
                }
            }
            .foregroundStyle(Color(Theme.textMuted))
            if run?.reportNow == false {
                Button { actions.reportNow?(command) } label: {
                    Text("Tell Claude now")
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Color(Theme.textFaint)))
                        .foregroundStyle(Color(Theme.textMuted))
                }
                .buttonStyle(.pointer)
                .help("Claude hears when it ends. For one that doesn't (a server, a watcher): send what it printed so far; it keeps running")
            }
        case .succeeded:
            Label("Worked", systemImage: "checkmark.circle.fill").foregroundStyle(ReaderStyle.added)
        case .stillRunning:
            Label("Running in terminal", systemImage: "play.circle.fill").foregroundStyle(ReaderStyle.added)
        case .failed:
            Label("Failed · sent to Claude", systemImage: "xmark.circle.fill").foregroundStyle(ReaderStyle.error)
        case nil:
            EmptyView()
        }
        if state != .running {
            Button { actions.run?(command, ShellCommand.expectsYou(code)) } label: {
                Label(state == nil ? "Run in terminal" : "Run again", systemImage: "play.fill")
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: Theme.radius).fill(ReaderStyle.added.opacity(0.16)))
                    .foregroundStyle(ReaderStyle.added)
            }
            .buttonStyle(.pointer)
            .help("Run it in a terminal below Claude; when it ends, Claude hears how it went")
        }
    }
}

private struct TableBlock: View {
    let header: [String]
    let rows: [[String]]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                    Text(MarkdownView.inline(cell)).font(Theme.reader(13, .semibold)).modifier(Cell())
                }
            }
            .background(Color(Theme.raised))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(0..<header.count, id: \.self) { i in
                        Text(MarkdownView.inline(i < row.count ? row[i] : "")).font(Theme.reader(13)).modifier(Cell())
                    }
                }
            }
        }
        .foregroundStyle(Color(Theme.text))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Color(Theme.hairline)))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private struct Cell: ViewModifier {
        func body(content: Content) -> some View {
            content
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .border(Color(Theme.hairline), width: 0.5)
        }
    }
}

/// Syntax colors in Claude Code's terminal palette (Monokai): keywords pink, declarations
/// cyan, functions and types green, literals purple, comments grey, strings plain.
/// Keywords and comment markers follow the language, from a fence tag or a file's extension.
/// Chat's code and diffs use them, and so does the file editor.
enum SyntaxColors {
    private enum Family { case cLike, python, shell, ruby, sql, markup, data, css, markdown }

    private struct Language {
        let keywords: String
        let declarations: String
        let comment: String
    }

    private static func family(_ language: String?) -> Family {
        switch language?.lowercased() {
        case "py", "python": .python
        case "sh", "bash", "zsh", "shell", "console", "fish": .shell
        case "rb", "ruby": .ruby
        case "sql": .sql
        case "html", "htm", "xml", "svg", "vue", "plist", "xib", "storyboard": .markup
        case "json", "jsonl", "yaml", "yml", "toml", "ini", "env", "conf", "cfg", "lock": .data
        case "css", "scss", "sass", "less": .css
        case "md", "markdown", "mdx": .markdown
        default: .cLike
        }
    }

    private static func language(_ family: Family) -> Language {
        switch family {
        case .cLike: Language(
            keywords: "if|else|for|while|do|return|import|from|export|default|as|case|switch|break|continue|async|await|try|catch|finally|throw|throws|new|in|of|is|guard|where|defer|delete|typeof|instanceof|yield|extends|implements|public|private|protected|internal|fileprivate|static|override|mutating|nonisolated|package|use|match|mod|pub|go|select|chan|range|super",
            declarations: "func|function|let|var|const|class|struct|enum|protocol|extension|interface|type|typealias|fn|impl|trait|init|deinit|actor|some|any",
            comment: #"//[^\n]*|/\*.*?(\*/|$)|^\s*\*.*"#)
        case .python: Language(
            keywords: "if|elif|else|for|while|return|import|from|as|try|except|finally|raise|with|in|is|not|and|or|pass|break|continue|yield|await|async|lambda|global|nonlocal|assert|del",
            declarations: "def|class",
            comment: #"#[^\n]*"#)
        case .shell: Language(
            keywords: "if|then|else|elif|fi|for|while|until|do|done|case|esac|in|return|exit|export|local|readonly|set|unset|source|function|echo|cd",
            declarations: "",
            comment: #"(^|\s)#[^\n]*"#)
        case .ruby: Language(
            keywords: "if|elsif|else|unless|end|for|while|until|do|return|require|require_relative|include|extend|begin|rescue|ensure|raise|yield|then|case|when|in|and|or|not",
            declarations: "def|class|module|attr_reader|attr_accessor",
            comment: #"#[^\n]*"#)
        case .sql: Language(
            keywords: "(?i:select|from|where|insert|into|values|update|set|delete|join|left|right|inner|outer|on|group|by|order|having|limit|offset|and|or|not|null|as|distinct|union|returning)",
            declarations: "(?i:create|alter|drop|table|index|view|primary|key|references|default)",
            comment: #"--[^\n]*"#)
        case .markup: Language(keywords: "", declarations: "", comment: #"<!--.*?(-->|$)"#)
        case .css: Language(keywords: "", declarations: "", comment: #"/\*.*?(\*/|$)"#)
        case .markdown: Language(keywords: "", declarations: "", comment: #"<!--.*?(-->|$)"#)
        case .data: Language(keywords: "", declarations: "", comment: #"(^|\s)#[^\n]*"#)
        }
    }

    private static let pink = NSColor.themed(0xF92672)
    private static let cyan = NSColor.themed(0x66D9EF)
    private static let green = NSColor.themed(0xA6E22E)
    private static let purple = NSColor.themed(0xAE81FF)
    private static let grey = NSColor.themed(0x8F8B78)

    nonisolated(unsafe) private static var cache: [Family: [(NSRegularExpression, NSColor?)]] = [:]
    private static let cacheLock = NSLock()

    /// Later rules win: a keyword inside a string or comment takes the string's color.
    private static func rules(_ family: Family) -> [(NSRegularExpression, NSColor?)] {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let rules = cache[family] { return rules }
        let lang = language(family)
        var patterns: [(String, NSColor?)] = []
        switch family {
        case .css:
            patterns.append((#"^[^{}:;\n]+(?=\s*\{)"#, green))
            patterns.append((#"[\w-]+(?=\s*:)"#, cyan))
            patterns.append((#"#[0-9a-fA-F]{3,8}\b|-?\b\d+(\.\d+)?(px|em|rem|%|vh|vw|s|ms|fr)?\b"#, purple))
            patterns.append((#"@[\w-]+|!important"#, pink))
        case .markdown:
            patterns.append((#"^\s*([-*+]|\d+\.)\s"#, pink))
            patterns.append((#"\*\*[^*\n]+\*\*|__[^_\n]+__"#, green))
            patterns.append((#"\[[^\]\n]*\]\([^)\n]*\)"#, cyan))
            patterns.append((#"`[^`\n]+`"#, purple))
            patterns.append((#"^#{1,6} .*|^```.*"#, pink))
        case .markup:
            patterns.append((#"</?[A-Za-z][\w:.-]*|/?>"#, pink))
            patterns.append((#"\b[\w-]+(?==)"#, green))
        case .data:
            patterns.append((#""(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|`[^`\n]*`"#, nil))
            patterns.append((#"^\s*[\w.-]+(?=\s*[:=])|"[^"\n]*"(?=\s*:)"#, pink))
            patterns.append((#"\b(true|false|null|yes|no)\b|-?\b\d+(\.\d+)?\b"#, purple))
        default:
            patterns.append((#"\b[A-Za-z_$][\w$]*(?=\s*\()"#, green))
            patterns.append((#"\b[A-Z][\w$]*"#, green))
            patterns.append((#"</?[A-Za-z][\w.]*"#, green))
            patterns.append((#"\b(true|false|nil|null|undefined|None|True|False|NaN|self|this)\b|\b\d+(\.\d+)?\b"#, purple))
            if !lang.keywords.isEmpty { patterns.append((#"\b("# + lang.keywords + #")\b"#, pink)) }
            if !lang.declarations.isEmpty { patterns.append((#"\b("# + lang.declarations + #")\b"#, cyan)) }
            if family == .shell { patterns.append((#"\$\{?\w+\}?"#, purple)) }
        }
        if family != .data, family != .markdown { patterns.append((#""(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|`[^`\n]*`"#, nil)) }
        patterns.append((lang.comment, grey))
        let rules = patterns.compactMap { pattern, color in
            (try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])).map { ($0, color) }
        }
        cache[family] = rules
        return rules
    }

    /// The language of a file, for its diff: its extension.
    static func language(ofPath path: String) -> String? {
        let ext = (path as NSString).pathExtension
        return ext.isEmpty ? nil : ext
    }

    /// Where each color goes; nil is the plain text color. Later spans win.
    static func spans(_ code: String, language: String?) -> [(NSRange, NSColor?)] {
        let all = NSRange(location: 0, length: (code as NSString).length)
        return rules(family(language)).flatMap { regex, color in
            regex.matches(in: code, range: all).map { ($0.range, color) }
        }
    }

    static func highlight(_ code: String, language: String? = nil) -> AttributedString {
        let base = Color(Theme.text)
        var s = AttributedString(code)
        s.foregroundColor = base
        for (range, color) in spans(code, language: language) {
            if let r = Range(range, in: s) { s[r].foregroundColor = color.map { Color($0) } ?? base }
        }
        return s
    }
}
