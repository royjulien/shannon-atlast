import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// Claude's Markdown as native text: headings, lists, tables, quotes and code blocks
/// (`MarkdownBlock`), with bold, code spans and links inside each. The prose between code
/// blocks and tables is one `ProseText`, selectable across lines.
struct MarkdownView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: ProseText.blockSpacing * ReaderZoom.shared.scale) {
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

    /// Bold, italics, code spans (monospaced) and links (underlined), from inline Markdown.
    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var s = try? AttributedString(markdown: text, options: options) else { return AttributedString(text) }
        s.linkAddresses()
        for run in s.runs {
            if run.inlinePresentationIntent?.contains(.code) == true {
                s[run.range].font = Theme.readerCode(13)
            }
            if run.link != nil {
                s[run.range].underlineStyle = .single
            }
        }
        return s
    }
}

extension AttributedString {
    /// Makes links of the web addresses in it (`WebAddress`), beside those it has already. `inFull` for code and
    /// what commands print.
    mutating func linkAddresses(inFull: Bool = false) {
        for found in WebAddress.find(in: String(characters), inFull: inFull) {
            guard let range = Range(found.range, in: self), self[range].runs.allSatisfy({ $0.link == nil }) else { continue }
            self[range].link = found.url
            self[range].underlineStyle = .single
        }
    }

    /// Plain text whose web addresses open with a click.
    static func linking(_ text: String, inFull: Bool = false) -> AttributedString {
        var s = AttributedString(text)
        s.linkAddresses(inFull: inFull)
        return s
    }
}

/// What the Reader lets its Markdown do: run a command Claude gave you, and tell how it went.
struct ReaderActions: Equatable {
    /// The chat they act on.
    var pane: UUID?
    /// The AI in it.
    var who = "Claude"
    /// Runs a command below Claude; true when it should take the keyboard (`ShellCommand.expectsYou`).
    var run: ((String, Bool) -> Void)?
    var runState: ((String) -> CommandRun?)?
    /// Tells Claude about a run still going, without waiting for its end.
    var reportNow: ((String) -> Void)?
    /// Goes to the chat a run opened.
    var showRun: ((CommandRun) -> Void)?
    /// Opens a file in an editor pane below Claude (AppModel.openFile).
    var openFile: ((String) -> Void)?
    /// Opens it outside Shannon: a web page in the browser, else in its own app.
    var openOutside: ((String) -> Void)?
    /// Opens it another way than a click does: to edit, in Finder, a copy in Downloads.
    var fileAction: ((String, AppModel.FileOpening) -> Void)?
    /// Claude's folder, for the relative paths it writes.
    var folder: String?
    /// The top of the project it's in.
    var project: String?
    /// An agent it started, by the call that did, and its session's transcript.
    var agent: ((String) -> (ClaudeSubagent, String)?)?
    /// Shows what changed in a file beside the chat; false where only the chat has it.
    var showChange: ((String) async -> Bool)?

    /// The same chat's do the same: made anew each time the chat is drawn, they don't redraw every step in it.
    static func == (a: Self, b: Self) -> Bool { a.pane == b.pane && a.who == b.who && a.folder == b.folder && a.project == b.project }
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
            HStack(spacing: 8) {
                if let language { Text(language).font(Theme.reader(12)).foregroundStyle(.look(Look.faint)) }
                Spacer(minLength: 0)
                if let command { runControls(command) }
                LookIcon("doc.on.doc", "Copy", size: 12) {
                    NSPasteboard.copy(command ?? code)
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .frame(height: 36)
            // What Run would run is there to be read, all of it, and so are words; code scrolls sideways.
            if command != nil || isProse {
                text.fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.horizontal, showsIndicators: false) { text.fixedSize() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
        .clipShape(RoundedRectangle(cornerRadius: Look.medium, style: .continuous))
    }

    private var text: some View {
        Text(colored)
            .font(Theme.readerCode(12))
            .lineSpacing(3)
            .padding(.horizontal, 12)
            .padding(.top, 2)
            .padding(.bottom, 12)
    }

    private var isProse: Bool { ShellCommand.isProse(language: language, code: code) }

    private var colored: AttributedString {
        var s = isProse ? AttributedString(code) : SyntaxColors.highlight(code, language: language)
        s.linkAddresses(inFull: true)
        return s
    }

    /// Run, and how the last run of this command went.
    @ViewBuilder private func runControls(_ command: String) -> some View {
        let run = actions.runState?(command)
        let state = run?.state
        Group {
            switch state {
            case .running:
                HStack(spacing: 8) {
                    VoiceRing(mode: .background).frame(width: 12, height: 12)
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text("Running " + StepWords.clock(ctx.date.timeIntervalSince(run?.startedAt ?? ctx.date))).monospacedDigit()
                    }
                }
                .foregroundStyle(.look(Look.muted))
                if run?.reportNow == false {
                    Button("Tell \(actions.who) now") { actions.reportNow?(command) }.buttonStyle(.look(.quiet, height: 28))
                        .help("\(actions.who) hears when it ends. For one that doesn’t (a server, a watcher): send what it printed so far; it keeps running")
                }
            case .succeeded: Label("Worked", systemImage: "checkmark").foregroundStyle(.look(Look.muted))
            case .stillRunning: Label("Still running", systemImage: "play").foregroundStyle(.look(Look.muted))
            case .failed: Label("Failed. \(actions.who) knows", systemImage: "xmark").foregroundStyle(.look(Look.danger))
            case .opened:
                Text("Opened as its own chat").foregroundStyle(.look(Look.muted))
                if let run { Button("Show") { actions.showRun?(run) }.buttonStyle(.look(.quiet, height: 28)) }
            case nil: EmptyView()
            }
        }
        .font(Theme.reader(12))
        .lineLimit(1)
        if state != .running {
            Button(state == nil ? "Run in terminal" : "Run again") { actions.run?(command, ShellCommand.expectsYou(code)) }
                .buttonStyle(.look(.plain, height: 28))
                .help("Run it in a terminal below the chat. When it ends, \(actions.who) hears how it went")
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
            .background(.look(Look.raised))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(0..<header.count, id: \.self) { i in
                        Text(MarkdownView.inline(i < row.count ? row[i] : "")).font(Theme.reader(13)).modifier(Cell())
                    }
                }
            }
        }
        .foregroundStyle(.look(Look.text))
        .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.hairline)))
        .clipShape(RoundedRectangle(cornerRadius: Look.small, style: .continuous))
    }

    private struct Cell: ViewModifier {
        func body(content: Content) -> some View {
            content
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .border(.look(Look.hairline), width: 0.5)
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
