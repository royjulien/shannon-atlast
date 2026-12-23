import SwiftUI
import AtlastKit
import ShannonCore

/// Model and effort, as ChatGPT's app shows them: how hard it thinks in large type, the model under it
/// (click it for the list), and a slider for the effort. The same for every AI.
struct ModelCard: View {
    struct Option: Identifiable, Equatable {
        let id: String
        let name: String
        var detail: String?
    }

    let models: [Option]
    let model: String?
    let efforts: [Option]
    let effort: String?
    /// Off while the AI is answering: it takes a change between answers.
    let ready: Bool
    let note: String?
    let pickModel: (String) -> Void
    let pickEffort: (String) -> Void

    @State private var listing = false
    /// While the knob is held: the effort under it.
    @State private var sliding: Int?

    private var modelName: String { models.first { $0.id == model }?.name ?? model ?? "Model" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if listing { list } else { card }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.look(Look.raised)))
            .disabled(!ready)
            .opacity(ready ? 1 : 0.55)
            if let note { Text(note).font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true) }
        }
        .animation(.snappy(duration: 0.2), value: listing)
    }

    private var card: some View {
        // The slider gets the effort as picked, not the one under the knob: it picks when you let go on
        // another stop, and the knob held there was always "the same".
        let picked = efforts.firstIndex { $0.id == effort }
        let index = sliding ?? picked
        return VStack(spacing: 12) {
            ZStack {
                HStack {
                    Image(systemName: "bolt").font(.system(size: 13)).foregroundStyle(.look(Look.muted))
                    Spacer()
                }
                VStack(spacing: 2) {
                    if !efforts.isEmpty {
                        Text(index.map { efforts[$0].name } ?? "Effort")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color(Theme.blue))
                            .contentTransition(.numericText())
                    }
                    Button { listing = true } label: {
                        HStack(spacing: 3) {
                            Text(modelName).lineLimit(1)
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        }
                        .font(efforts.isEmpty ? .system(size: 15, weight: .semibold) : Look.body)
                        .foregroundStyle(.look(efforts.isEmpty ? Look.text : Look.muted))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pointer)
                    .disabled(models.count < 2)
                    .help("Choose the model")
                }
            }
            if efforts.count > 1 {
                EffortSlider(count: efforts.count, index: picked, sliding: $sliding) { pickEffort(efforts[$0].id) }
                    .accessibilityElement()
                    .accessibilityLabel("Effort")
                    .accessibilityValue(index.map { efforts[$0].name } ?? "")
                    .accessibilityAdjustableAction { direction in
                        let now = picked ?? 0
                        let next = direction == .increment ? min(efforts.count - 1, now + 1) : max(0, now - 1)
                        if next != now { pickEffort(efforts[next].id) }
                    }
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { listing = false } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    Text("Model").font(Look.bodyStrong)
                }
                .foregroundStyle(.look(Look.text))
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .padding(.bottom, 4)
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(models) { option in
                        ModelRow(option: option, on: option.id == model) {
                            if option.id != model { pickModel(option.id) }
                            listing = false
                        }
                    }
                }
            }
            .frame(maxHeight: 240)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ModelRow: View {
    let option: ModelCard.Option
    let on: Bool
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.name).font(on ? Look.bodyOn : Look.body).foregroundStyle(.look(Look.text))
                    if let detail = option.detail { Text(detail).font(Look.label).foregroundStyle(.look(Look.muted)) }
                }
                Spacer(minLength: 6)
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(Theme.blue)) }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 34)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.look(hovering ? Look.hover : Look.card).opacity(hovering ? 1 : 0)))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// A track with a stop for each effort and a knob on the one picked: drag it, or click a stop.
struct EffortSlider: View {
    let count: Int
    let index: Int?
    @Binding var sliding: Int?
    let pick: (Int) -> Void

    private let height: CGFloat = 28
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        GeometryReader { geo in
            let inset = height / 2
            let span = max(1, geo.size.width - height)
            let x = { (i: Int) -> CGFloat in inset + span * CGFloat(i) / CGFloat(max(1, count - 1)) }
            let nearest = { (px: CGFloat) -> Int in min(count - 1, max(0, Int(((px - inset) / span * CGFloat(count - 1)).rounded()))) }
            let at = sliding ?? index ?? 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.09))
                Capsule().fill(Color(Theme.blue)).frame(width: x(at) + inset)
                ForEach(0..<count, id: \.self) { i in
                    Circle().fill(i <= at ? Color.white.opacity(0.55) : Color(Theme.textFaint).opacity(0.6))
                        .frame(width: 5, height: 5)
                        .position(x: x(i), y: height / 2)
                        .opacity(i == at ? 0 : 1)
                }
                Circle().fill(.white)
                    .frame(width: height - 2, height: height - 2)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .position(x: x(at), y: height / 2)
            }
            .frame(height: height)
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard enabled else { return }
                    let i = nearest(value.location.x)
                    if sliding != i { withAnimation(.snappy(duration: 0.12)) { sliding = i } }
                }
                .onEnded { value in
                    guard enabled else { return }
                    let i = nearest(value.location.x)
                    sliding = nil
                    if i != index { pick(i) }
                })
            .animation(.snappy(duration: 0.18), value: at)
        }
        .frame(height: height)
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
        if let id = usage?.model { return models.first { $0.id == id } ?? AIModel(id: id, name: id) }
        return models.first { $0.detail == "Default" } ?? models.first
    }

    func otherEffort(ofPane paneID: UUID, model: AIModel?) -> String? {
        effort(ofPane: paneID) ?? model?.defaultEffort
    }

    func pickOtherModel(_ id: String, ai: AIProvider, inPane paneID: UUID) {
        guard ai.switchCommand(model: id, effort: nil) != nil else { return }
        pick(model: id, effort: nil, ai: ai, inPane: paneID)
    }

    func pickOtherEffort(_ level: String, model: AIModel, ai: AIProvider, inPane paneID: UUID) {
        pick(model: nil, effort: level, ai: ai, inPane: paneID)
    }
}
