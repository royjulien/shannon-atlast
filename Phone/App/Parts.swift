import SwiftUI

/// One thing in the conversation.
struct PartView: View {
    let part: Talk.Part
    let runs: [String: Talk.Run]
    let run: (String) -> Void

    var body: some View {
        switch part.kind {
        case .you(let text, let pictures, _): YouView(text: text, pictures: pictures, note: nil)
        case .said(let text, let commands): MarkdownView(text: text, commands: commands, runs: runs, run: run)
        case .work(let words, let steps): WorkView(words: words, steps: steps)
        case .asked(let all):
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(all.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.question).font(.subheadline).foregroundStyle(Ink.muted)
                        Text(item.answer).font(.body.weight(.medium))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.card))
        case .files(let files): FilesView(files: files)
        case .note(let text, let isError):
            Label { Text(text) } icon: { Image(systemName: isError ? "exclamationmark.circle" : "info.circle") }
                .font(.subheadline).foregroundStyle(isError ? Ink.danger : Ink.muted)
        case .news(let text, let isTrouble):
            Label(text, systemImage: isTrouble ? "exclamationmark.circle" : "checkmark").font(.footnote).foregroundStyle(Ink.muted)
        case .end(let text): Text(text).font(.footnote).foregroundStyle(Ink.faint)
        case .summedUp:
            HStack(spacing: 10) {
                Rectangle().fill(Ink.line).frame(height: 1)
                Text("Earlier messages summed up").font(.footnote).foregroundStyle(Ink.faint).fixedSize()
                Rectangle().fill(Ink.line).frame(height: 1)
            }
        }
    }
}

/// Your message, at the right.
struct YouView: View {
    let text: String
    let pictures: Int
    let note: String?
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            VStack(alignment: .leading, spacing: 8) {
                if pictures > 0 { Label(pictures == 1 ? "1 photo" : "\(pictures) photos", systemImage: "photo").font(.subheadline).foregroundStyle(Ink.muted) }
                if !text.isEmpty {
                    Text(MarkdownView.plain(text)).lineLimit(isOpen ? nil : 12).textSelection(.enabled)
                    if text.count > 600 || text.filter({ $0 == "\n" }).count > 11 {
                        Button(isOpen ? "Show less" : "Show all") { withAnimation(.snappy) { isOpen.toggle() } }.font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.raised))
            if let note { Text(note).font(.footnote).foregroundStyle(Ink.faint) }
        }
        .padding(.leading, 48)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// What it did on the way, in a line; a tap shows each step.
private struct WorkView: View {
    let words: String
    let steps: [Talk.Step]
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy(duration: 0.2)) { isOpen.toggle() } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).rotationEffect(.degrees(isOpen ? 90 : 0))
                    Text(words).multilineTextAlignment(.leading)
                }
                .font(.subheadline).foregroundStyle(Ink.muted)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Hides the steps" : "Shows each step")
            if isOpen {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if step.failed { Image(systemName: "xmark").font(.caption2.weight(.semibold)).foregroundStyle(Ink.danger).accessibilityLabel("Failed") }
                            Text(step.words)
                        }
                    }
                }
                .font(.footnote).foregroundStyle(Ink.muted).padding(.leading, 18)
            }
        }
    }
}

struct FilesView: View {
    let files: [Talk.Changed]
    @State private var showsAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(files.count == 1 ? "1 file changed" : "\(files.count) files changed").font(.subheadline.weight(.semibold))
            ForEach(Array(files.prefix(showsAll ? files.count : 4).enumerated()), id: \.offset) { _, file in
                HStack(spacing: 8) {
                    Text(file.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    if file.added > 0 { Text("+\(file.added)").foregroundStyle(Ink.running) }
                    if file.removed > 0 { Text("−\(file.removed)").foregroundStyle(Ink.danger) }
                }
                .font(.footnote.monospacedDigit())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(file.name), \(file.added) lines added, \(file.removed) removed")
            }
            if files.count > 4, !showsAll { Button("Show all") { showsAll = true }.font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.card))
    }
}

// MARK: - Markdown

/// The AI's words, formatted as in Chat (`MarkdownBlock`), with a Run under the commands it gives.
struct MarkdownView: View {
    let text: String
    var commands: [Talk.Command] = []
    var runs: [String: Talk.Run] = [:]
    var run: (String) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in view(block) }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func view(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(Self.inline(text)).font(level <= 1 ? .title3.weight(.semibold) : .headline).padding(.top, 6).accessibilityAddTraits(.isHeader)
        case .paragraph(let text): Text(Self.inline(text)).lineSpacing(3)
        case .list(let items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text(item.marker).foregroundStyle(Ink.faint).monospacedDigit()
                        Text(Self.inline(item.text)).lineSpacing(3)
                    }
                    .padding(.leading, CGFloat(min(item.indent, 3)) * 18)
                }
            }
        case .code(let language, let code):
            let command = commands.first { $0.code == code }
            VStack(alignment: .leading, spacing: 0) {
                CodeText(code, wraps: command != nil || ShellCommand.isProse(language: language, code: code))
                if let command { CommandLine(command: command, state: runs[command.command]) { run(command.command) } }
            }
        case .table(let header, let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 9) {
                    GridRow { ForEach(Array(header.enumerated()), id: \.offset) { _, cell in Text(Self.inline(cell)).fontWeight(.semibold) } }
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        Rectangle().fill(Ink.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                        GridRow { ForEach(Array(row.enumerated()), id: \.offset) { _, cell in Text(Self.inline(cell)).frame(maxWidth: 220, alignment: .leading) } }
                    }
                }
                .font(.subheadline)
                .padding(14)
            }
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.card))
        case .quote(let text): Text(Self.inline(text)).italic().foregroundStyle(Ink.muted).padding(.leading, 14)
        case .rule: Rectangle().fill(Ink.line).frame(height: 1)
        }
    }

    static func inline(_ text: String) -> AttributedString {
        guard var words = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(text) }
        var found: [(Range<AttributedString.Index>, URL)] = []
        for run in words.runs {
            let isCode = run.inlinePresentationIntent?.contains(.code) == true, piece = String(words[run.range].characters)
            if isCode { words[run.range].font = .callout.monospaced(); words[run.range].backgroundColor = Ink.raised }
            if let link = run.link {
                words[run.range].link = nil
                if let link = target(link) { found.append((run.range, link)) }
            } else if isCode, let file = file(named: piece) { found.append((run.range, file)) } else { found += addresses(in: piece, of: words, from: run.range.lowerBound) }
        }
        for (range, link) in found { words[range].link = link; words[range].underlineStyle = .single }
        return words
    }

    /// Your own words: only the addresses in them.
    static func plain(_ text: String) -> AttributedString {
        var words = AttributedString(text)
        for (range, link) in addresses(in: text, of: words, from: words.startIndex) { words[range].link = link; words[range].underlineStyle = .single }
        return words
    }

    /// "https://…", "localhost:3000", "claude.ai/settings", written out.
    private static func addresses(in piece: String, of words: AttributedString, from start: AttributedString.Index) -> [(Range<AttributedString.Index>, URL)] {
        WebAddress.find(in: piece).compactMap { found in
            guard let range = Range(found.range, in: piece) else { return nil }
            let from = words.index(start, offsetByCharacters: piece.distance(from: piece.startIndex, to: range.lowerBound))
            return (from..<words.index(from, offsetByCharacters: piece.distance(from: range.lowerBound, to: range.upperBound)), found.url)
        }
    }

    /// Where a link leads from here: a file is on the Mac, and "claude.ai/settings" is a page too.
    private static func target(_ link: URL) -> URL? {
        switch link.scheme?.lowercased() {
        case "http", "https", "mailto", "tel": link
        case "file": Opened.file(link.path(percentEncoded: false))
        case nil:
            WebAddress.url(whole: link.relativeString) ?? (link.relativeString.hasPrefix("#") ? nil : Opened.file(link.relativeString.removingPercentEncoding ?? link.relativeString))
        default: nil
        }
    }

    /// `report.html`: what can be looked at, not every name in the code.
    private static func file(named name: String) -> URL? {
        guard name.count < 300, !name.contains("://"), !name.contains("*"), !name.contains("\n"), !name.hasPrefix("."), name.firstIndex(of: ".") != nil else { return nil }
        guard let kind = name.split(separator: ".").last?.lowercased(), ["html", "htm", "pdf", "png", "jpg", "jpeg", "gif", "webp", "heic", "svg", "md", "txt", "csv", "mp4", "mov", "m4v"].contains(kind), !name.contains(" ") || name.hasPrefix("/") else { return nil }
        return Opened.file(name)
    }
}

struct CodeText: View {
    let code: String
    let wraps: Bool, on: Color
    init(_ code: String, wraps: Bool, on: Color = Ink.raised) { self.code = code; self.wraps = wraps; self.on = on }

    var body: some View {
        Group {
            if wraps { words.fixedSize(horizontal: false, vertical: true) } else { ScrollView(.horizontal) { words.fixedSize() } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on))
        .contextMenu { Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = code } }
    }

    private var words: some View { Text(code).font(.footnote.monospaced()).padding(.horizontal, 14).padding(.vertical, 12) }
}

/// Runs on the Mac, in a terminal beside the chat; the AI hears how it went.
private struct CommandLine: View {
    let command: Talk.Command
    let state: Talk.Run?
    let run: () -> Void
    @State private var pressed = false

    var body: some View {
        HStack(spacing: 12) {
            if state == .running || (pressed && state == nil) {
                VoiceRing(mode: .working).frame(width: 18, height: 18)
                Text("Running on your Mac").foregroundStyle(Ink.muted)
            } else {
                Button(state == nil ? "Run on my Mac" : "Run again", systemImage: "play.fill") { pressed = true; run() }.fontWeight(.semibold)
                if state == .worked { Text("It worked").foregroundStyle(Ink.muted) }
                if state == .failed { Text("It failed").foregroundStyle(Ink.danger) }
                if state == nil, command.asks { Text("May ask something on your Mac").foregroundStyle(Ink.muted) }
            }
        }
        .font(.subheadline)
        .frame(minHeight: 44)
        .onChange(of: state) { pressed = false }
        .task(id: pressed) {
            // Nothing came of it: it can be pressed again.
            if pressed { try? await Task.sleep(for: .seconds(20)); pressed = false }
        }
    }
}
