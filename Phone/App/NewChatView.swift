import SwiftUI

/// A new chat on the Mac: in which project, with which AI, and what you want.
struct NewChatView: View {
    let link: MacLink
    let profile: String?
    @Environment(\.dismiss) private var dismiss
    @State private var photos = Photos()
    @State private var text = ""
    @AppStorage("newChatProject") private var project = ""
    @State private var ai = ""
    @FocusState private var isWriting: Bool

    private var projects: [ChatList.Project] { (link.list?.projects ?? []).filter { p in profile.map(p.profiles.contains) ?? true } }
    private var ais: [ChatList.AI] { link.list?.ais ?? [] }
    private var picked: ChatList.Project? { projects.first { $0.id.uuidString == project } }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    line("Project") {
                        Picker("Project", selection: $project) {
                            ForEach(projects) { Text($0.name).tag($0.id.uuidString) }
                            Text("None").tag("")
                        }
                    }
                    if ais.count > 1 {
                        Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 16)
                        line("AI") {
                            Picker("AI", selection: $ai) {
                                ForEach(ais) { Text($0.name).tag($0.id) }
                            }
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ink.card))
                .padding(.horizontal, 16)
                TextField("What do you want done?", text: $text, axis: .vertical).font(.title3).focused($isWriting)
                    .padding(20)
                Spacer(minLength: 0)
                PhotoStrip(photos: photos).padding(.horizontal, 12)
                PhotoButton(photos: photos).glassEffect(.regular.interactive(), in: .circle).padding(16)
            }
            .background(Ink.page.ignoresSafeArea())
            .navigationTitle("New Chat").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") { start() }.disabled((words.isEmpty && photos.chosen.isEmpty) || photos.isLoading)
                }
            }
            .onAppear {
                if picked == nil { project = projects.first?.id.uuidString ?? "" }
                // The first is the one the Mac uses by default.
                if ai.isEmpty { ai = ais.first?.id ?? "" }
                isWriting = true
            }
        }
        .foregroundStyle(Ink.text)
    }

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func line(_ title: String, @ViewBuilder _ picker: () -> some View) -> some View {
        HStack { Text(title); Spacer(); picker().tint(Ink.muted).labelsHidden() }.padding(.leading, 16).padding(.trailing, 6).frame(minHeight: 52)
    }

    private func start() {
        // Its own profile when it has one; else the one you're looking at.
        let home = picked?.profiles.first { $0 == profile } ?? picked?.profiles.first ?? profile
        link.give(.start(project: picked?.id, profile: home, ai: ai.isEmpty ? nil : ai, words, photos: photos.take()))
        dismiss()
    }
}
