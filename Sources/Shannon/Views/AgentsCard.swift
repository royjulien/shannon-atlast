import SwiftUI
import AtlastKit
import ShannonCore

/// What an AI started that works by itself: an agent, a command left running, a workflow or a monitor, or a task
/// planned for an agent.
enum Helper: Identifiable, Equatable {
    case agent(ClaudeSubagent)
    case shell(ClaudeShell)
    case task(ClaudeTask)
    case planned(Int, SavvyFlow.Task)

    enum State { case working, done, failed, planned }

    var id: String {
        switch self {
        case .agent(let a): a.id
        case .shell(let s): s.id
        case .task(let t): t.id
        case .planned(let number, _): "planned \(number)"
        }
    }

    var state: State {
        switch self {
        case .agent(let a): a.status == .running ? .working : a.status == .failed ? .failed : .done
        case .shell(let s): s.status == .running ? .working : s.status == .failed ? .failed : .done
        case .task(let t): t.running ? .working : .done
        case .planned: .planned
        }
    }

    /// The chat itself waits for it.
    var holdsChat: Bool { if case .agent(let a) = self { a.status == .running && !a.background } else { false } }

    /// All of a chat's: agents, tasks no agent has taken yet, commands (an agent's too), workflows and monitors.
    @MainActor static func all(in pane: UUID, _ model: AppModel) -> [Helper] {
        guard let usage = model.agents[pane]?.usage else { return [] }
        // Launched by this Claude, or finished before it: one it resumed over never reports back.
        let agents = usage.subagents.filter { !usage.isStale($0) }
        let planned = usage.savvyFlow.flatMap { $0.isFinished ? nil : $0.planned(started: agents.map(\.description)) } ?? []
        return agents.map(Helper.agent) + planned.map { .planned($0.number, $0.task) }
            + usage.shells.filter { !usage.isStale($0) }.map(Helper.shell) + (CommandWatch.shared.unlisted[pane] ?? []).map(Helper.shell)
            + usage.tasks.filter { $0.running && !usage.isStale($0) }.map(Helper.task)
    }

    /// "3 agents", "2 agents and 1 command".
    static func title(_ all: [Helper]) -> String {
        var agents = 0, commands = 0, workflows = 0, monitors = 0
        for helper in all {
            switch helper {
            case .agent, .planned: agents += 1
            case .shell: commands += 1
            case .task(let t): if t.kind == .workflow { workflows += 1 } else { monitors += 1 }
            }
        }
        let parts = [(agents, "agent"), (commands, "command"), (workflows, "workflow"), (monitors, "monitor")]
            .compactMap { $0.0 == 0 ? nil : "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return parts.count < 2 ? parts.first ?? "" : parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }

    /// "2 working, 1 done".
    static func tally(_ all: [Helper]) -> String {
        func n(_ state: State) -> Int { all.filter { $0.state == state }.count }
        return [(n(.working), "working"), (n(.done), "done"), (n(.failed), "failed"), (n(.planned), "planned")]
            .compactMap { $0.0 == 0 ? nil : "\($0.0) \($0.1)" }.joined(separator: ", ")
    }
}

/// At the end of a chat while its agents and commands work: one line each, with what it's doing now.
struct AgentsCard: View {
    let paneID: UUID
    let model: AppModel
    @State private var all = false
    private static let few = 6

    /// Shows while something works or is planned, and until the answer to what they found is in.
    static func shows(_ pane: UUID, _ model: AppModel) -> Bool {
        let helpers = Helper.all(in: pane, model), agent = model.agents[pane]
        if helpers.contains(where: { $0.state == .working || $0.state == .planned }) { return true }
        guard agent?.status == .busy, let asked = agent?.usage?.lastPromptAt else { return false }
        return helpers.contains { helper in
            switch helper {
            case .agent(let a): a.finishedAt.map { $0 > asked } == true
            case .shell(let s): s.finishedAt.map { $0 > asked } == true
            case .task, .planned: false
            }
        }
    }

    var body: some View {
        let agent = model.agents[paneID], helpers = Helper.all(in: paneID, model)
        let flow = agent?.usage?.savvyFlow.flatMap { model.dismissedSavvyFlows[paneID] == $0.title ? nil : $0 }
        // Those at work first, when there are too many to show.
        let shown = all || helpers.count <= Self.few + 1 ? helpers
            : Array((helpers.filter { $0.state == .working } + helpers.filter { $0.state != .working }).prefix(Self.few))
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(flow?.title ?? Helper.title(helpers)).foregroundStyle(.look(Look.muted)).lineLimit(1)
                Spacer(minLength: 8)
                Text(flow.map { $0.label(running: helpers.filter { $0.state == .working }.count) } ?? Helper.tally(helpers))
                    .foregroundStyle(.look(Look.muted)).monospacedDigit().fixedSize()
                if let flow { LookIcon("xmark", "Hide the plan", size: 11, box: 24) { model.dismissedSavvyFlows[paneID] = flow.title } }
            }
            .font(Theme.reader(13))
            .padding(.leading, 12)
            .padding(.trailing, flow == nil ? 12 : 6)
            .frame(minHeight: 36)
            if let flow { LookBar(flow.ratio).padding(.horizontal, 12).padding(.bottom, 10) }
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            ForEach(shown) { HelperRow(helper: $0, transcriptPath: agent?.transcriptPath, scale: ReaderZoom.shared.scale) }
            if shown.count < helpers.count {
                Button("Show all \(helpers.count)") { withAnimation(.snappy(duration: 0.2)) { all = true } }
                    .buttonStyle(.look(.quiet, height: 28)).padding(.horizontal, 2).frame(height: 36)
            }
        }
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
        .clipShape(RoundedRectangle(cornerRadius: Look.medium, style: .continuous))
    }
}

/// Under a terminal whose Claude started agents or commands: the same, side by side, wrapping to its width. The set
/// stays until Claude starts a new one after they all finished (`ClaudeUsage` clears it); a continued agent keeps
/// its place.
struct AgentStrip: View {
    let paneID: UUID
    let model: AppModel

    static let headerHeight: CGFloat = 32
    static let cardMinWidth: CGFloat = 240
    static let spacing: CGFloat = 6
    static let padding: CGFloat = 8
    /// Beyond this many rows of cards the grid scrolls.
    static let maxRows = 3

    /// The strip's height for `count` cards in a pane `width` wide (0 hides it).
    /// Mirrors the grid's adaptive columns, so AppKit can lay out the terminal above it.
    static func height(count: Int, width: CGFloat, collapsed: Bool) -> CGFloat {
        guard count > 0 else { return 0 }
        if collapsed { return headerHeight }
        let columns = max(1, Int((width - 2 * padding + spacing) / (cardMinWidth + spacing)))
        let rows = min(maxRows, (count + columns - 1) / columns)
        return headerHeight + CGFloat(rows) * HelperRow.height + CGFloat(rows - 1) * spacing + padding
    }

    var body: some View {
        let agent = model.agents[paneID], helpers = Helper.all(in: paneID, model)
        let collapsed = model.collapsedAgentStrips.contains(paneID)
        VStack(spacing: 0) {
            Button { withAnimation(.snappy) { model.toggleAgentStrip(paneID) } } label: {
                HStack(spacing: 10) {
                    Text(Helper.title(helpers)).font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                    Text(Helper.tally(helpers)).foregroundStyle(.look(Look.muted))
                    Spacer()
                    Image(systemName: collapsed ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(.look(Look.muted))
                }
                .font(Look.body)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: Self.headerHeight)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .help(collapsed ? "Show each of them" : "Hide them")
            if !collapsed {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cardMinWidth), spacing: Self.spacing)], spacing: Self.spacing) {
                        ForEach(helpers) { helper in
                            HelperRow(helper: helper, transcriptPath: agent?.transcriptPath)
                                .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)))
                                .clipShape(RoundedRectangle(cornerRadius: Look.small, style: .continuous))
                        }
                    }
                    .padding(.horizontal, Self.padding)
                    .padding(.bottom, Self.padding)
                }
                .scrollIndicators(.automatic)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.look(Look.card))
        .overlay(alignment: .top) { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }
    }
}

/// One of them: how it goes, its name, what it does now or what it came back with, and for how long. A click shows
/// its work.
struct HelperRow: View {
    let helper: Helper
    let transcriptPath: String?
    var scale: CGFloat = 1
    static let height: CGFloat = 48
    /// You stopped it, and it isn't gone yet.
    @State private var stopping = false

    @State private var feed: SubagentFeed?
    @State private var output: ShellOutput?
    @State private var hovering = false
    @State private var open = false

    var body: some View {
        HStack(spacing: 0) {
            row
            if case .shell(let shell) = helper, shell.status == .running {
                LookIcon("stop.fill", "Stop this command", size: 11) { stop(shell) }.disabled(stopping).padding(.trailing, 8)
            }
        }
        .background(.look(Look.on).opacity(hovering && opens ? 1 : 0))
        .onHover { hovering = $0 }
    }

    private func stop(_ shell: ClaudeShell) {
        stopping = true
        CommandWatch.shared.stop(shell)
        Task { try? await Task.sleep(for: .seconds(6)); stopping = false }
    }

    private var row: some View {
        Button { open = true } label: {
            HStack(spacing: 11) {
                mark.frame(width: 14 * scale)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(font(.semibold)).foregroundStyle(.look(helper.state == .planned ? Look.muted : Look.text)).truncationMode(.tail)
                    Text(detail).font(font()).foregroundStyle(.look(helper.state == .failed ? Look.danger : Look.muted)).truncationMode(.tail)
                }
                .lineLimit(1)
                Spacer(minLength: 6)
                time.font(font()).foregroundStyle(.look(Look.faint)).monospacedDigit().fixedSize()
            }
            .padding(.horizontal, 12)
            .frame(height: Self.height * scale)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .disabled(!opens)
        .help(help)
        .accessibilityElement(children: .combine)
        .popover(isPresented: $open, arrowEdge: .top) {
            switch helper {
            case .agent(let agent): if let transcriptPath { SubagentPopover(agent: agent, transcriptPath: transcriptPath) }
            case .shell(let shell): if let output { ShellPopover(shell: shell, output: output, stopping: stopping) { stop(shell) } }
            case .task, .planned: EmptyView()
            }
        }
        // Follows its own file once a second while it works, for "what now", and once more when it ends.
        .task(id: "\(helper.state)\(outputFile ?? "")") {
            if feed == nil, case .agent(let agent) = helper, let transcriptPath { feed = SubagentFeed(transcriptPath: transcriptPath, toolUseID: agent.id) }
            if case .shell(let shell) = helper, output == nil || output?.path != shell.outputFile { output = ShellOutput(path: shell.outputFile) }
            guard feed != nil || output != nil else { return }
            repeat {
                feed?.poll()
                output?.poll()
                try? await Task.sleep(for: .seconds(1))
            } while !Task.isCancelled && helper.state == .working
        }
    }

    private func font(_ weight: Font.Weight = .regular) -> Font { .system(size: 13 * scale, weight: weight) }

    private var outputFile: String? { if case .shell(let shell) = helper { shell.outputFile } else { nil } }
    private var opens: Bool {
        switch helper {
        case .agent: transcriptPath != nil
        case .shell: true
        case .task, .planned: false
        }
    }

    private var help: String {
        switch helper {
        case .agent: "See its work"
        case .shell(let shell): shell.command
        case .task: ""
        case .planned: "Planned, not started yet"
        }
    }

    private var name: String {
        switch helper {
        case .agent(let a): a.description
        case .shell(let s): s.description
        case .task(let t): t.kind == .workflow ? "A workflow" : "A monitor"
        case .planned(_, let task): task.title
        }
    }

    @ViewBuilder private var mark: some View {
        switch helper.state {
        case .working: VoiceRing(mode: helper.holdsChat ? .working : .background).frame(width: 14 * scale, height: 14 * scale)
        case .done: Image(systemName: "checkmark").font(font(.medium)).foregroundStyle(.look(Look.muted))
        case .failed: Image(systemName: "xmark").font(font(.medium)).foregroundStyle(.look(Look.danger))
        case .planned: Image(systemName: "clock").font(font()).foregroundStyle(.look(Look.faint))
        }
    }

    @ViewBuilder private var time: some View {
        let (start, took): (Date?, TimeInterval?) = switch helper {
        case .agent(let a): (a.resumedAt ?? a.startedAt, a.duration)
        case .shell(let s): (s.startedAt, s.duration)
        case .task(let t): (t.startedAt, nil)
        case .planned: (nil, nil)
        }
        if helper.state == .working, let start {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in Text(StepWords.clock(ctx.date.timeIntervalSince(start))) }
        } else if let took { Text(StepWords.clock(took)) }
    }

    /// Working: what it does now. Done: what it came back with.
    private var detail: String {
        switch helper {
        case .agent(let agent):
            if agent.status == .running {
                if let step = feed?.activity.step { return [step.note, step.total > 0 ? "step \(step.done) of \(step.total)" : nil].compactMap { $0 }.joined(separator: ", ") }
                for case .tool(_, let name, let summary, _, _) in (feed?.activity.entries ?? []).reversed() { return StepWords.doing(tool: name, summary) }
                return agent.resumedAt != nil ? "Going on" : "Starting"
            }
            for case .text(let text) in (feed?.activity.entries ?? []).reversed() {
                if let line = text.split(whereSeparator: \.isNewline).lazy.map({ String(MarkdownView.inline(String($0)).characters).trimmingCharacters(in: CharacterSet(charactersIn: "#*- ")) }).first(where: { !$0.isEmpty }) {
                    return agent.status == .failed ? "Failed: " + line : line
                }
            }
            return agent.status == .failed ? "Failed" : "Done"
        case .shell(let shell):
            if stopping, shell.status == .running { return "Stopping" }
            if shell.status == .running, let stuck = CommandWatch.shared.stuck.values.first(where: { $0.shell.id == shell.id }) { return "Looks stuck. Quiet for \(QuietCommands.words(stuck.quiet))" }
            let line = output?.last ?? (shell.description == shell.command ? nil : shell.command)
            let end: String? = switch shell.status {
            case .running, .completed: nil
            case .stopped: "Stopped"
            case .failed: shell.exit.map { "Failed, \($0)" } ?? "Failed"
            }
            return [end, line].compactMap { $0 }.joined(separator: ": ")
        case .task(let task): return task.kind == .workflow ? "Runs agents of its own" : "Waits for something to happen"
        case .planned(_, let task): return task.after.isEmpty ? "Not started yet" : "Waits for step " + task.after.map(String.init).joined(separator: " and ")
        }
    }
}
