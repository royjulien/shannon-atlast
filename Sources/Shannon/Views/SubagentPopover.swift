import AtlastKit
import ShannonCore
import SwiftUI

/// What an agent does, from the file it writes as it goes. Read while someone looks.
@MainActor @Observable
final class AgentSteps {
    private(set) var done = SubagentActivity()
    /// Its file is there: a new agent takes a moment to have one, and Claude clears out the old ones.
    var found: Bool { file != nil }

    private var file: String?
    @ObservationIgnored private var tail = LineTail()
    @ObservationIgnored private let call: String
    @ObservationIgnored private let folder: URL

    /// `call`: the one that started it. `chat`: the conversation it was in, whose agents have a folder next to it.
    init(of call: String, startedIn chat: String) {
        self.call = call
        folder = URL(filePath: chat).deletingPathExtension().appending(path: "subagents")
    }

    /// What's been written since the last time.
    func read() {
        if file == nil { file = find() }
        guard let file else { return }
        tail.read(file, to: tail.offset + 8 << 20) { line, _ in done.ingest(line: line) }
    }

    /// Beside each agent's file, a small one says which call it's for: it's there from the start.
    private func find() -> String? {
        struct Label: Decodable { let toolUseId: String? }
        let ending = ".meta.json"
        let labels = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let mine = labels.first { file in
            file.lastPathComponent.hasSuffix(ending)
                && (try? JSONDecoder().decode(Label.self, from: Data(contentsOf: file)))?.toolUseId == call
        }
        guard let steps = mine.map({ $0.path.dropLast(ending.count) + ".jsonl" }), FileManager.default.fileExists(atPath: String(steps)) else { return nil }
        return String(steps)
    }
}

/// An agent's work, while its popover is open: what it does now, then every step and what it wrote, following the
/// newest.
struct SubagentPopover: View {
    let agent: ClaudeSubagent
    @State private var steps: AgentSteps

    init(agent: ClaudeSubagent, transcriptPath: String) {
        self.agent = agent
        _steps = State(initialValue: AgentSteps(of: agent.id, startedIn: transcriptPath))
    }

    private static let bottom = "bottom"
    private var running: Bool { agent.status == .running }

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
                        ForEach(Array(steps.done.entries.enumerated()), id: \.offset) { _, entry in AgentStep(entry: entry, live: running) }
                        Color.clear.frame(height: 1).id(Self.bottom)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                }
                .onChange(of: steps.done.entries.count) { _, _ in proxy.scrollTo(Self.bottom, anchor: .bottom) }
                .onAppear { proxy.scrollTo(Self.bottom, anchor: .bottom) }
            }
            .overlay {
                if !steps.found { Text(running ? "Its first steps show here soon." : "Its steps aren’t on this Mac any more.").font(Look.body).foregroundStyle(.look(Look.muted)) }
            }
        }
        .frame(width: 600, height: 400)
        .background(.look(Look.card))
        .task {
            // One that's done writes nothing more: read once, and that's all.
            while true {
                steps.read()
                if !running, steps.found { return }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    private var now: String {
        if agent.status == .failed { return "Failed" }
        if !running { return "Done" + (agent.duration.map { " in " + StepWords.time($0) } ?? "") }
        for case .tool(let use) in steps.done.entries.reversed() { return StepWords.doing(tool: use.name, use.summary) }
        return "Starting"
    }

    /// Its kind and its model, for who picks them.
    private var facts: String {
        [agent.type.flatMap { $0 == "general-purpose" ? nil : $0 }, steps.done.model.map(ModelChoice.spoken)].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Its task on a card, then what it wrote as it is, and what it did a line each.
private struct AgentStep: View {
    let entry: SubagentActivity.Entry
    let live: Bool

    var body: some View {
        switch entry {
        case .task(let words):
            say(Text(words)).lineLimit(8).padding(.horizontal, 12).padding(.vertical, 9)
                .background(.look(Look.raised), in: .rect(cornerRadius: Look.medium, style: .continuous))
        case .text(let words): say(Text(MarkdownView.inline(words)))
        case .tool(let use):
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        let ended = use.result != nil && !use.failed
                        Text(ended ? StepWords.did(tool: use.name, use.summary) : StepWords.doing(tool: use.name, use.summary))
                            .foregroundStyle(.look(Look.muted)).layoutPriority(1)
                        Text(use.summary).font(ToolKind(use.name) == .shell ? Look.code : Look.body).foregroundStyle(.look(Look.faint)).truncationMode(.middle)
                    }
                    .lineLimit(1)
                    // What came back is only worth the room when it says what went wrong.
                    if use.failed, let error = use.result { Text(error).foregroundStyle(.look(Look.danger)).lineLimit(3) }
                }
                .font(Look.body)
            } icon: { mark(use).frame(width: 14) }
                .labelStyle(StepLine())
        }
    }

    private func say(_ words: Text) -> some View { words.font(Look.body).foregroundStyle(.look(Look.text)).lineSpacing(3) }

    @ViewBuilder private func mark(_ use: SubagentActivity.ToolUse) -> some View {
        if use.result == nil {
            VoiceRing(mode: live ? .working : .quiet).frame(width: 12, height: 12)
        } else {
            Image(systemName: use.failed ? "xmark" : "checkmark").font(.system(size: 11, weight: .medium)).foregroundStyle(.look(use.failed ? Look.danger : Look.faint))
        }
    }

    private struct StepLine: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 8) { configuration.icon.alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }; configuration.title }
        }
    }
}
