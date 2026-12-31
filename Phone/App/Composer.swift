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
    /// What's in the field.
    @State private var draft = ""
    /// The same, for when you come back to this chat. Never read while you write: for a moment after the first letter it
    /// still says there's nothing, and a chat that changed right then put that back in the field, over what you typed.
    @SceneStorage private var kept: String
    /// Each message has a field of its own.
    @State private var turn = 0

    init(link: MacLink, chat: UUID, question: Talk.Question?, isWorking: Bool, ai: String, sent: @escaping () -> Void) {
        self.link = link; self.chat = chat; self.question = question; self.isWorking = isWorking; self.ai = ai; self.sent = sent
        _kept = SceneStorage(wrappedValue: "", "draft." + chat.uuidString)
    }

    private var words: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isEmpty: Bool { words.isEmpty && photos.chosen.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PhotoStrip(photos: photos)
            HStack(alignment: .bottom, spacing: 4) {
                if question == nil { PhotoButton(photos: photos) }
                WordsField(text: $draft, turn: turn, name: prompt)
                    .overlay(alignment: .topLeading) {
                        if draft.isEmpty { Text(prompt).foregroundStyle(Ink.faint).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
                    }
                    .padding(.vertical, 11).padding(.leading, question == nil ? 0 : 14)
                if isWorking, isEmpty, question == nil {
                    round("Stop", "stop.fill") { link.give(.stop(chat: chat)) }
                } else {
                    round("Send", "arrow.up", action: send).disabled(isEmpty || question.map { !$0.takesWords } == true || photos.isLoading)
                }
            }
        }
        .onAppear { if draft.isEmpty { draft = kept } }
        .onChange(of: draft) { kept = draft }
        .padding(4)
        // In the question's own card, it has no edge of its own.
        .glassEffect(question == nil ? .regular.interactive() : .identity, in: .rect(cornerRadius: 26))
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
        turn += 1
        sent()
    }
}

/// Where the words go. Dictation gives its words once more after they went: they were back in the field, and in the next
/// message. So each message gets a new field, which takes over the keyboard, and what comes late for the old one is lost.
struct WordsField: UIViewRepresentable {
    @Binding var text: String
    let turn: Int
    let name: String
    var isWriting: Binding<Bool>?
    private static let mostLines: CGFloat = 7

    func makeUIView(context: Context) -> Box { let box = Box(); box.renew(context.coordinator); return box }
    func makeCoordinator() -> Writer { Writer(self) }

    func updateUIView(_ box: Box, context: Context) {
        let writer = context.coordinator
        writer.field = self
        if writer.turn != turn { writer.turn = turn; box.renew(writer) }
        if box.words.written != text { box.words.text = text }
        box.words.accessibilityLabel = name
    }

    func sizeThatFits(_ size: ProposedViewSize, uiView box: Box, context: Context) -> CGSize? {
        guard let width = size.width, width.isFinite, width > 0 else { return nil }
        let line = box.words.font?.lineHeight ?? 20, all = box.words.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: ceil(min(max(all, line), line * Self.mostLines)))
    }

    final class Box: UIView {
        private(set) var words = UITextView()

        func renew(_ writer: Writer) {
            let old = words, new = UITextView()
            new.font = .preferredFont(forTextStyle: .body)
            new.adjustsFontForContentSizeCategory = true
            new.textColor = UIColor(Ink.text)
            new.backgroundColor = .clear
            new.textContainerInset = .zero
            new.textContainer.lineFragmentPadding = 0
            new.delegate = writer
            new.frame = bounds
            new.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(new)
            words = new
            old.delegate = nil
            // Before the old one goes, so the keyboard stays up.
            if old.isFirstResponder { new.becomeFirstResponder() }
            old.removeFromSuperview()
        }
    }

    final class Writer: NSObject, UITextViewDelegate {
        var field: WordsField
        var turn: Int
        init(_ field: WordsField) { self.field = field; turn = field.turn }
        func textViewDidBeginEditing(_ view: UITextView) { field.isWriting?.wrappedValue = true }
        func textViewDidEndEditing(_ view: UITextView) { field.isWriting?.wrappedValue = false }
        func textViewDidChange(_ view: UITextView) { field.text = view.written }
    }
}

private extension UITextView {
    /// What you wrote. The end of a word the keyboard guesses, gray after the cursor, is in `text` too: it went along
    /// with a message sent before you took it.
    var written: String {
        guard let guess = markedTextRange, !guess.isEmpty, let cursor = selectedTextRange, cursor.isEmpty, compare(guess.start, to: cursor.start) == .orderedSame,
              let before = textRange(from: beginningOfDocument, to: guess.start), let after = textRange(from: guess.end, to: endOfDocument) else { return text }
        return (text(in: before) ?? "") + (text(in: after) ?? "")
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
    /// With its name beside it.
    var isWide = false
    var body: some View {
        PhotosPicker(selection: $photos.picked, maxSelectionCount: Photos.most, matching: .images) {
            if isWide {
                Label("Add Photos", systemImage: "photo").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted).frame(minHeight: 44).contentShape(.rect)
            } else {
                Label("Add Photos", systemImage: "photo").labelStyle(.iconOnly).font(.system(size: 19)).foregroundStyle(Ink.muted).frame(width: 44, height: 44).contentShape(.rect)
            }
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
