import SwiftUI
import AtlastKit
import ShannonCore

/// The end of a background shell's output file, read again while it runs.
@MainActor @Observable
final class ShellOutput {
    private(set) var lines: [String] = []
    @ObservationIgnored let path: String?
    @ObservationIgnored private var size: UInt64 = 0

    /// Only the last 64 KB: a dev server's log can grow for hours.
    static let tailBytes: UInt64 = 64 * 1024

    init(path: String?) { self.path = path }

    func poll() {
        guard let path, let h = FileHandle(forReadingAtPath: path) else { return }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        guard end != size else { return }
        size = end
        try? h.seek(toOffset: end > Self.tailBytes ? end - Self.tailBytes : 0)
        let text = String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
        lines = Self.clean(text)
    }

    /// Lines as a terminal would leave them: colors dropped, a "\r" rewrite keeps its last state.
    static func clean(_ text: String) -> [String] {
        let plain = text.replacingOccurrences(of: #"\u{1B}\[[0-9;?]*[ -/]*[@-~]|\u{1B}\][^\u{07}]*\u{07}"#,
                                              with: "", options: .regularExpression)
        return plain.components(separatedBy: "\n")
            .map { $0.components(separatedBy: "\r").last(where: { !$0.isEmpty }) ?? "" }
            .reversed().drop { $0.trimmingCharacters(in: .whitespaces).isEmpty }.reversed()
    }

    /// The newest line with something on it (not Claude Code's "[exited with code 2]" or "[killed]": the card says so).
    var last: String? {
        lines.lazy.reversed().map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && $0.range(of: #"^\[(exited with code -?\d+|killed)\]$"#, options: .regularExpression) == nil }
    }
}

/// A shell Claude runs in the background, as a card beside its agents: what it is, a
/// timer, and its newest output line. Click for its output.
struct ShellCard: View {
    let shell: ClaudeShell
    @State private var output: ShellOutput
    @State private var hovering = false
    @State private var showOutput = false

    init(shell: ClaudeShell) {
        self.shell = shell
        _output = State(initialValue: ShellOutput(path: shell.outputFile))
    }

    private var running: Bool { shell.status == .running }

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(ShellStyle.color).frame(width: 3)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    statusDot
                    Text(shell.description)
                        .font(Theme.ui(12, .medium))
                        .foregroundStyle(Color(running ? Theme.text : Theme.textMuted))
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    time.font(Theme.ui(12)).foregroundStyle(Color(Theme.textMuted)).monospacedDigit()
                }
                HStack(spacing: 6) {
                    Text("shell").font(Theme.ui(12, .semibold)).foregroundStyle(ShellStyle.color)
                    Text(detail)
                        .font(Theme.ui(12))
                        .foregroundStyle(shell.status == .failed ? ShellStyle.failed : Color(Theme.textFaint))
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(height: AgentStrip.cardHeight)
        .background(Color(hovering ? Theme.raised : Theme.raisedHover))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Color(Theme.hairline)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { showOutput = true }
        .handCursor()
        .help(shell.command)
        .popover(isPresented: $showOutput, arrowEdge: .top) {
            ShellPopover(shell: shell, output: output)
        }
        // Reads its output once a second while it runs, and once more when it ends.
        .task(id: "\(shell.status)\(shell.outputFile ?? "")") {
            output = output.path == shell.outputFile ? output : ShellOutput(path: shell.outputFile)
            repeat {
                output.poll()
                try? await Task.sleep(for: .seconds(1))
            } while !Task.isCancelled && running
        }
    }

    @ViewBuilder private var statusDot: some View {
        switch shell.status {
        case .running:
            VoiceRing(mode: .background).frame(width: 11, height: 11)
        case .completed, .stopped:
            Circle().fill(Color(Theme.dot)).frame(width: 7, height: 7)
        case .failed:
            Circle().fill(ShellStyle.failed).frame(width: 7, height: 7)
        }
    }

    @ViewBuilder private var time: some View {
        if running, let start = shell.startedAt {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(AgentStyle.clock(ctx.date.timeIntervalSince(start)))
            }
        } else if let d = shell.duration {
            Text(AgentStyle.clock(d))
        }
    }

    /// Its newest output line (the command when it prints nothing, or writes to its own
    /// log); how it ended once it has.
    private var detail: String {
        let line = output.last ?? (shell.description == shell.command ? nil : shell.command)
        let end: String? = switch shell.status {
        case .running, .completed: nil
        case .stopped: "stopped"
        case .failed: shell.exit ?? "failed"
        }
        return [end, line].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The shell's command and the end of its output, following new lines while it runs.
private struct ShellPopover: View {
    let shell: ClaudeShell
    let output: ShellOutput

    private static let bottom = "bottom"
    private static let mono = Font.system(size: 12, design: .monospaced)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(shell.description).font(Look.bodyStrong).lineLimit(1)
                    Spacer()
                    Text(status).font(Look.label).foregroundStyle(.secondary)
                }
                Text("$ " + shell.command)
                    .font(Self.mono).foregroundStyle(.secondary)
                    .lineLimit(3).truncationMode(.middle)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(output.lines.enumerated()), id: \.offset) { _, line in
                            Text(AttributedString.linking(line.isEmpty ? " " : line, inFull: true)).font(Self.mono).foregroundStyle(Color(Theme.text))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Color.clear.frame(height: 1).id(Self.bottom)
                    }
                    .padding(12)
                    .textSelection(.enabled)
                }
                .onChange(of: output.lines.count) { _, _ in proxy.scrollTo(Self.bottom, anchor: .bottom) }
                .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            }
            .background(Color(Theme.terminal))
            .overlay {
                if output.lines.isEmpty {
                    Text(shell.outputFile == nil ? "Its output isn't available." : "No output yet.")
                        .font(Look.label).foregroundStyle(.secondary)
                }
            }
            if let file = shell.outputFile {
                Divider()
                HStack {
                    Spacer()
                    Button("Open Output File") { OtherApp.open(URL(fileURLWithPath: file)) }
                        .controlSize(.small)
                }
                .padding(8)
            }
        }
        .frame(width: 600, height: 400)
        .environment(\.openURL, WebBrowser.action)
    }

    private var status: String {
        switch shell.status {
        case .running: "running"
        case .completed: "done"
        case .stopped: "stopped"
        case .failed: shell.exit.map { "failed, \($0)" } ?? "failed"
        }
    }
}

enum ShellStyle {
    static let nsColor = NSColor.themed(0x7EE787)
    static let color = Color(nsColor)
    static let failed = Color(NSColor.themed(0xFF7B72))
}
