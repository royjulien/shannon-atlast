import Foundation

/// Why Chat has no messages to show. "Nothing here yet" is only for a chat that has none: an earlier one
/// being opened, or an AI still starting or asking something first, says so.
public enum EmptyChat: Equatable, Sendable {
    /// Its earlier messages are being found or read.
    case reading
    /// The AI isn't ready for a message yet.
    case starting
    /// It asks something before it starts: that shows below.
    case asking
    /// An earlier conversation whose messages aren't on this Mac.
    case lost
    case new

    public static func of(_ agent: AgentSnapshot?, asks: Bool, fieldUp: Bool, now: Date = Date()) -> EmptyChat {
        guard let agent else { return .starting }
        let age = now.timeIntervalSince(agent.startedAt ?? .distantPast)
        if agent.readingBack, age < 20, !asks { return .reading }
        if asks { return .asking }
        // Claude resumed a session that never had a message: it's new. Its file is there, with nothing said in it.
        if agent.resumed, agent.transcriptPath == nil, fieldUp, agent.ai != nil { return .lost }
        return fieldUp || age > 30 ? .new : .starting
    }

    public func words(_ name: String, resumed: Bool) -> String {
        switch self {
        case .reading: "Reading the conversation…"
        case .starting: "Starting \(name)…"
        case .asking: resumed ? "\(name) needs an answer below before it opens this chat." : "\(name) needs an answer below before it starts."
        case .lost: "The earlier messages of this chat aren’t on this Mac any more. New ones show here."
        case .new: "Nothing here yet. Ask \(name) something below."
        }
    }

    public var isBusy: Bool { self == .reading || self == .starting }
}
