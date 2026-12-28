import SwiftUI
import AtlastKit
import ShannonCore

/// A routine's runs before this one, at the top of its chat: when each ran and how it ended, on a line. A click opens
/// it right there.
struct EarlierRunsView: View {
    let paneID: UUID
    let model: AppModel
    /// One was opened or folded: the chat above changed height.
    let changed: () -> Void
    @State private var shown = Self.few
    static let few = 5

    var body: some View {
        if let tab = model.layout.location(ofPane: paneID)?.tab, tab.panes.first?.id == paneID, let runs = tab.earlierRuns, !runs.isEmpty {
            let hidden = max(0, runs.count - shown)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(runs.count == 1 ? "1 earlier run" : "\(runs.count) earlier runs").font(Theme.reader(13, .medium)).foregroundStyle(.look(Look.muted))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if hidden > 0 { LookLink("Show \(min(hidden, 20)) more", font: Theme.reader(13)) { changed(); shown += 20 } }
                }
                .padding(.bottom, 4)
                ForEach(runs.suffix(shown)) { EarlierRunRow(run: $0, paneID: paneID, model: model, changed: changed).id($0.id) }
                Rectangle().fill(.look(Look.hairline)).frame(height: 1).padding(.top, 10)
            }
        }
    }
}

private struct EarlierRunRow: View {
    let run: EarlierRun
    let paneID: UUID
    let model: AppModel
    let changed: () -> Void
    @State private var read: RunFiles.Read?
    @State private var open = false
    @State private var hovering = false
    @State private var openWork: Set<Int> = []
    @State private var openTools: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                changed()
                withAnimation(.snappy(duration: 0.2)) { open.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(Theme.reader(10, .semibold)).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 12)
                    Text(when).foregroundStyle(.look(Look.text)).fixedSize()
                    Text(open ? "" : line).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .font(Theme.reader(13))
                .foregroundStyle(.look(hovering ? Look.text : Look.muted))
                .frame(minHeight: 26 * ReaderZoom.shared.scale)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .onHover { hovering = $0 }
            .accessibilityLabel("Run of \(when)")
            .accessibilityValue(open ? "Open" : line)
            if open {
                VStack(alignment: .leading, spacing: ReaderStyle.gap) {
                    if let read {
                        if read.rows.isEmpty { Text(line).font(Theme.reader(13)).foregroundStyle(.look(Look.muted)) }
                        else if read.cut { Text("This is the end of it. Open it as a chat to read it all.").font(Theme.reader(13)).foregroundStyle(.look(Look.muted)) }
                        // The routine's own words head every run: only what you wrote after them.
                        ForEach(read.rows) { row in
                            TurnView(turn: row.turn, news: row.news, live: false, focus: true, workOpen: openWork.contains(row.id), openTools: openTools,
                                     toggleWork: { changed(); toggle(&openWork, row.id) }, toggleTool: { changed(); toggle(&openTools, $0) },
                                     showsPrompt: read.cut || row.id != read.rows.first?.id)
                                .equatable()
                        }
                    }
                    LookLink("Open as a chat", font: Theme.reader(13)) {
                        if let home = model.layout.location(ofPane: paneID)?.windowID { model.openChat(run.session, in: home) }
                    }
                    .help("Go on with this run, in a session of its own")
                }
                .padding(.leading, 20)
                .padding(.top, 6)
                .padding(.bottom, 14)
                .transition(.opacity)
            }
        }
        .task(id: run.id) { if read == nil { read = await RunFiles.shared.read(run) } }
    }

    private var when: String { run.ranAt.map(SidebarTabRow.when) ?? run.session.title ?? "Earlier" }

    private var line: String {
        guard let read else { return "" }
        return read.said ?? (read.rows.isEmpty ? "Its messages aren’t on this Mac any more" : "No answer")
    }

    private func toggle<T: Hashable>(_ set: inout Set<T>, _ value: T) {
        withAnimation(.snappy(duration: 0.2)) { if set.remove(value) == nil { set.insert(value) } }
    }
}

/// Reads earlier runs' files, one at a time, away from what you're doing.
actor RunFiles {
    static let shared = RunFiles()

    struct Read: Sendable {
        var rows: [QuietChat.Row] = []
        /// How it ended: the first line of its last answer.
        var said: String?
        /// Its beginning isn't in `rows`.
        var cut = false
    }

    func read(_ run: EarlierRun) -> Read {
        let claude = (run.session.ai ?? .claude) == .claude
        let kept = run.transcript.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
        guard !Task.isCancelled, let path = kept ?? (claude ? ClaudeWatcher.transcript(run.session.sessionID, cwd: run.session.cwd)?.path : nil) else { return Read() }
        var window = TranscriptWindow(path: path)
        window.loadLatest()
        let rows = QuietChat.rows(window.conversation.turns)
        return Read(rows: rows, said: rows.last { !$0.turn.answer.isEmpty }.flatMap { EarlierRun.line($0.turn.answer) }, cut: window.hasEarlier)
    }
}
