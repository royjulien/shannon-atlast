import SwiftUI
import AtlastKit
import ShannonCore

/// In the message field: which model answers, and a ring for how full its context is. Click it for all of
/// it: the model, the context and what fills it, your limits, the branch, the permissions. Live values come
/// from what Claude hands the status line (saved per session by `~/.claude/statusline.sh`); without it,
/// from the transcript.
struct SessionMeter: View {
    let paneID: UUID
    let model: AppModel
    /// Only the ring, where there's no room for the name.
    var short = false

    @State private var info: StatusLineInfo?
    @State private var branch: String?
    @State private var showDetails = false
    @State private var hovering = false

    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/Shannon/statusline")

    var body: some View {
        let agent = model.agents[paneID]
        let percent = contextPercent(agent)
        Button { showDetails.toggle() } label: {
            HStack(spacing: 7) {
                if !short, let name = modelName(agent) {
                    let effort = model.effort(ofPane: paneID).map { " · " + ModelChoice.effortName($0) } ?? ""
                    Text(name + effort).font(Look.body).foregroundStyle(.look(hovering ? Look.text : Look.muted)).lineLimit(1).fixedSize()
                }
                ContextRing(percent: percent ?? 0)
            }
            .padding(.horizontal, 6)
            .frame(minWidth: Look.target)
            .frame(height: Composer.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help(percent.map { "\(Int($0.rounded()))% of the context used. Click to change the model or effort, and for limits and more" } ?? "Change the model or effort; limits and more")
        .accessibilityLabel("\(modelName(agent) ?? "Model"), \(Int((percent ?? 0).rounded()))% of the context used")
        .popover(isPresented: $showDetails, arrowEdge: .top) {
            SessionDetails(paneID: paneID, model: model, info: info, branch: branch) { showDetails = false }
        }
        .task(id: agent?.sessionID) {
            guard let id = agent?.sessionID else { info = nil; return }
            let url = Self.folder.appendingPathComponent("\(id).json")
            while !Task.isCancelled {
                if let data = try? Data(contentsOf: url), let parsed = StatusLineInfo.parse(data), parsed != info {
                    info = parsed
                }
                if let cwd = info?.cwd ?? agent?.cwd, case let now = StatusLineInfo.gitBranch(in: cwd), now != branch { branch = now }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func modelName(_ agent: AgentSnapshot?) -> String? {
        if let ai = model.ai(ofPane: paneID), ai != .claude {
            return model.otherModel(ofPane: paneID, ai: ai)?.name ?? agent?.usage?.model ?? ai.name
        }
        if let picked = model.pickedClaudeModel(ofPane: paneID) { return ModelChoice.name(of: picked) }
        return info?.model ?? agent?.usage?.model.map(Self.modelName)
    }

    private func contextPercent(_ agent: AgentSnapshot?) -> Double? {
        info?.contextPercent ?? agent?.usage.map { Double($0.contextTokens) * 100 / Double(max(1, $0.contextWindow.tokens)) }
    }

    /// "claude-opus-5-5" → "Opus 5.5", for when the status line hasn't reported yet.
    static func modelName(_ id: String) -> String {
        let parts = id.split(separator: "-").filter { $0 != "claude" }
        guard let family = parts.first else { return id }
        let version = parts.dropFirst().prefix { $0.allSatisfy(\.isNumber) }.joined(separator: ".")
        return family.capitalized + (version.isEmpty ? "" : " " + version)
    }
}

/// Everything about a session, behind its ring.
struct SessionDetails: View {
    let paneID: UUID
    let model: AppModel
    let info: StatusLineInfo?
    let branch: String?
    let close: () -> Void
    @State private var showContext = false

    var body: some View {
        let agent = model.agents[paneID], usage = agent?.usage
        VStack(alignment: .leading, spacing: 14) {
            AIRow(paneID: paneID, model: model, close: close)
            if let ai = model.ai(ofPane: paneID), ai != .claude {
                OtherModelPicker(paneID: paneID, model: model, ai: ai, current: usage?.model)
            } else {
                ModelPicker(paneID: paneID, model: model, current: info?.model ?? usage?.model)
            }
            if let percent = info?.contextPercent ?? usage.map({ Double($0.contextTokens) * 100 / Double(max(1, $0.contextWindow.tokens)) }) {
                let size = info?.contextSize ?? usage?.contextWindow.tokens
                bar("Context", percent, size.map { "\(Int(percent.rounded()))% of \(ContextPanel.tokens($0))" } ?? "\(Int(percent.rounded()))%", help: nil)
            }
            if let limit = info?.fiveHour { limitBar("This session’s limit", limit) }
            if let limit = info?.sevenDay { limitBar("This week’s limit", limit) }
            if let branch { line("Branch", branch) }
            PermissionPicker(paneID: paneID, model: model, ai: model.ai(ofPane: paneID) ?? .claude)
            Button(showContext ? "Hide what fills the context" : "What fills the context") { withAnimation(.snappy(duration: 0.2)) { showContext.toggle() } }
                .buttonStyle(.look(.plain))
            if showContext {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ContextPanel(paneID: paneID, model: model, info: info)
                        if let agent { SessionTotals(agent: agent) }
                    }
                }
                    .frame(maxHeight: 340)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 320)
        .background(.look(Look.line)) // a shade off the chat it opens over
    }

    private var permissionMode: String? {
        model.agents[paneID]?.transcriptPath.flatMap { model.conversationFeed($0).conversation.permissionMode }
    }

    private func limitBar(_ title: String, _ limit: StatusLineInfo.Limit) -> some View {
        bar(title, limit.usedPercent, "\(Int(limit.usedPercent.rounded()))%" + (limit.resetsAt.map { " · resets in " + Self.left($0) } ?? ""), help: nil)
    }

    private func bar(_ title: String, _ percent: Double, _ value: String, help: String?) -> some View {
        VStack(spacing: 6) {
            line(title, value)
            GeometryReader { geo in
                Capsule().fill(.look(Look.pill))
                    .overlay(alignment: .leading) {
                        Capsule().fill(.look(percent >= 90 ? Look.danger : percent >= 75 ? Look.needsYou : Look.muted))
                            .frame(width: max(5, geo.size.width * min(1, percent / 100)))
                    }
            }
            .frame(height: 5)
            .accessibilityHidden(true)
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(title).font(Look.body).foregroundStyle(.look(Look.muted))
            Spacer(minLength: 8)
            Text(value).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.middle)
        }
        .accessibilityElement(children: .combine)
    }

    static func mode(_ mode: String?) -> String? {
        switch mode {
        case "auto": "Auto"
        case "acceptEdits": "Accepts edits"
        case "plan": "Plan mode"
        case "bypassPermissions": "Never asks"
        default: nil
        }
    }

    /// Time left until a reset: 2h10m, 45m, 2d6h.
    static func left(_ date: Date) -> String {
        let s = max(0, Int(date.timeIntervalSinceNow))
        if s >= 86_400 { return "\(s / 86_400)d\(s % 86_400 / 3600)h" }
        if s >= 3600 { return String(format: "%dh%02dm", s / 3600, s % 3600 / 60) }
        return "\(s / 60)m"
    }
}

/// What the chat's AI may do without asking: its own app's choices, changed in place.
struct PermissionPicker: View {
    let paneID: UUID
    let model: AppModel
    let ai: AIProvider

    var body: some View {
        let choices = ai.permissions
        let current = model.permission(ofPane: paneID, ai: ai)
        let shown = choices.first { $0.id == current }
        let running = model.agents[paneID] != nil
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("Permissions").font(Look.body).foregroundStyle(.look(Look.muted))
                Spacer(minLength: 8)
                Menu {
                    ForEach(choices) { choice in
                        Button { model.pickPermission(choice.id, ai: ai, inPane: paneID) } label: {
                            if choice.id == shown?.id { Image(systemName: "checkmark") }
                            Text(choice.name)
                            Text(choice.detail)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(shown?.name ?? (current.flatMap(SessionDetails.mode) ?? choices[0].name))
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                    .font(Look.bodyOn)
                    .foregroundStyle(.look(shown?.risky == true ? Look.danger : Look.text))
                    .contentShape(.rect)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .disabled(!running)
                .help(shown?.detail ?? "What \(ai.name) may do without asking")
            }
            if let trouble = model.permissionTrouble[paneID] {
                Text(trouble).font(Look.label).foregroundStyle(.look(Look.muted))
            } else if model.permissionWaits(inPane: paneID) {
                Text("\(ai.name) switches as soon as it’s done with this answer.").font(Look.label).foregroundStyle(.look(Look.muted))
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Under the message field, only what you should know: a mode that changes what Claude may do without you
/// noticing, and work left running.
struct SessionNotices: View {
    let paneID: UUID
    let model: AppModel
    let permissionMode: String?

    var body: some View {
        let agent = model.agents[paneID]
        // In the green of the O that stands for it.
        let counted = agent?.usage?.runningNow ?? []
        let running = counted.isEmpty && agent?.backgroundWork == true ? ["1 shell"] : counted
        let ai = model.ai(ofPane: paneID) ?? .claude
        let mode = model.queuedPermission[paneID] == nil ? (model.permission(ofPane: paneID, ai: ai) ?? permissionMode) : permissionMode
        let risky = ai.permissions.first { $0.id == mode }?.risky == true
        let notes = [
            mode == "plan" ? "Plan mode: \(ai.name) changes nothing yet" : risky ? "\(ai.name) never asks before acting" : nil,
        ].compactMap { $0 }
        HStack(spacing: 14) {
            ForEach(notes, id: \.self) { note in
                Text(note).foregroundStyle(.look(risky && note == notes.first ? Look.danger : Look.muted))
            }
            if !running.isEmpty { Text(running.joined(separator: ", ") + " running").foregroundStyle(.look(Look.running)) }
            Spacer(minLength: 0)
        }
        .font(Theme.reader(12))
        .lineLimit(1)
        .padding(.horizontal, 26)
        .padding(.top, notes.isEmpty && running.isEmpty ? 0 : 4)
        .padding(.bottom, notes.isEmpty && running.isEmpty ? 14 : 10)
    }
}

/// How full Claude's context is, as a ring.
struct ContextRing: View {
    let percent: Double

    var body: some View {
        Circle().stroke(Color.primary.opacity(0.2), lineWidth: 2)
            .overlay {
                Circle().trim(from: 0, to: min(1, max(0, percent / 100)))
                    .stroke(.look(percent >= 90 ? Look.danger : percent >= 75 ? Look.needsYou : Look.muted), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 12, height: 12)
    }
}

/// The model, by version, and the effort, picked in place and applied as you pick (Claude Code's `/model`
/// and `/effort`). Between answers only, as Claude Code allows.
struct ModelPicker: View {
    let paneID: UUID
    let model: AppModel
    /// The model's name or id as Claude reports it.
    let current: String?

    var body: some View {
        let ready = model.canChangeModel(ofPane: paneID)
        let now = model.pickedClaudeModel(ofPane: paneID) ?? current
        let options = ModelChoice.options(including: now)
        let selected = now.flatMap { now in options.first { ClaudeModels.same($0.id, now) } }
        let effort = model.effort(ofPane: paneID) ?? selected.flatMap { ModelChoice.savedEffort(model: $0.id) ?? $0.defaultEffort }
        ModelCard(models: options.map { .init(id: $0.id, name: $0.name, detail: ModelChoice.detail(of: $0, in: options)) },
                  model: selected?.id,
                  efforts: ModelChoice.efforts(of: selected).map { .init(id: $0.level, name: $0.name) },
                  effort: effort,
                  ready: ready,
                  note: !ready ? "Start Claude in this chat to pick these." : model.pickWaits(inPane: paneID) ? "Claude switches as soon as it’s done with this answer." : nil,
                  pickModel: { model.pickModel($0, inPane: paneID) },
                  pickEffort: { model.pickEffort($0, inPane: paneID) })
    }
}

/// A row of choices in one track, the picked one raised: a segmented control in Look's colors.
struct Choices: View {
    let options: [(id: String, name: String)]
    let selected: String?
    let pick: (String) -> Void
    @State private var hovered: String?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.id) { option in
                let on = option.id == selected
                Button { if !on { pick(option.id) } } label: {
                    Text(option.name)
                        .font(.system(size: 12, weight: on ? .semibold : .regular))
                        .foregroundStyle(.look(on ? Look.text : Look.muted))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(.look(on ? Look.selected : Look.hover))
                            .opacity(on ? 1 : hovered == option.id ? 1 : 0)
                            .shadow(color: .black.opacity(on ? 0.12 : 0), radius: 1, y: 0.5))
                        .contentShape(.rect)
                }
                .buttonStyle(.pointer)
                .onHover { hovered = $0 ? option.id : (hovered == option.id ? nil : hovered) }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.look(Look.pill)))
    }
}
