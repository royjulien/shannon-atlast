import SwiftUI
import AtlastKit
import ShannonCore

/// In a new Shannon's sidebar: what's left to try, each a click away, until you've done it or hide it.
struct GettingStarted: View {
    let windowID: UUID
    let model: AppModel
    @AppStorage("gettingStartedOpen") private var open = true
    @State private var hovering = false
    @Environment(\.interfaceScale) private var scale
    private var steps: FirstSteps { Onboarding.shared.steps }

    var body: some View {
        let list = Onboarding.shared.list, count = steps.count(of: list)
        VStack(alignment: .leading, spacing: 0) {
            Button { open.toggle() } label: {
                HStack(spacing: 10 * scale) {
                    Circle().stroke(.look(Look.fieldEdge), lineWidth: 2)
                        .overlay(Circle().trim(from: 0, to: CGFloat(count) / CGFloat(list.count))
                            .stroke(.look(Look.text), style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90)))
                        .frame(width: 13 * scale, height: 13 * scale).frame(width: 16 * scale)
                    Text(count == list.count ? "You’re all set" : "Get started").font(.system(size: 13 * scale, weight: .semibold))
                    Spacer(minLength: 4)
                    Text("\(count) of \(list.count)").font(.system(size: 12 * scale)).monospacedDigit().foregroundStyle(.look(Look.faint))
                    Image(systemName: "chevron.right").font(.system(size: 9 * scale, weight: .bold)).foregroundStyle(.look(Look.faint)).rotationEffect(.degrees(open ? 90 : 0))
                }
                .foregroundStyle(.look(Look.text))
                .padding(.horizontal, 8)
                .frame(height: 32 * scale)
                .lookRow(selected: false, hovering: hovering, onWindow: true)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .onHover { hovering = $0 }
            .accessibilityLabel("Get started, \(count) of \(list.count) done")
            .accessibilityHint(open ? "Folds the list" : "Opens the list")
            if open {
                ForEach(list, id: \.self) { step in
                    Item(title: title(step), done: steps.done.contains(step)) { Onboarding.shared.go(step, in: windowID, model) }
                }
                Item(title: "Hide this list", done: nil) { Onboarding.shared.hideList() }
            }
        }
        .animation(.snappy(duration: 0.2), value: open)
        .animation(.snappy(duration: 0.3), value: steps)
        .contextMenu { Button("Hide This List") { Onboarding.shared.hideList() } }
    }

    private func title(_ step: FirstSteps.Step) -> String {
        let ai = Onboarding.shared.ai.name
        return switch step {
        case .ai: "Get \(ai) ready"
        case .browser: "Bring your browser over"
        case .project: "Make a project"
        case .page: "Have \(ai) open a site"
        case .two: "Run two chats at once"
        }
    }

    private struct Item: View {
        let title: String
        /// nil: a row that isn't a step.
        let done: Bool?
        let action: () -> Void
        @State private var hovering = false
        @Environment(\.interfaceScale) private var scale

        var body: some View {
            Button(action: action) {
                HStack(spacing: 10 * scale) {
                    Group {
                        if done == true { Image(systemName: "checkmark.circle.fill").font(.system(size: 14 * scale)).foregroundStyle(.look(Look.muted)) }
                        else if done == false { Circle().strokeBorder(.look(Look.faint), lineWidth: 1.4).frame(width: 13 * scale, height: 13 * scale) }
                        else { Color.clear.frame(width: 1, height: 1) }
                    }
                    .frame(width: 16 * scale)
                    Text(title).font(.system(size: 13 * scale)).foregroundStyle(.look(done == false ? Look.text : Look.faint)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .frame(height: 28 * scale)
                .lookRow(selected: false, hovering: hovering, onWindow: true)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .onHover { hovering = $0 }
            .accessibilityLabel(done == true ? "\(title), done" : title)
        }
    }
}
