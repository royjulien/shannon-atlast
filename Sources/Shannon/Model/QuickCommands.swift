import Foundation
import Observation

/// A saved command, with a name if you gave it one: typed into the current tab (a shell or a
/// Claude Code prompt alike) and, unless turned off, run with Return.
struct QuickCommand: Identifiable, Codable, Equatable {
    var id = UUID()
    /// What to call it; nil: the command itself.
    var name: String?
    var text: String
    var pressReturn = true

    var title: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? text }
}

/// Your saved commands, kept in UserDefaults.
@MainActor
@Observable
final class QuickCommands {
    private(set) var items: [QuickCommand]

    private static let key = "quickCommands"
    /// None to start with: you add your own.
    static let defaults: [QuickCommand] = []

    init() {
        items = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([QuickCommand].self, from: $0) } ?? Self.defaults
    }

    func add(_ text: String, name: String? = nil) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        items.append(QuickCommand(name: name?.trimmingCharacters(in: .whitespacesAndNewlines), text: t))
        save()
    }

    func update(_ command: QuickCommand) {
        guard let i = items.firstIndex(where: { $0.id == command.id }) else { return }
        items[i] = command
        save()
    }

    func remove(_ command: QuickCommand) {
        items.removeAll { $0.id == command.id }
        save()
    }

    func move(_ command: QuickCommand, by offset: Int) {
        guard let i = items.firstIndex(where: { $0.id == command.id }), items.indices.contains(i + offset) else { return }
        items.swapAt(i, i + offset)
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: Self.key)
    }
}
