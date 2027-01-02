import SwiftUI
import AtlastKit
import ShannonCore

/// How hard the AI thinks before it answers: a dot for each, small to big and warmer, the one picked raised.
struct EffortDots: View {
    let efforts: [(id: String, name: String)]
    let effort: String?
    let pick: (String) -> Void
    @State private var over: String?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(efforts.enumerated()), id: \.element.id) { i, option in
                let on = option.id == effort
                Button { if !on { pick(option.id) } } label: {
                    Circle().fill(Look.effort(option.id)).opacity(on || over == option.id ? 1 : 0.55).frame(width: 5 + CGFloat(i) * 2, height: 5 + CGFloat(i) * 2)
                        .frame(maxWidth: .infinity).frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(on ? 1 : 0))
                        .contentShape(.rect)
                }
                .buttonStyle(.pointer)
                .onHover { over = $0 ? option.id : over == option.id ? nil : over }
                .help(option.name)
                .accessibilityLabel(option.name)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.look(Look.raised)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Effort")
    }
}

// MARK: - Other AIs' model and effort

extension AppModel {
    /// The model another AI's session answers with: what you just picked, else what its last answer says,
    /// else the one its app makes the default.
    func otherModel(ofPane paneID: UUID, ai: AIProvider) -> AIModel? {
        let models = AIAccounts.shared.models[ai] ?? []
        let usage = agents[paneID]?.usage
        if let queued = queuedPick[paneID]?.model, let found = models.first(where: { $0.id == queued }) { return found }
        if let picked = pickedModel[paneID], (usage?.lastReplyAt ?? .distantPast) < picked.at,
           let found = models.first(where: { $0.id == picked.alias }) { return found }
        if let id = usage?.model ?? agents[paneID]?.starts?.model { return models.first { $0.id == id } ?? AIModel(id: id, name: id) }
        return models.first { $0.detail == "Default" } ?? models.first
    }

    func otherEffort(ofPane paneID: UUID, model: AIModel?) -> String? {
        effort(ofPane: paneID) ?? model?.defaultEffort
    }

    /// The efforts a chat's model takes, least to most, and the one it answers with.
    func efforts(ofPane paneID: UUID, info: StatusLineInfo?) -> (all: [(id: String, name: String)], current: String?) {
        if let ai = ai(ofPane: paneID), ai != .claude {
            let now = otherModel(ofPane: paneID, ai: ai)
            return ((now?.efforts ?? []).map { ($0.id, $0.name) }, otherEffort(ofPane: paneID, model: now))
        }
        let now = pickedClaudeModel(ofPane: paneID) ?? info?.model ?? agents[paneID]?.model
        let option = now.flatMap { now in ModelChoice.options(including: now).first { ClaudeModels.same($0.id, now) } }
        if option?.efforts?.isEmpty == true { return ([], nil) }
        return (ModelChoice.efforts(of: option).map { ($0.level, $0.name) },
                effort(ofPane: paneID, reported: info?.effort) ?? option.flatMap { ModelChoice.savedEffort(model: $0.id) ?? $0.defaultEffort })
    }

    func pickOtherModel(_ id: String, ai: AIProvider, inPane paneID: UUID) {
        guard ai.switchCommand(model: id, effort: nil) != nil else { return }
        pick(model: id, effort: nil, ai: ai, inPane: paneID)
    }

    func pickOtherEffort(_ level: String, ai: AIProvider, inPane paneID: UUID) {
        pick(model: nil, effort: level, ai: ai, inPane: paneID)
    }
}
