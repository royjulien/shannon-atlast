import SwiftUI
import AtlastKit
import ShannonCore

/// Follows one subagent's transcript while its popover is open. The file is found
/// through the `.meta.json` Claude writes next to it, which names the Agent tool
/// call that started it, so a subagent can be found while it's still running.
@MainActor
@Observable
final class SubagentFeed {
    private(set) var activity = SubagentActivity()
    private(set) var found = false

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let toolUseID: String
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var offset: UInt64 = 0
    @ObservationIgnored private var partial = Data()

    /// `transcriptPath` is the session's; its subagents live in `<session>/subagents/`.
    init(transcriptPath: String, toolUseID: String) {
        directory = URL(fileURLWithPath: transcriptPath).deletingPathExtension().appendingPathComponent("subagents")
        self.toolUseID = toolUseID
    }

    /// Reads what's new since the last call. Cheap: only appended bytes are read.
    func poll() {
        if url == nil { url = locate() }
        guard let url, let h = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? h.close() }
        found = true
        let size = (try? h.seekToEnd()) ?? 0
        guard size > offset else { return }
        try? h.seek(toOffset: offset)
        let data = (try? h.read(upToCount: Int(min(size - offset, 8 * 1024 * 1024)))) ?? Data()
        offset += UInt64(data.count)
        var buffer = partial + data
        guard let last = buffer.lastIndex(of: UInt8(ascii: "\n")) else { partial = buffer; return }
        partial = buffer[(last + 1)...]
        buffer = buffer[..<last]
        for line in buffer.split(separator: UInt8(ascii: "\n")) {
            if let s = TranscriptLine.text(line) { activity.ingest(line: s) }
        }
    }

    private func locate() -> URL? {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return nil }
        for name in names where name.hasSuffix(".meta.json") {
            let meta = directory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: meta),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  obj["toolUseId"] as? String == toolUseID else { continue }
            let transcript = directory.appendingPathComponent(String(name.dropLast(".meta.json".count)) + ".jsonl")
            return fm.fileExists(atPath: transcript.path) ? transcript : nil
        }
        return nil
    }
}

/// An agent's work, while its popover is open: what it does now, then every step and what it wrote, following the
/// newest.
struct SubagentPopover: View {
    let agent: ClaudeSubagent
    let stale: Bool
    @State private var feed: SubagentFeed

    init(agent: ClaudeSubagent, stale: Bool, transcriptPath: String) {
        self.agent = agent
        self.stale = stale
        _feed = State(initialValue: SubagentFeed(transcriptPath: transcriptPath, toolUseID: agent.id))
    }

    private static let bottom = "bottom"
    private var running: Bool { agent.status == .running && !stale }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                VoiceRing(mode: !running ? .quiet : agent.background ? .background : .working).frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.description).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Text(now).font(Look.body).foregroundStyle(.look(agent.status == .failed ? Look.danger : Look.muted)).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 12)
                Text(facts).font(Look.label).foregroundStyle(.look(Look.faint)).lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(feed.activity.entries.enumerated()), id: \.offset) { _, entry in EntryView(entry: entry, live: running) }
                        Color.clear.frame(height: 1).id(Self.bottom)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                }
                .onChange(of: feed.activity.entries.count) { _, _ in proxy.scrollTo(Self.bottom, anchor: .bottom) }
                .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            }
            .overlay {
                if !feed.found { Text(running ? "Its first steps show here soon." : "Its steps aren’t on this Mac any more.").font(Look.body).foregroundStyle(.look(Look.muted)) }
            }
        }
        .frame(width: 600, height: 400)
        .background(.look(Look.card))
        // Reads new lines once a second, only while the popover is open.
        .task {
            while !Task.isCancelled {
                feed.poll()
                if agent.status != .running || stale, feed.found { break } // finished: nothing more will come
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var now: String {
        if agent.status == .failed { return "Failed" }
        if !running { return "Done" + (agent.duration.map { " in " + StepWords.time($0) } ?? "") }
        for case .tool(_, let name, let summary, _, _) in feed.activity.entries.reversed() { return StepWords.doing(tool: name, summary) }
        return "Starting"
    }

    /// Its kind and its model, for who picks them.
    private var facts: String {
        [agent.type.flatMap { $0 == "general-purpose" ? nil : $0 }, feed.activity.model.map(ModelName.pretty)].compactMap { $0 }.joined(separator: ", ")
    }
}

private struct EntryView: View {
    let entry: SubagentActivity.Entry
    let live: Bool

    var body: some View {
        switch entry {
        case .task(let text):
            Text(text).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(8).lineSpacing(3)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
        case .text(let text):
            Text(MarkdownView.inline(text)).font(Look.body).foregroundStyle(.look(Look.text)).lineSpacing(3)
        case .tool(_, let name, let summary, let result, let isError):
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Group {
                        if result == nil, live { VoiceRing(mode: .working).frame(width: 12, height: 12) }
                        else if result == nil { VoiceRing(mode: .quiet).frame(width: 12, height: 12) }
                        else { Image(systemName: isError ? "xmark" : "checkmark").font(.system(size: 11, weight: .medium)).foregroundStyle(.look(isError ? Look.danger : Look.faint)) }
                    }
                    .frame(width: 14)
                    Text(result == nil || isError ? StepWords.doing(tool: name, summary) : StepWords.did(tool: name, summary)).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1).layoutPriority(1)
                    Text(summary).font(ToolKind(name) == .shell ? Look.code : Look.body).foregroundStyle(.look(Look.faint)).lineLimit(1).truncationMode(.middle)
                }
                if isError, let result { Text(result).font(Look.body).foregroundStyle(.look(Look.danger)).lineLimit(3).padding(.leading, 22) }
            }
        }
    }
}
