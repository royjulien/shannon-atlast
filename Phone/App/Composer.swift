import PhotosUI
import SwiftUI

/// Where you write: a message, or the answer to what it asks.
struct Composer: View {
    let link: MacLink
    let chat: UUID
    let question: Talk.Question?
    let isWorking: Bool
    let ai: String
    let sent: () -> Void
    @State private var photos = Photos()
    @SceneStorage private var draft: String
    @FocusState private var isWriting: Bool

    init(link: MacLink, chat: UUID, question: Talk.Question?, isWorking: Bool, ai: String, sent: @escaping () -> Void) {
        self.link = link; self.chat = chat; self.question = question; self.isWorking = isWorking; self.ai = ai; self.sent = sent
        _draft = SceneStorage(wrappedValue: "", "draft." + chat.uuidString)
    }

    private var words: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isEmpty: Bool { words.isEmpty && photos.chosen.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PhotoStrip(photos: photos)
            HStack(alignment: .bottom, spacing: 4) {
                if question == nil { PhotoButton(photos: photos) }
                TextField(prompt, text: $draft, axis: .vertical).lineLimit(1...7).focused($isWriting)
                    .padding(.vertical, 11).padding(.leading, question == nil ? 0 : 14)
                if isWorking, isEmpty, question == nil {
                    round("Stop", "stop.fill") { link.give(.stop(chat: chat)) }
                } else {
                    round("Send", "arrow.up", action: send).disabled(isEmpty || question.map { !$0.takesWords } == true || photos.isLoading)
                }
            }
        }
        .padding(4)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
    }

    private var prompt: String {
        guard let question else { return "Message \(ai)" }
        return !question.takesWords ? "Pick an answer above" : question.options.contains(where: \.isMain) ? "Or say what to do instead" : question.options.isEmpty ? "Your answer" : "Or type your own answer"
    }

    private func round(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(name, systemImage: symbol, action: action).labelStyle(.iconOnly).buttonStyle(RoundButton())
    }

    private func send() {
        if let question { link.give(.answer(chat: chat, question: question.id, words)) } else { link.give(.say(chat: chat, words, photos: photos.take())) }
        draft = ""
        sent()
    }
}

struct RoundButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 17, weight: .bold)).foregroundStyle(isEnabled ? Ink.mainInk : Ink.faint)
            .frame(width: 36, height: 36).background(Circle().fill(isEnabled ? Ink.main : Ink.raised))
            .frame(width: 44, height: 44).contentShape(.rect).opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Photos to go with a message, made small enough to travel.
@MainActor @Observable
final class Photos {
    struct Photo: Identifiable { let id = UUID(); let data: Data; let small: UIImage }
    private(set) var chosen: [Photo] = []
    private(set) var isLoading = false
    static let most = 6

    var picked: [PhotosPickerItem] = [] {
        didSet {
            guard !picked.isEmpty else { return }
            let items = picked
            picked = []
            isLoading = true
            Task {
                for item in items {
                    guard chosen.count < Self.most, let data = try? await item.loadTransferable(type: Data.self), let photo = await Self.fit(data) else { continue }
                    chosen.append(photo)
                }
                isLoading = false
            }
        }
    }

    func remove(_ id: UUID) { chosen.removeAll { $0.id == id } }
    func take() -> [Data] { defer { chosen = [] }; return chosen.map(\.data) }

    /// 2000 points across is as much as the AIs look at. Drawn again, so where it was taken doesn't go along.
    private static func fit(_ data: Data) async -> Photo? {
        guard let image = UIImage(data: data), image.size.width > 0 else { return nil }
        let scale = min(1, 2000 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        guard let fitted = await image.byPreparingThumbnail(ofSize: size), let jpeg = fitted.jpegData(compressionQuality: 0.8),
              let small = await image.byPreparingThumbnail(ofSize: CGSize(width: 160, height: 160 * size.height / size.width)) else { return nil }
        return Photo(data: jpeg, small: small)
    }
}

struct PhotoButton: View {
    @Bindable var photos: Photos
    var body: some View {
        PhotosPicker(selection: $photos.picked, maxSelectionCount: Photos.most, matching: .images) {
            Label("Add Photos", systemImage: "plus").labelStyle(.iconOnly).font(.system(size: 18, weight: .semibold)).foregroundStyle(Ink.muted).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct PhotoStrip: View {
    let photos: Photos
    var body: some View {
        if !photos.chosen.isEmpty || photos.isLoading {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(photos.chosen) { photo in
                        Image(uiImage: photo.small).resizable().scaledToFill().frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 16))
                            .overlay(alignment: .topTrailing) {
                                Button("Remove Photo", systemImage: "xmark") { photos.remove(photo.id) }.labelStyle(.iconOnly).font(.caption2.weight(.bold))
                                    .foregroundStyle(.white).frame(width: 24, height: 24).background(Circle().fill(.black.opacity(0.65))).padding(4).contentShape(.rect)
                                    .buttonStyle(.plain)
                            }
                    }
                    if photos.isLoading { ProgressView().frame(width: 72, height: 72) }
                }
                .padding(.horizontal, 8).padding(.top, 8)
            }
            .scrollIndicators(.hidden)
        }
    }
}
