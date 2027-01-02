import SwiftUI
import AtlastKit
import ShannonCore

/// Under what fills the context: what the session used so far.
struct SessionTotals: View {
    let agent: AgentSnapshot

    var body: some View {
        if let usage = agent.usage, usage.tokens.total > 0 {
            VStack(alignment: .leading, spacing: 6) {
                Text("This session so far").font(Look.labelStrong).foregroundStyle(.look(Look.muted)).padding(.bottom, 2)
                row("Written by Claude", TokenCount.short(usage.tokens.output), "Its answers and its thinking, in tokens")
                row("New input", TokenCount.short(usage.tokens.input), "Read for the first time, in tokens")
                row("Read again", TokenCount.short(usage.tokens.cacheRead), "The conversation, reread from the cache on each turn, in tokens")
                row("Your messages", "\(usage.prompts)", "")
                if let turn = usage.lastTurnDuration {
                    row("Last answer took", Duration.seconds(turn).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)), "")
                }
                if let started = agent.startedAt {
                    // Not the conversation's own start, when an older one was picked up again.
                    row(agent.resumed ? "Picked up" : "Started", started.ago(), "")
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

/// Tokens as they're said: "260", "4.2k", "277k", "23.9M".
enum TokenCount {
    static func short(_ tokens: Int) -> String {
        if tokens < 1000 { return String(tokens) }
        let (amount, unit) = tokens < 1_000_000 ? (Double(tokens) / 1e3, "k") : (Double(tokens) / 1e6, "M")
        // A decimal says something of a few thousand, or of millions that aren't round.
        let whole = unit == "k" ? tokens >= 10_000 : amount == amount.rounded()
        return (whole ? String(Int(amount.rounded())) : String(format: "%.1f", amount)) + unit
    }
}

extension ModelChoice {
    /// A model's id as people say it: Opus 5.5 is `claude-opus-5-5`, with or without the day it came out at the end.
    /// Another maker's stays as it is.
    static func spoken(_ id: String) -> String {
        guard let parts = id.wholeMatch(of: /claude-([a-z]+)((?:-\d{1,3})*)(?:-.*)?/) else { return id }
        return ([parts.1.capitalized] + [parts.2.split(separator: "-").joined(separator: ".")].filter { !$0.isEmpty }).joined(separator: " ")
    }
}
