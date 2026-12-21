import SwiftUI
import ShannonCore

/// Chat's version of the savvy-progress mod's band above Claude Code's prompt: the
/// flow's title, a bar of accepted tasks (handed out but not yet accepted, fainter), the
/// phase and count, and the crew size, which opens the agents strip. In the terminal the
/// mod draws its own band; Chat hides Claude Code's screen, so Shannon draws this one
/// from the transcript.
struct SavvyBand: View {
    let paneID: UUID
    let model: AppModel

    /// The mod's colors.
    static let accent = NSColor.themed(0x8F8CF4)
    static let done = NSColor.themed(0x5FBF8F)

    var body: some View {
        let agent = model.agents[paneID]
        if let flow = agent?.usage?.savvyFlow, model.dismissedSavvyFlows[paneID] != flow.title {
            let agents = AgentStrip.agents(of: agent)
            let running = agents.filter { $0.status == .running && SavvyFlow.isWorker($0.type) }.count
            let crew = agents.count + AgentStrip.planned(of: agent).count
            let color = Color(flow.isFinished ? Self.done : Self.accent)
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text("●").foregroundStyle(color)
                    Text(flow.title).foregroundStyle(Color(Theme.text)).lineLimit(1).truncationMode(.tail)
                }
                .layoutPriority(1) // its own width; the bar takes the rest
                bar(flow, running: running, color: color)
                Text(flow.label(running: running)).fontWeight(.bold).foregroundStyle(Color(Theme.text)).fixedSize()
                Text("\(Int((flow.ratio * 100).rounded()))%").foregroundStyle(Color(Theme.textMuted)).fixedSize()
                Button {
                    if model.collapsedAgentStrips.contains(paneID) || !model.showAgentStrip {
                        withAnimation(.snappy) {
                            if !model.showAgentStrip { model.showAgentStrip = true }
                            if model.collapsedAgentStrips.contains(paneID) { model.toggleAgentStrip(paneID) }
                        }
                    } else {
                        withAnimation(.snappy) { model.toggleAgentStrip(paneID) }
                    }
                } label: {
                    Text("×\(crew)").foregroundStyle(Color(Theme.claudeOrange)).fixedSize()
                }
                .buttonStyle(.pointer)
                .help("Show or fold the agents: running, finished and planned")
                Button { model.dismissedSavvyFlows[paneID] = flow.title } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color(Theme.textFaint))
                }
                .buttonStyle(.pointer)
                .help("Hide this flow's bar")
            }
            .font(Theme.reader(12))
            .padding(.horizontal, 20)
            .frame(height: 30)
            .overlay(alignment: .top) { Rectangle().fill(Color(Theme.hairline)).frame(height: 1) }
        }
    }

    /// Accepted tasks in full color; those handed to a worker but not accepted yet, fainter.
    private func bar(_ flow: SavvyFlow, running: Int, color: Color) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let handed = flow.total > 0 ? Double(min(flow.total, flow.done + running)) / Double(flow.total) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color(Theme.raised))
                Capsule().fill(color.opacity(0.3)).frame(width: w * handed)
                Capsule().fill(color).frame(width: w * flow.ratio)
            }
            .frame(height: 6)
            .frame(maxHeight: .infinity)
        }
        .frame(minWidth: 60, maxWidth: .infinity)
    }
}
