import SwiftUI
import AtlastKit
import ShannonCore

/// In the message field: a ring for how much of its memory the AI has used, and which model answers, how hard it
/// thinks. Click it for all of it (SessionCard).
struct SessionMeter: View {
    let paneID: UUID
    let model: AppModel
    /// The two over each other, where there's little room next to each other.
    var short = false

    @State private var info: StatusLineInfo?
    @State private var hovering = false

    var body: some View {
        let agent = model.agents[paneID]
        let inCloud = model.cloud(paneID) != nil
        let percent = Self.used(agent, info)
        let name = model.modelName(ofPane: paneID, reported: info?.model)
        let (efforts, level) = model.efforts(ofPane: paneID, info: info)
        let effort = name == nil || inCloud ? nil : level.map { level in (level, efforts.first { $0.id == level }?.name ?? ModelChoice.effortName(level)) }
        let words = short ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 6))
        Button { model.sessionCard = paneID } label: {
            HStack(spacing: short ? 4 : 8) {
                if inCloud { Image(systemName: "cloud").font(.system(size: 12, weight: .medium)).foregroundStyle(.look(Look.muted)).frame(width: 16, height: 16) }
                else { ContextRing(percent: percent ?? 0) }
                if let name {
                    words {
                        Text(name).foregroundStyle(.look(hovering ? Look.text : Look.muted))
                        if let effort { Text(effort.1).foregroundStyle(Look.effort(effort.0)) }
                    }
                    .font(short ? .system(size: 11, weight: .medium) : Look.bodyOn).lineLimit(1).fixedSize()
                }
            }
            .padding(.horizontal, short ? 3 : 8)
            .frame(height: Look.target)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(hovering ? 1 : 0))
            .frame(height: Composer.row)
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help(inCloud ? "Runs in \(name ?? "Claude")’s cloud" : [name.map { "Model: \($0)" + (effort.map { ", \($0.1.lowercased()) effort" } ?? "") },
               percent.map { "\(Int($0.rounded()))% of its memory used" }].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityLabel(inCloud ? "Runs in \(name ?? "Claude")’s cloud" : "Model: \(name ?? "unknown"), \(effort.map { "\($0.1.lowercased()) effort, " } ?? "")\(Int((percent ?? 0).rounded()))% of its memory used")
        .modifier(FollowStatus(session: agent?.sessionID, info: $info))
    }

    /// How full its context is, live from what Claude hands the status line, else from the transcript.
    static func used(_ agent: AgentSnapshot?, _ info: StatusLineInfo?) -> Double? {
        info?.contextPercent ?? agent?.usage.map { Double($0.contextTokens) * 100 / Double(max(1, $0.contextWindow.tokens)) }
    }
}

extension AppModel {
    /// What answers in a chat, by name.
    func modelName(ofPane paneID: UUID, reported: String?) -> String? {
        let agent = agents[paneID]
        if let cloud = cloud(paneID) { return cloud.ai.name }
        if let ai = ai(ofPane: paneID), ai != .claude { return otherModel(ofPane: paneID, ai: ai)?.name ?? agent?.model ?? ai.name }
        if let picked = pickedClaudeModel(ofPane: paneID) { return ModelChoice.name(of: picked) }
        return reported ?? agent?.usage?.model.map(ModelChoice.spoken) ?? agent?.starts?.model.map(ModelChoice.name)
    }
}

/// Reads what Claude hands the status line (saved per session by `~/.claude/statusline.sh`), every other second.
private struct FollowStatus: ViewModifier {
    let session: String?
    @Binding var info: StatusLineInfo?
    private static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/Shannon/statusline")

    func body(content: Content) -> some View {
        content.task(id: session) {
            guard let session else { info = nil; return }
            let url = Self.folder.appendingPathComponent("\(session).json")
            while !Task.isCancelled {
                if let data = try? Data(contentsOf: url), let parsed = StatusLineInfo.parse(data), parsed != info { info = parsed }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

/// "This session": which AI and model answer, what they may do, how hard they think, how much memory is used and
/// what fills it, and your limits. Over the window, as every dialog.
struct SessionCard: View {
    let paneID: UUID
    let model: AppModel
    @State private var info: StatusLineInfo?
    @State private var branch: String?
    @State private var showsMemory = false

    var body: some View {
        let agent = model.agents[paneID]
        ZStack {
            Color.look(Look.dim).contentShape(.rect).onTapGesture(perform: close).background(EscapeKey(close))
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("This session").title(Look.dialog).foregroundStyle(.look(Look.text))
                    Spacer(minLength: 8)
                    LookIcon("xmark", "Close", size: 13, action: close)
                }
                VStack(alignment: .leading, spacing: 8) {
                    choices
                    if let note { Text(note).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2) }
                }
                if !inCloud { effort }
                memory(agent)
            }
            .padding(18)
            .frame(width: 380)
            .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.card)).shadow(color: .black.opacity(0.35), radius: 25, y: 12))
            .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.hairline)))
            .contentShape(.rect)
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("This session")
            .accessibilityAddTraits(.isModal)
        }
        .modifier(FollowStatus(session: agent?.sessionID, info: $info))
        .task(id: info?.cwd ?? agent?.cwd) {
            while !Task.isCancelled, let cwd = info?.cwd ?? agent?.cwd {
                if case let now = StatusLineInfo.gitBranch(in: cwd), now != branch { branch = now }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .task { if ai == .claude { PlanWatch.shared.refresh(ifOlderThan: 60) } else { AIAccounts.shared.loadModels(ai) } }
    }

    private func close() { model.sessionCard = nil }

    private var ai: AIProvider { model.ai(ofPane: paneID) ?? .claude }
    private var running: Bool { model.agents[paneID] != nil }

    // MARK: AI, model, permissions

    private var choices: some View {
        let accounts = AIAccounts.shared
        return VStack(spacing: 0) {
            row("AI", "Another one starts a new session", value: ai.name) {
                ForEach(accounts.added) { other in item(other.name, on: other == ai) { if other != ai { start(other) } } }
                Divider()
                Button("Add Another AI…") { close(); SettingsPanel.shared.show(tab: "ai", model: model) }
            }
            if inCloud || CloudChats.shared.offers(ai) {
                line
                row("Runs on", model.isNewChat(paneID) ? nil : "The other one starts a new session", value: inCloud ? "Cloud" : "This Mac") {
                    item("This Mac", on: !inCloud) { close(); model.run(inCloud: false, paneID) }
                    item("Cloud", "\(ai.name)’s own computers", on: inCloud) { close(); model.run(inCloud: true, paneID) }
                }
            }
            if !inCloud { settings }
        }
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
    }

    private var inCloud: Bool { model.cloud(paneID) != nil }

    /// Its app's own, which a chat in the cloud doesn't have here.
    @ViewBuilder private var settings: some View {
        let accounts = AIAccounts.shared
        line
        if ai == .claude {
            let now = model.pickedClaudeModel(ofPane: paneID) ?? info?.model ?? model.agents[paneID]?.model
            let options = ModelChoice.options(including: now)
            row("Model", value: model.modelName(ofPane: paneID, reported: info?.model) ?? "Claude’s own choice") {
                ForEach(options, id: \.id) { option in
                    item(option.name, ModelChoice.detail(of: option, in: options), on: now.map { ClaudeModels.same(option.id, $0) } == true) { model.pickModel(option.id, inPane: paneID) }
                }
            }
            .disabled(!running)
        } else {
            let models = accounts.models[ai] ?? [], now = model.otherModel(ofPane: paneID, ai: ai)
            row("Model", models.isEmpty ? "The others show once \(ai.name) has listed them" : nil, value: now?.name ?? ai.name) {
                ForEach(models, id: \.id) { option in item(option.name, option.detail, on: option.id == now?.id) { model.pickOtherModel(option.id, ai: ai, inPane: paneID) } }
            }
            .disabled(models.isEmpty)
        }
        line
        let current = model.permission(ofPane: paneID, ai: ai), shown = ai.permissions.first { $0.id == current }
        row("Permissions", value: shown?.name ?? ai.permissions[0].name, tint: shown?.risky == true ? Look.danger : Look.muted) {
            ForEach(ai.permissions) { choice in item(choice.name, choice.detail, on: choice.id == shown?.id) { model.pickPermission(choice.id, ai: ai, inPane: paneID) } }
        }
        .help(shown?.detail ?? "What \(ai.name) may do without asking")
        .disabled(!running)
    }

    private var line: some View { Rectangle().fill(.look(Look.hairline)).frame(height: 1) }

    private func row<Items: View>(_ title: String, _ detail: String? = nil, value: String, tint: NSColor = Look.muted, @ViewBuilder items: () -> Items) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Look.body).foregroundStyle(.look(Look.text))
                if let detail { Text(detail).font(Look.label).foregroundStyle(.look(Look.faint)).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            Menu(content: items) {
                HStack(spacing: 10) {
                    Text(value).font(Look.body).foregroundStyle(.look(tint)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .medium)).foregroundStyle(.look(Look.muted))
                }
                .frame(height: Look.target)
                .contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.pointer).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("\(title): \(value)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }

    private func item(_ name: String, _ detail: String? = nil, on: Bool, pick: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { _ in pick() })) {
            Text(name)
            if let detail { Text(detail) }
        }
    }

    private func start(_ other: AIProvider) {
        close()
        guard AIAccounts.shared.ready(other) else { return SettingsPanel.shared.show(tab: "ai", model: model) }
        if let windowID = model.layout.location(ofPane: paneID)?.windowID { model.newSession(with: other, in: windowID) }
    }

    /// What you picked and isn't so yet, or didn't take.
    private var note: String? {
        if !running { return "Start \(ai.name) in this chat to change these." }
        if let trouble = model.permissionTrouble[paneID] { return trouble }
        return model.pickWaits(inPane: paneID) || model.permissionWaits(inPane: paneID) ? "\(ai.name) switches as soon as it’s done with this answer." : nil
    }

    // MARK: Effort

    @ViewBuilder private var effort: some View {
        let (efforts, current) = model.efforts(ofPane: paneID, info: info)
        if efforts.count > 1 {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Effort").font(Look.body)
                    Spacer(minLength: 8)
                    Text(efforts.first { $0.id == current }?.name ?? "As it comes").font(Look.bodyStrong)
                        .foregroundStyle(current.map(Look.effort) ?? AnyShapeStyle(.look(Look.text)))
                }
                .foregroundStyle(.look(Look.text))
                EffortDots(efforts: efforts, effort: current) { level in
                    if ai == .claude { model.pickEffort(level, inPane: paneID) }
                    else if model.otherModel(ofPane: paneID, ai: ai) != nil { model.pickOtherEffort(level, ai: ai, inPane: paneID) }
                }
                .disabled(!running)
                Text("More effort takes longer and thinks harder.").font(Look.label).foregroundStyle(.look(Look.faint))
            }
        }
    }

    // MARK: Memory and limits

    @ViewBuilder private func memory(_ agent: AgentSnapshot?) -> some View {
        if let percent = SessionMeter.used(agent, info) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Memory used").foregroundStyle(.look(Look.text))
                    Text("\(Int(percent.rounded()))%").foregroundStyle(.look(Look.muted)).monospacedDigit()
                    Spacer(minLength: 8)
                    LookLink(showsMemory ? "Hide what fills it" : "What fills it") { withAnimation(.snappy(duration: 0.2)) { showsMemory.toggle() } }
                }
                .font(Look.body)
                LookBar(percent / 100, height: 6)
                    .help("When it’s full, \(ai.name) sums up the start of the conversation and goes on")
                if showsMemory {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            ContextPanel(paneID: paneID, model: model, info: info)
                            if let agent { SessionTotals(agent: agent) }
                        }
                        .padding(.top, 6)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: 260)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        PlanLimitBars(ai: ai)
        if let branch { fact("Branch", branch) }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(title).foregroundStyle(.look(Look.faint))
            Spacer(minLength: 8)
            Text(value).foregroundStyle(.look(Look.muted)).lineLimit(1).truncationMode(.middle)
        }
        .font(Look.label)
        .accessibilityElement(children: .combine)
    }
}

/// Under the message field, only what you should know: a mode that changes what Claude may do without you
/// noticing, and how much of your plan is used.
struct SessionNotices: View {
    let paneID: UUID
    let model: AppModel
    let permissionMode: String?

    var body: some View {
        let agent = model.agents[paneID], ai = model.ai(ofPane: paneID) ?? .claude
        let mode = model.queuedPermission[paneID] == nil ? (model.permission(ofPane: paneID, ai: ai) ?? permissionMode) : permissionMode
        let risky = ai.permissions.first { $0.id == mode }?.risky == true
        let note = mode == "plan" ? "Plan mode: \(ai.name) changes nothing yet" : risky ? "\(ai.name) never asks before acting" : nil
        let modelName = ai == .claude ? model.pickedClaudeModel(ofPane: paneID) ?? agent?.model : agent?.model
        HStack(spacing: 14) {
            if let note { Text(note).foregroundStyle(.look(risky ? Look.danger : Look.muted)).id(note) }
            Spacer(minLength: 0)
            PlanUsageLine(ai: ai, modelName: modelName, working: agent?.status == .busy)
        }
        .font(Theme.reader(12))
        .lineLimit(1)
        // As tall with nothing to say: the conversation doesn't move when there's something.
        .frame(minHeight: 15 * ReaderZoom.shared.scale)
        .padding(.horizontal, 28)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }
}

/// How much of its memory the AI has used, as a ring.
struct ContextRing: View {
    let percent: Double

    var body: some View {
        Circle().stroke(.look(Look.fieldEdge), lineWidth: 2)
            .overlay {
                Circle().trim(from: 0, to: min(1, max(0, percent / 100)))
                    .stroke(.look(percent >= 90 ? Look.danger : Look.muted), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 12, height: 12)
            .frame(width: 16, height: 16)
    }
}
