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

/// A command left running: what it is, and the end of what it printed, following new lines while it runs.
struct ShellPopover: View {
    let shell: ClaudeShell
    let output: ShellOutput
    let stopping: Bool
    let stop: () -> Void
    private static let bottom = "bottom"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(shell.description).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Text(status).font(Look.body).foregroundStyle(.look(shell.status == .failed ? Look.danger : Look.muted)).lineLimit(1)
                }
                Spacer(minLength: 12)
                if shell.status == .running { Button(stopping ? "Stopping…" : "Stop") { stop() }.buttonStyle(.look(.plain, height: 28)).disabled(stopping) }
                if let file = shell.outputFile { Button("Open all of it") { AppModel.openInItsApp(file) }.buttonStyle(.look(.plain, height: 28)) }
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.vertical, 12)
            Text(shell.command).font(Look.code).foregroundStyle(.look(Look.muted)).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
                .padding(.horizontal, 16).padding(.bottom, 12)
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(output.lines.enumerated()), id: \.offset) { _, line in
                            Text(AttributedString.linking(line.isEmpty ? " " : line, inFull: true)).font(Look.code).foregroundStyle(.look(Look.text)).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Color.clear.frame(height: 1).id(Self.bottom)
                    }
                    .padding(16)
                    .textSelection(.enabled)
                }
                .onChange(of: output.lines.count) { _, _ in proxy.scrollTo(Self.bottom, anchor: .bottom) }
                .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            }
            .overlay {
                if output.lines.isEmpty {
                    Text(shell.outputFile == nil ? "What it prints isn’t kept." : "It hasn’t printed anything yet.").font(Look.body).foregroundStyle(.look(Look.muted))
                }
            }
        }
        .frame(width: 600, height: 400)
        .background(.look(Look.card))
    }

    private var status: String {
        switch shell.status {
        case .running: "Running"
        case .completed: "Done"
        case .stopped: "Stopped"
        case .failed: shell.exit.map { "Failed, \($0)" } ?? "Failed"
        }
    }
}
