import Foundation

/// What was in a message field and is gone without being sent: kept until the next message goes, to bring it back.
public struct DraftMemory: Codable, Equatable, Sendable {
    /// The longest it was since the field was last empty: words are often deleted one at a time.
    private var longest = ""
    public private(set) var cleared: String?

    /// Less than this is quicker to type again.
    public static let worthKeeping = 12

    public init() {}

    /// The field holds this now.
    public mutating func wrote(_ text: String) {
        guard text.isEmpty else {
            if text.count >= longest.count { longest = text }
            return
        }
        if longest.trimmingCharacters(in: .whitespacesAndNewlines).count >= Self.worthKeeping { cleared = longest }
        longest = ""
    }

    /// It went, or was brought back: nothing to keep.
    public mutating func sent() { self = DraftMemory() }
}

/// A message not sent yet, as it's kept on disk.
public struct KeptDraft: Codable, Equatable, Sendable {
    public var text = ""
    public var files: [String] = []
    public var memory = DraftMemory()
    /// Messages the AI didn't take.
    public var unsent: [String] = []

    public init(text: String = "", files: [String] = [], memory: DraftMemory = DraftMemory(), unsent: [String] = []) {
        self.text = text; self.files = files; self.memory = memory; self.unsent = unsent
    }

    public var isEmpty: Bool { words.isEmpty && files.isEmpty && memory.cleared == nil }
    /// All that's left to send, one after the other.
    public var words: String { (unsent + [text]).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "\n\n") }
}

/// One from a chat that was closed.
public struct ClosedDraft: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var draft: KeptDraft
    /// The chat's name, and what opens it again if anything was said in it.
    public var chat: String
    public var session: AgentSessionRef?
    public var ai: AIProvider
    public var folder: String?
    public var project: UUID?

    public init(draft: KeptDraft, chat: String, session: AgentSessionRef?, ai: AIProvider, folder: String?, project: UUID?) {
        self.draft = draft; self.chat = chat; self.session = session; self.ai = ai; self.folder = folder; self.project = project
    }
}

/// The messages not sent yet, on disk beside the layout: they come back with their chats.
public struct DraftStore: Codable, Equatable, Sendable {
    public var chats: [UUID: KeptDraft] = [:]
    public private(set) var closed: [ClosedDraft] = []
    static let most = 30

    public init() {}

    /// A chat closed with something in its field. The newest first.
    public mutating func keep(_ draft: ClosedDraft) {
        guard !draft.draft.words.isEmpty else { return }
        closed.insert(draft, at: 0)
        if closed.count > Self.most { closed.removeLast(closed.count - Self.most) }
    }

    /// Back in a chat, or thrown away.
    @discardableResult
    public mutating func take(_ id: UUID) -> ClosedDraft? {
        closed.firstIndex { $0.id == id }.map { closed.remove(at: $0) }
    }

    /// What was in the field of a conversation when it was closed, all of it.
    public mutating func take(session: String) -> KeptDraft? {
        let its = closed.filter { $0.session?.sessionID == session }
        guard !its.isEmpty else { return nil }
        closed.removeAll { $0.session?.sessionID == session }
        return KeptDraft(text: its.reversed().map(\.draft.words).joined(separator: "\n\n"), files: its.reversed().flatMap(\.draft.files))
    }

    public static func load(_ url: URL) -> DraftStore {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(DraftStore.self, from: $0) } ?? DraftStore()
    }

    /// Only you can read it.
    public func save(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
