import SwiftUI
import AtlastKit

/// In the sidebar, over your account: a new Shannon is here, and a click restarts into it. It's the app's own, so it
/// shows in every window until then.
struct UpdateLine: View {
    @Environment(\.interfaceScale) private var scale
    @State private var hovering = false

    var body: some View {
        let stage = Updater.shared.stage
        Group {
            if stage != .none {
                Button { AppDelegate.restartToUpdate() } label: {
                    HStack(spacing: 10 * scale) {
                        Image(systemName: "arrow.down.circle").font(.system(size: 14 * scale, weight: .semibold)).frame(width: 16 * scale)
                        Text(stage == .restarting ? "Restarting…" : "Update ready").font(.system(size: 13 * scale, weight: .semibold))
                        Spacer(minLength: 4)
                        if stage != .restarting { Text("Restart").font(.system(size: 12 * scale)).foregroundStyle(.look(Look.muted)) }
                    }
                    .foregroundStyle(.look(Look.text))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(height: 32 * scale)
                    .lookRow(selected: true, hovering: hovering, onWindow: true)
                    .contentShape(.rect)
                }
                .buttonStyle(.pointer)
                .onHover { hovering = $0 }
                .disabled(stage == .restarting)
                .help(stage.help)
                .accessibilityLabel(stage.help)
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.22), value: stage)
    }
}

/// The same where there's no room for words: in the folded sidebar, and beside Settings when chats are in a row at the top.
struct UpdateTile: View {
    var box: CGFloat = 36

    var body: some View {
        let stage = Updater.shared.stage
        if stage != .none {
            LookIcon("arrow.down.circle", stage.help, size: 15, box: box, lit: true) { AppDelegate.restartToUpdate() }.disabled(stage == .restarting)
        }
    }
}

private extension Updater.Stage {
    var help: String {
        if case .ready(let version) = self { "Shannon \(version) is ready. Click to restart, and everything opens again." } else { "Restarting…" }
    }
}
