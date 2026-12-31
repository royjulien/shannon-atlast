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

enum ModelName {
    /// "claude-opus-5-5" → "Opus 5.5", "claude-haiku-4-5-20251001" → "Haiku 4.5",
    /// "claude-sonnet-5" → "Sonnet 5". Anything else is shown as is.
    static func pretty(_ id: String) -> String {
        let parts = id.split(separator: "-")
        guard parts.first == "claude", parts.count > 1 else { return id }
        let version = parts.dropFirst(2).prefix { $0.allSatisfy(\.isNumber) && $0.count < 8 } // not its date
        return parts[1].capitalized + (version.isEmpty ? "" : " " + version.joined(separator: "."))
    }
}
