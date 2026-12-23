import Foundation
import Observation
import ShannonCore

/// What came out of a Claude turn, in a few words each: "Speed improved · ~2 s faster", "10 layouts"
/// (a link). Asked of Haiku through the user's own `claude` once the turn ends, so the session itself
/// never changes; the full answer stays one click away.
struct OutcomePill: Codable, Hashable, Identifiable {
    var label: String
    var detail: String?
    var url: String?
    var id: String { label + (detail ?? "") + (url ?? "") }
    var link: URL? { url.flatMap(URL.init(string:)).flatMap { ["http", "https", "file"].contains($0.scheme ?? "") ? $0 : nil } }
}

@MainActor
@Observable
final class OutcomeStore {
    static let shared = OutcomeStore()

    enum State: Equatable {
        case working
        case done([OutcomePill])
        case failed
    }

    /// By turn: transcript path + the turn's id.
    private(set) var states: [String: State] = [:]

    static func key(path: String, turn: Int) -> String { "\(path)#\(turn)" }

    func state(_ key: String) -> State? { states[key] }

    /// What came out of the last finished turn of a conversation, once summed up.
    func latest(path: String) -> [OutcomePill]? {
        guard let key = lastKey[path], case .done(let pills)? = states[key], !pills.isEmpty else { return nil }
        return pills
    }
    private var lastKey: [String: String] = [:]

    /// Asks for the pills of a finished turn, once. Only of Claude's own answers: another AI's never go to Claude.
    func request(_ key: String, prompt: String, answer: String, by ai: AIProvider) {
        if let path = key.split(separator: "#").first.map(String.init), lastKey[path] != key { lastKey[path] = key }
        guard states[key] == nil else { return }
        guard ai == .claude, QuickClaude.path != nil else { states[key] = .failed; return }
        states[key] = .working
        let input = Self.instructions(prompt: prompt, answer: answer)
        Task.detached(priority: .utility) {
            let pills = Self.run(input)
            await MainActor.run {
                OutcomeStore.shared.states[key] = pills.map { .done($0) } ?? .failed
            }
        }
    }

    // MARK: Asking Haiku

    nonisolated private static let schema = #"{"type":"object","properties":{"pills":{"type":"array","maxItems":3,"items":{"type":"object","properties":{"label":{"type":"string"},"detail":{"type":"string"},"url":{"type":"string"}},"required":["label"]}}},"required":["pills"]}"#

    nonisolated private static func instructions(prompt: String, answer: String) -> String {
        """
        A user asked Claude for something and Claude answered. Pick only what the user vitally needs to \
        know from the answer, judged by what they asked: the result they wanted, the thing they asked for and \
        where it is, or something they must do next. Usually 1 or 2 pills, never more than 3. Skip background, \
        trivia and anything they didn't ask about. Two pills never say the same thing.
        Each is a pill: "label" at most 4 words, plain (like "Speed improved" or "10 layouts"); "detail" \
        optional, at most 4 words, only a number or fact from the answer (like "~2 s faster"); "url" only when \
        the answer gives a link to the thing itself. Use only facts in the answer. No emoji.

        What the user asked:
        \(prompt.prefix(2000))

        Claude's answer:
        \(answer.prefix(8000))
        """
    }

    nonisolated private static func run(_ instructions: String) -> [OutcomePill]? {
        guard let list = QuickClaude.ask(instructions, schema: schema)?["pills"] as? [[String: Any]] else { return nil }
        let pills = list.compactMap { item -> OutcomePill? in
            guard let label = (item["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
            let detail = (item["detail"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = (item["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return OutcomePill(label: label, detail: detail?.isEmpty == false ? detail : nil, url: url?.isEmpty == false ? url : nil)
        }
        return Array(pills.prefix(3))
    }
}

/// One short question to Haiku through your own `claude`, on its own: no tools, no session kept, none of your
/// settings. Off the main thread.
enum QuickClaude {
    /// The `claude` command line tool, where its installers put it.
    static let path: String? = {
        #if DEBUG
        // A test copy told of a stand-in never starts the real one.
        if let fake = ProcessInfo.processInfo.environment["SHANNON_CLAUDE"] { return fake }
        #endif
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin/claude", home + "/.claude/local/claude", home + "/.npm-global/bin/claude",
                home + "/.bun/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    /// The answer, in the shape `schema` asks for; `input` is what it's about, given on standard input.
    static func ask(_ question: String, schema: String, input: String? = nil) -> [String: Any]? {
        guard let path else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["-p", "--model", "haiku", "--no-session-persistence", "--tools", "",
                             "--strict-mcp-config", "--setting-sources", "", "--output-format", "json",
                             "--json-schema", schema, question]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        let out = Pipe(), inlet = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = input == nil ? FileHandle.nullDevice : inlet
        do { try process.run() } catch { return nil }
        if let input {
            DispatchQueue.global(qos: .userInitiated).async {
                _ = fcntl(inlet.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                try? inlet.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                try? inlet.fileHandleForWriting.close()
            }
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["is_error"] as? Bool) != true else { return nil }
        return root["structured_output"] as? [String: Any]
    }
}
