import SwiftUI
import AtlastKit
import ShannonCore

/// Under a pane whose Claude started subagents or background shells: one card each,
/// side by side, wrapping to the pane's width. The set stays until Claude starts a new one after
/// they all finished (`ClaudeUsage` clears it); a continued agent keeps its card.
struct AgentStrip: View {
    let paneID: UUID
    let model: AppModel

    static let headerHeight: CGFloat = 24
    static let cardHeight: CGFloat = 48
    static let cardMinWidth: CGFloat = 230
    static let spacing: CGFloat = 6
    static let padding: CGFloat = 8
    /// Beyond this many rows of cards the grid scrolls.
    static let maxRows = 3

    /// The agents to show: launched by this Claude process, or finished before it.
    static func agents(of agent: AgentSnapshot?) -> [ClaudeSubagent] {
        guard let usage = agent?.usage else { return [] }
        return usage.subagents.filter { !usage.isStale($0) }
    }

    /// Its background shells, the same way.
    static func shells(of agent: AgentSnapshot?) -> [ClaudeShell] {
        guard let usage = agent?.usage else { return [] }
        return usage.shells.filter { !usage.isStale($0) }
    }

    /// The savvy-progress flow's tasks no agent has taken yet; none once the flow is done.
    static func planned(of agent: AgentSnapshot?) -> [(number: Int, task: SavvyFlow.Task)] {
        guard let flow = agent?.usage?.savvyFlow, !flow.isFinished else { return [] }
        return flow.planned(started: agents(of: agent).map(\.description))
    }

    /// Cards to show: agents, planned tasks and shells.
    static func count(of agent: AgentSnapshot?) -> Int {
        agents(of: agent).count + planned(of: agent).count + shells(of: agent).count
    }

    /// The strip's height for `count` cards in a pane `width` wide (0 hides it).
    /// Mirrors the grid's adaptive columns, so AppKit can lay out the terminal above it.
    static func height(count: Int, width: CGFloat, collapsed: Bool) -> CGFloat {
        guard count > 0 else { return 0 }
        if collapsed { return headerHeight }
        let columns = max(1, Int((width - 2 * padding + spacing) / (cardMinWidth + spacing)))
        let rows = min(maxRows, (count + columns - 1) / columns)
        return headerHeight + CGFloat(rows) * cardHeight + CGFloat(rows - 1) * spacing + padding
    }

    var body: some View {
        let agent = model.agents[paneID]
        let agents = Self.agents(of: agent)
        let shells = Self.shells(of: agent)
        let planned = Self.planned(of: agent)
        let collapsed = model.collapsedAgentStrips.contains(paneID)
        VStack(spacing: 0) {
            header(agents, shells, planned: planned.count, collapsed: collapsed)
            if !collapsed {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cardMinWidth), spacing: Self.spacing)],
                              spacing: Self.spacing) {
                        ForEach(agents) { a in
                            AgentCard(agent: a, transcriptPath: agent?.transcriptPath)
                        }
                        ForEach(planned, id: \.number) { PlannedCard(number: $0.number, task: $0.task) }
                        ForEach(shells) { ShellCard(shell: $0) }
                    }
                    .padding(.horizontal, Self.padding)
                    .padding(.bottom, Self.padding)
                }
                .scrollIndicators(.automatic)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(Theme.raisedHover))
        .overlay(alignment: .top) { Rectangle().fill(Color(Theme.hairline)).frame(height: 1) }
    }

    private func header(_ agents: [ClaudeSubagent], _ shells: [ClaudeShell], planned: Int, collapsed: Bool) -> some View {
        let running = agents.filter { $0.status == .running }.count + shells.filter { $0.status == .running }.count
        let done = agents.filter { $0.status == .completed }.count + shells.filter { $0.status == .completed || $0.status == .stopped }.count
        let failed = agents.filter { $0.status == .failed }.count + shells.filter { $0.status == .failed }.count
        // Orange only for agents the chat itself waits for; what runs beside it is green, as its O is.
        let held = agents.contains { $0.status == .running && !$0.background }
        let title = shells.isEmpty ? "Agents" : agents.isEmpty ? "Shells" : "Agents & shells"
        return Button {
            withAnimation(.snappy) { model.toggleAgentStrip(paneID) }
        } label: {
            HStack(spacing: 8) {
                Text(title).font(Theme.ui(12, .semibold)).foregroundStyle(Color(Theme.textMuted))
                if running > 0 {
                    Text("\(running) running").foregroundStyle(.look(held ? Look.claude : Look.running))
                }
                if done > 0 { Text("\(done) done").foregroundStyle(Color(Theme.textFaint)) }
                if failed > 0 { Text("\(failed) failed").foregroundStyle(Color(NSColor.themed(0xFF7B72))) }
                if planned > 0 { Text("\(planned) planned").foregroundStyle(Color(Theme.textFaint)) }
                Spacer()
                Image(systemName: collapsed ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color(Theme.textFaint))
            }
            .font(Theme.ui(12))
            .padding(.horizontal, 10)
            .frame(height: Self.headerHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pointer)
        .help(collapsed ? "Show the cards" : "Collapse the cards")
    }
}

private struct AgentCard: View {
    let agent: ClaudeSubagent
    let transcriptPath: String?
    @State private var feed: SubagentFeed?
    @State private var hovering = false
    @State private var showActivity = false

    init(agent: ClaudeSubagent, transcriptPath: String?) {
        self.agent = agent
        self.transcriptPath = transcriptPath
        _feed = State(initialValue: transcriptPath.map { SubagentFeed(transcriptPath: $0, toolUseID: agent.id) })
    }

    private var running: Bool { agent.status == .running }

    var body: some View {
        HStack(spacing: 0) {
            // The agent's type, as a colored edge.
            Rectangle().fill(AgentStyle.color(forType: agent.type)).frame(width: 3)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    statusDot
                    Text(agent.description)
                        .font(Theme.ui(12, .medium))
                        .foregroundStyle(Color(running ? Theme.text : Theme.textMuted))
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 4)
                    time.font(Theme.ui(12)).foregroundStyle(Color(Theme.textMuted)).monospacedDigit()
                }
                HStack(spacing: 6) {
                    Text(AgentStyle.typeLabel(agent.type))
                        .font(Theme.ui(12, .semibold))
                        .foregroundStyle(AgentStyle.color(forType: agent.type))
                    Text(detail)
                        .font(Theme.ui(12))
                        .foregroundStyle(Color(Theme.textFaint))
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(height: AgentStrip.cardHeight)
        .overlay(alignment: .bottomLeading) {
            // Its own steps, as it reported them to savvy-progress.
            if let step = feed?.activity.step, step.total > 0 {
                GeometryReader { geo in
                    Rectangle().fill(Color(running ? SavvyBand.accent : SavvyBand.done))
                        .frame(width: geo.size.width * CGFloat(step.done) / CGFloat(step.total), height: 2)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .background(Color(hovering ? Theme.raised : Theme.raisedHover))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Color(Theme.hairline)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if transcriptPath != nil { showActivity = true } }
        .handCursor()
        .help("Click to see what this agent is doing")
        .popover(isPresented: $showActivity, arrowEdge: .top) {
            if let transcriptPath {
                SubagentPopover(agent: agent, stale: false, transcriptPath: transcriptPath)
            }
        }
        // Follows the agent's own transcript once a second while it runs, for "what now".
        .task(id: agent.status) {
            feed?.poll() // a finished one too, for its last step report
            while !Task.isCancelled, running {
                feed?.poll()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder private var statusDot: some View {
        switch agent.status {
        case .running:
            VoiceRing(mode: agent.background ? .background : .working).frame(width: 11, height: 11)
        case .completed:
            // Done and idle: the grey O, so only agents still at work draw the eye.
            VoiceRing(mode: .quiet).frame(width: 11, height: 11)
        case .failed:
            Circle().fill(Color(NSColor.themed(0xFF7B72))).frame(width: 7, height: 7)
        }
    }

    @ViewBuilder private var time: some View {
        if running {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                if let start = agent.resumedAt ?? agent.startedAt {
                    Text(AgentStyle.clock(ctx.date.timeIntervalSince(start)))
                }
            }
        } else if let d = agent.duration {
            Text(AgentStyle.clock(d))
        }
    }

    /// Running: its step (if it reports them) or its latest tool call. Finished: what it cost.
    private var detail: String {
        if running, let step = feed?.activity.step {
            let count = step.total > 0 ? "step \(step.done)/\(step.total)" : "step \(step.done)"
            return [count, step.note].compactMap { $0 }.joined(separator: " · ")
        }
        if running {
            if let now = latestTool { return "\(now.name) \(now.summary)" }
            return agent.resumedAt != nil ? "continuing…" : "starting…"
        }
        // Done needs no word: the grey dot says it, and the card is narrow.
        let parts = [agent.status == .failed ? "failed" : nil,
                     agent.toolUses.map { "\($0) tools" },
                     agent.totalTokens.map { AgentStyle.tokens($0) }].compactMap { $0 }
        return parts.joined(separator: " · ")
    }

    private var latestTool: (name: String, summary: String)? {
        for entry in (feed?.activity.entries ?? []).reversed() {
            if case .tool(_, let name, let summary, _, _) = entry { return (name, summary) }
        }
        return nil
    }
}

/// A task savvy-flow planned that no agent has taken yet: faint, with what it waits for.
private struct PlannedCard: View {
    let number: Int
    let task: SavvyFlow.Task

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("◷").foregroundStyle(Color(Theme.textFaint))
                Text(task.title)
                    .font(Theme.ui(12, .medium))
                    .foregroundStyle(Color(Theme.textMuted))
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Text("#\(number)").font(Theme.ui(12)).foregroundStyle(Color(Theme.textFaint))
            }
            Text((["planned", task.tier.isEmpty ? nil : task.tier,
                   task.after.isEmpty ? nil : "after " + task.after.map(String.init).joined(separator: ", ")] as [String?])
                .compactMap { $0 }.joined(separator: " · "))
                .font(Theme.ui(12))
                .foregroundStyle(Color(Theme.textFaint))
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .frame(height: AgentStrip.cardHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .strokeBorder(Color(Theme.hairline), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
        .help("Planned by savvy-flow, not started yet")
    }
}

enum AgentStyle {
    /// One color per agent type, from the terminal palette.
    static func color(forType type: String?) -> Color {
        let hex: UInt32 = switch type ?? "general-purpose" {
        case "general-purpose": 0x76E3EA
        case "Explore": 0xD2A8FF
        case "Plan": 0xE3B341
        // A stable pick (String.hashValue changes every launch).
        default: [0x79C0FF, 0xFFA198, 0xA6F3B4, 0xF2CC60, 0xE2C5FF][(type ?? "").unicodeScalars.reduce(0) { $0 + Int($1.value) } % 5]
        }
        return Color(NSColor.themed(hex))
    }

    static func typeLabel(_ type: String?) -> String {
        guard let type, type != "general-purpose" else { return "general" }
        return type
    }

    /// "8s", "1:05", "1:02:10".
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return String(format: "%d:%02d", s / 60, s % 60) }
        return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    static func tokens(_ n: Int) -> String {
        n >= 1000 ? "\(n / 1000)k tok" : "\(n) tok"
    }
}
