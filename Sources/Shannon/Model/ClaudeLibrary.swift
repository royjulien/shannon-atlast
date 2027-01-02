import Foundation
import Observation
import ShannonCore

/// What Claude made in your chats on this Mac (Library, Design) and the tasks it scheduled on Claude's
/// servers (Scheduled), from the chats' own files. The first look reads them all (a few seconds); after
/// that only what was added, and the result is kept between launches.
@MainActor
@Observable
final class ClaudeLibrary {
    static let shared = ClaudeLibrary()

    /// What's listed: what Claude made, less what you removed from the list.
    var things: [MadeThing] { hidden.isEmpty ? found : found.filter { !hidden.contains($0.id) } }
    private var found: [MadeThing] = []
    /// Removed from the Library by you (it stays on claude.ai).
    private var hidden = Set(UserDefaults.standard.stringArray(forKey: "libraryHidden") ?? [])
    private(set) var cloudTasks: [CloudTask] = []
    /// Reading for the first time: nothing to show yet.
    private(set) var firstLook = true
    private(set) var reading = false
    @ObservationIgnored private var index = MadeIndex()
    @ObservationIgnored private var titles: [String: String] = [:]
    @ObservationIgnored private var again = false
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var folder: URL?

    /// Where Claude Code keeps its chats. `CLAUDE_CONFIG_DIR` moves it.
    nonisolated static var chats: URL {
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir).appendingPathComponent("projects")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    }

    private var saved: URL? { folder?.appendingPathComponent("made.json") }

    func start(folder: URL) {
        self.folder = folder
        MadePictures.shared.start(folder: folder)
        refresh()
    }

    func remove(_ thing: MadeThing) {
        hidden.insert(thing.id)
        UserDefaults.standard.set(Array(hidden), forKey: "libraryHidden")
        MadePictures.shared.forget(thing.id)
    }

    /// The name a session goes by, if it has one.
    func title(ofSession id: String) -> String? { titles[id] }

    /// Reads what's new. Asked again while reading, it reads once more after.
    func refresh() {
        guard !reading else { again = true; return }
        reading = true
        let saved = saved, wasLoaded = loaded, start = index
        Task.detached(priority: .utility) {
            var index = start
            if !wasLoaded, let saved, let data = try? Data(contentsOf: saved),
               let kept = try? JSONDecoder().decode(MadeIndex.self, from: data), kept.version == MadeIndex.version {
                index = kept
                await MainActor.run { ClaudeLibrary.shared.show(index) }
            }
            let changed = index.refresh(root: Self.chats)
            if changed, let saved {
                try? FileManager.default.createDirectory(at: saved.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(index).write(to: saved, options: .atomic)
            }
            await MainActor.run {
                let library = ClaudeLibrary.shared
                library.show(index)
                library.reading = false
                library.firstLook = false
                if library.again { library.again = false; library.refresh() }
            }
        }
    }

    var sessionTitles: [String: String] { index.sessionTitles }

    private func show(_ index: MadeIndex) {
        self.index = index
        loaded = true
        let things = index.things, tasks = index.cloudTasks
        var titles: [String: String] = [:]
        for id in Set(things.map(\.session) + tasks.map(\.session)) { titles[id] = index.title(ofSession: id) }
        self.titles = titles
        if things != found { found = things }
        if tasks != self.cloudTasks { self.cloudTasks = tasks }
        if !things.isEmpty || !tasks.isEmpty { firstLook = false }
    }
}
