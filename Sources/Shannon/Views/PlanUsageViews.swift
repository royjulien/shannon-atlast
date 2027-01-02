import SwiftUI
import AtlastKit
import ShannonCore

/// Under the message field: how much of the plan this chat runs on is used. Quiet while there's plenty, yellow
/// when it's running low, red once it's used up, saying whether you now pay. Click it for all of it.
struct PlanUsageLine: View {
    let ai: AIProvider
    let modelName: String?
    let working: Bool
    @AppStorage(PlanWatch.shownKey) private var shown = true
    @State private var open = false
    @State private var hovering = false
    @State private var now = Date()

    var body: some View {
        // Grok's is only asked in its plan's window: here it would get old.
        let line = shown && ai != .grok ? PlanWatch.shared.usage[ai]?.line(model: modelName, now: now) : nil
        ZStack {
            if let line {
                Button { open.toggle() } label: {
                    ViewThatFits(in: .horizontal) {
                        Text(line.text)
                        Text(line.medium)
                        Text(line.short)
                    }
                    .foregroundStyle(.look(line.level.color ?? (hovering ? Look.text : Look.muted)))
                    .contentShape(.rect)
                }
                .buttonStyle(.pointer)
                .onHover { hovering = $0 }
                .help("How much of your \(ai.name) plan is used, and whether you pay past it")
                .popover(isPresented: $open, arrowEdge: .top) { PlanUsageDetails(ai: ai) { open = false } }
            }
        }
        .task(id: "\(ai.rawValue) \(working) \(shown)") {
            guard shown else { return }
            // An answer just ended: that's when it changed.
            if ai == .claude, !working { PlanWatch.shared.refresh(ifOlderThan: 120) }
            while !Task.isCancelled {
                now = Date()
                if ai == .claude { PlanWatch.shared.look(working: working) }
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

/// The plan an AI runs on: what it's called and whose it is, every limit, what happens past them, and the company's own
/// page to change it. Shannon only opens that page, in the profile you say: the AI is signed in on its own, and may be
/// someone else there.
struct PlanUsageDetails: View {
    let ai: AIProvider
    let close: () -> Void
    /// Where you last opened this AI's page.
    @AppStorage private var picked: String?

    init(ai: AIProvider, close: @escaping () -> Void) {
        self.ai = ai; self.close = close
        _picked = AppStorage("planProfile.\(ai.rawValue)")
    }

    var body: some View {
        let watch = PlanWatch.shared, usage = watch.usage[ai], now = Date()
        let plan = watch.plans[ai] ?? AIPlan(name: nil, email: ai == .claude ? ClaudeAccount.shared.status?.email : nil)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Your \(ai.name) plan").title(Look.dialog).foregroundStyle(.look(Look.text))
                Spacer(minLength: 0)
                if let at = usage?.at { Text("As of \(at.formatted(date: .omitted, time: .shortened))").font(Look.label).foregroundStyle(.look(Look.faint)) }
            }
            if plan.name != nil || plan.email != nil {
                VStack(alignment: .leading, spacing: 1) {
                    if let name = plan.name { Text(name).font(Look.bodyStrong).foregroundStyle(.look(Look.text)) }
                    if let email = plan.email { Text(email).font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(1).truncationMode(.middle).help(email) }
                }
                .accessibilityElement(children: .combine)
            }
            if usage?.current(now: now).isEmpty ?? true {
                note(ai == .antigravity ? "Antigravity doesn’t tell Shannon how much is used. Type /usage in its terminal to see it."
                    : "\(ai.name) hasn’t said how much is used yet.")
            } else {
                PlanLimitBars(ai: ai)
            }
            if let outlook = usage?.outlook(now: now) { note(outlook) }
            if let credits = usage?.credits {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text("Paid credits").foregroundStyle(.look(Look.muted))
                        Spacer(minLength: 8)
                        Text(Self.words(ai, credits)).fontWeight(.medium).foregroundStyle(.look(Look.text))
                    }
                    .accessibilityElement(children: .combine)
                    note(Self.after(ai, credits))
                    if let page = Self.page(ai) { LookLink("Change paid credits", font: Look.label) { go(page) } }
                }
            }
            Rectangle().fill(.look(Look.hairline)).frame(height: 1)
            note(plan.how(ai))
            if case .store = plan.kind {} else if let page = AIPlan.page(ai, free: plan.kind == .free) {
                if AtlastHost.profiles.count > 1 {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Text("Opens in").foregroundStyle(.look(Look.muted))
                            Spacer(minLength: 8)
                            LookPick("Opens in", AtlastHost.profiles.map { (value: $0.id, title: $0.name) }, selection: Binding(get: { profile }, set: { picked = $0 }))
                        }
                        note(plan.email.map { "Pick the profile where you’re signed in as \($0)." }
                            ?? (ai == .antigravity ? "Pick the profile with the same Google account." : "Pick the profile you use \(ai.name) in."))
                    }
                }
                Button("Open \(AIPlan.site(ai))") { go(page) }.buttonStyle(.look(.plain))
            }
        }
        .font(Look.body)
        .padding(16)
        .frame(width: 320)
        .background(.look(Look.card))
        .onAppear {
            if ai == .claude { PlanWatch.shared.refresh(ifOlderThan: 30) }
            PlanWatch.shared.refreshPlan(ai, ifOlderThan: 30)
        }
    }

    /// The one you picked before, if it's still there; else this window's.
    private var profile: String {
        let all = AtlastHost.profiles.map(\.id)
        return [picked, WebBrowser.profileHere].compactMap(\.self).first(where: all.contains) ?? all.first ?? ""
    }

    private func go(_ page: URL) {
        close()
        SettingsPanel.shared.close()
        WebBrowser.open(page, inProfile: profile)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
    }

    static func words(_ ai: AIProvider, _ credits: PlanUsage.Credits) -> String {
        guard credits.on else { return ai == .claude ? "Off" : "None" }
        guard let spent = credits.spent else { return "On" }
        return credits.cap.map { "\(spent) of \($0) this month" } ?? "\(spent) this month"
    }

    static func after(_ ai: AIProvider, _ credits: PlanUsage.Credits) -> String {
        switch (credits.on, ai) {
        case (true, .claude): "Claude goes on with these once a limit is reached, and uses them for fast mode."
        case (true, _): "\(ai.name) goes on with these once a limit is reached."
        case (false, .claude): "Once a limit is reached, Claude stops until it resets. Nothing extra is charged."
        case (false, _): "Once a limit is reached, \(ai.name) stops until it resets."
        }
    }

    static func page(_ ai: AIProvider) -> URL? {
        switch ai {
        case .claude: URL(string: "https://claude.ai/settings/usage")
        case .openai: URL(string: "https://chatgpt.com/codex/settings/usage")
        default: nil
        }
    }
}

/// The plan's limits, one bar each.
struct PlanLimitBars: View {
    let ai: AIProvider

    var body: some View {
        let now = Date()
        ForEach(Array((PlanWatch.shared.usage[ai]?.current(now: now) ?? []).enumerated()), id: \.offset) { _, limit in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(limit.title).foregroundStyle(.look(Look.text))
                    Text("\(Int(limit.percent.rounded(.down)))%").foregroundStyle(.look(Look.muted)).monospacedDigit()
                    Spacer(minLength: 8)
                    if let resets = limit.resetsAt { Text("resets " + PlanUsage.when(resets, now: now)).foregroundStyle(.look(Look.muted)).lineLimit(1) }
                }
                .font(Look.body)
                LookBar(limit.percent / 100, height: 6, fill: limit.level.color ?? Look.text)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

extension PlanUsage.Limit.Level {
    /// Nil while there's nothing to notice.
    var color: NSColor? {
        switch self {
        case .normal: nil
        case .warning: Look.needsYou
        case .critical: Look.danger
        }
    }
}
