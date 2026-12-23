import SwiftUI
import AtlastKit
import ShannonCore

/// Under what fills the context: what the session used so far.
struct SessionTotals: View {
    let agent: AgentSnapshot

    var body: some View {
        if let usage = agent.usage, usage.totalTokens > 0 {
            VStack(alignment: .leading, spacing: 6) {
                Text("This session so far").font(Look.labelStrong).foregroundStyle(.look(Look.muted)).padding(.bottom, 2)
                row("Written by Claude", TokenCount.short(usage.outputTokens), "Its answers and its thinking, in tokens")
                row("New input", TokenCount.short(usage.inputTokens), "Read for the first time, in tokens")
                row("Read again", TokenCount.short(usage.cacheReadTokens), "The conversation, reread from the cache on each turn, in tokens")
                row("Your messages", "\(usage.prompts)", "")
                if let turn = usage.lastTurnDuration {
                    row("Last answer took", Duration.seconds(turn).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)), "")
                }
                if let started = agent.startedAt {
                    // Not the conversation's own start, when an older one was picked up again.
                    row(agent.resumed ? "Picked up" : "Started", ClipEntry.age(of: started, now: .now), "")
                }
            }
        }
    }

    private func row(_ title: String, _ value: String, _ help: String) -> some View {
        HStack(spacing: 10) {
            Text(title).foregroundStyle(.look(Look.muted))
            Spacer(minLength: 8)
            Text(value).foregroundStyle(.look(Look.text)).monospacedDigit()
        }
        .font(Look.label)
        .help(help)
        .accessibilityElement(children: .combine)
    }
}

enum TokenCount {
    /// 260 → "260", 4_200 → "4.2k", 276_633 → "277k", 23_875_323 → "23.9M".
    static func short(_ n: Int) -> String {
        switch n {
        case ..<1_000: return "\(n)"
        case ..<10_000: return String(format: "%.1fk", Double(n) / 1_000)
        case ..<1_000_000: return "\(Int((Double(n) / 1_000).rounded()))k"
        default:
            let m = Double(n) / 1_000_000
            return m == m.rounded() ? "\(Int(m))M" : String(format: "%.1fM", m)
        }
    }
}

enum ModelName {
    /// "claude-opus-5-5" → "Opus 5.5", "claude-haiku-4-5-20251001" → "Haiku 4.5",
    /// "claude-sonnet-5" → "Sonnet 5". Anything else is shown as is.
    static func pretty(_ id: String) -> String {
        var parts = id.split(separator: "-").map(String.init)
        guard parts.first == "claude", parts.count >= 3 else { return id }
        parts.removeFirst()
        if let last = parts.last, last.count == 8, Int(last) != nil { parts.removeLast() } // date suffix
        let family = parts.removeFirst().capitalized
        guard !parts.isEmpty, parts.allSatisfy({ Int($0) != nil }) else { return id }
        return family + " " + parts.joined(separator: ".")
    }
}
