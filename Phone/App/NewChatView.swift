import SwiftUI

/// A new chat on the Mac: what you want, in which project, and who does it.
struct NewChatView: View {
    let link: MacLink
    let project: UUID?
    @Environment(\.dismiss) private var dismiss
    @State private var photos = Photos()
    @State private var text = ""
    @AppStorage("newChatProject") private var chosen = ""
    @AppStorage("profile") private var profile = ""
    @State private var ai = ""
    @State private var isWriting = false

    private var projects: [ChatList.Project] { link.list?.projects(in: profile) ?? [] }
    private var ais: [ChatList.AI] { link.list?.ais ?? [] }
    private var picked: ChatList.Project? { projects.picked(chosen) }
    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isReady: Bool { (!words.isEmpty || !photos.chosen.isEmpty) && !photos.isLoading && link.list != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    WordsField(text: $text, turn: 0, name: "What do you want done?", isWriting: $isWriting, leads: true, lines: 5...12, photos: photos)
                    .overlay(alignment: .topLeading) { if text.isEmpty { Text("What do you want done?").foregroundStyle(Ink.faint).allowsHitTesting(false).accessibilityHidden(true) } }
                    PhotoStrip(photos: photos).padding(.horizontal, -8)
                    PhotoButton(photos: photos, isWide: true)
                }
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.card))
                .onTapGesture { isWriting = true }
                Heading("Project").padding(.top, 24).padding(.bottom, 10)
                Box {
                    ForEach(projects) { one in pick(one.name, Ink.pair(one.dark, one.light), one.id.uuidString) }
                    pick("No project", nil, "none")
                }
                if ais.count > 1 {
                    Heading("Who does it").padding(.top, 24).padding(.bottom, 10)
                    Segments(name: "Who does it", all: ais.map { ($0.id, $0.name) }, chosen: $ai)
                }
            }
            .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Ink.sheet.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            ZStack {
                Text("New Chat").fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                HStack {
                    CircleButton("Close", "xmark") { dismiss() }
                    Spacer()
                    Button("Start", action: start).fontWeight(.semibold).foregroundStyle(isReady ? Ink.mainInk : Ink.faint).padding(.horizontal, 20).frame(minHeight: 44)
                        .background(Capsule().fill(isReady ? Ink.main : Ink.raised)).buttonStyle(.plain).disabled(!isReady)
                }
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 10).background(Ink.sheet)
        }
        .onAppear {
            if let project { chosen = project.uuidString }
            // The first is the one the Mac uses by default.
            if ai.isEmpty { ai = ais.first?.id ?? "" }
            isWriting = true
        }
    }

    private func pick(_ name: String, _ color: Color?, _ id: String) -> some View {
        Button { chosen = id } label: {
            HStack(spacing: 12) {
                if let color { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10) }
                Text(name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if (picked?.id.uuidString ?? "none") == id { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
            .boxRow()
        }
        .buttonStyle(.plain).accessibilityAddTraits((picked?.id.uuidString ?? "none") == id ? .isSelected : [])
    }

    private func start() {
        // Its own profile when it has one; else the one you're looking at.
        let shown = profile.isEmpty ? nil : profile
        let home = picked?.profiles.first { $0 == shown } ?? picked?.profiles.first ?? shown
        link.give(.start(project: picked?.id, profile: home, ai: ai.isEmpty ? nil : ai, words, photos: photos.take()))
        dismiss()
    }
}
