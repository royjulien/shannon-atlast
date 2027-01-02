import SwiftUI
import AtlastKit
import ShannonCore

/// In a new chat: this Mac or the AI's cloud, and what that means for the project. Only for an AI that has one.
struct WhereItRuns: View {
    let paneID: UUID
    let model: AppModel

    var body: some View {
        let cloud = model.cloud(paneID), ai = model.ai(ofPane: paneID) ?? .claude
        if cloud != nil || CloudChats.shared.offers(ai) {
            let folder = cloud.flatMap(model.cloudFolder)
            VStack(spacing: 10) {
                HStack(spacing: 2) {
                    side("This Mac", "laptopcomputer", on: cloud == nil) { model.run(inCloud: false, paneID) }
                    side("Cloud", "cloud", on: cloud != nil) { model.run(inCloud: true, paneID) }
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.look(Look.raised)))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Where \(ai.name) runs")
                // Always two lines' room: the switch doesn't move as you use it.
                Text(folder.map { CloudChats.shared.copies[$0]?.words ?? " " } ?? "\(ai.name) works in your project’s folder.")
                    .font(Look.body).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.center)
                    .frame(maxWidth: 340).frame(height: 36, alignment: .top)
            }
            .task(id: folder) { if let folder { await CloudChats.shared.look(at: folder) } }
        }
    }

    private func side(_ name: String, _ symbol: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button { if !on { pick() } } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                Text(name).font(Look.bodyOn)
            }
            .foregroundStyle(.look(on ? Look.text : Look.muted))
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(on ? 1 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// After a chat's name: it runs in the cloud.
struct CloudMark: View {
    let ai: AIProvider
    let size: CGFloat

    var body: some View {
        Image(systemName: "cloud").font(.system(size: size, weight: .medium)).foregroundStyle(.look(Look.faint))
            .help("Runs in \(ai.name)’s cloud").accessibilityLabel("In the cloud")
    }
}

/// Over the message field of a Claude chat in the cloud: its answers are on claude.ai, not here.
struct CloudCard: View {
    let chat: CloudChat
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "cloud").font(.system(size: 14, weight: .medium)).foregroundStyle(.look(Look.muted)).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Claude answers on its page").font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                    Text(CloudChats.shared.note(chat) ?? "What you write here goes to the same chat.")
                        .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Button("Show its page") { model.showCloudPage(chat, asked: true) }.buttonStyle(.look(.main))
                Button("Continue on this Mac") { model.continueHere(chat) }.buttonStyle(.look(.quiet))
                    .help("Opens this chat in Claude Code here, in a new session")
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(Look.raised)))
        .accessibilityElement(children: .contain)
    }
}
