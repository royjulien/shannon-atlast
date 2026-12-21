import Foundation
import Observation
import ShannonCore

/// Claude Code's plugins (Plugins): what's installed, on or off, and what the marketplaces offer, through
/// `claude plugin`. A change counts for sessions started after it.
@MainActor
@Observable
final class PluginShelf {
    static let shared = PluginShelf()

    struct Installed: Identifiable, Hashable {
        /// `name@marketplace`
        let id: String
        var name: String
        var marketplace: String
        var description: String?
        var enabled: Bool
        var scope: String
    }

    struct Offered: Identifiable, Hashable {
        let id: String
        var name: String
        var marketplace: String
        var description: String
        var installs: Int
    }

    private(set) var installed: [Installed] = []
    private(set) var offered: [Offered] = []
    private(set) var loading = false
    private(set) var loadedOnce = false
    /// Plugins being turned on or off, installed or removed.
    private(set) var busy: Set<String> = []
    private(set) var problem: String?
    /// Plugins changed since the sessions you have open started.
    var changedSince = false

    private var claude: String? { OutcomeStore.claudePath }

    /// "pdf-tools" → "Pdf tools"
    static func displayName(_ name: String) -> String {
        let words = name.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    func load() {
        guard !loading else { return }
        guard let claude else { problem = "Claude Code isn’t installed, so there are no plugins to show."; return }
        loading = true
        problem = nil
        Task.detached(priority: .userInitiated) {
            let result = Self.run(claude, ["plugin", "list", "--json", "--available"], timeout: 60)
            await MainActor.run {
                let shelf = PluginShelf.shared
                shelf.loading = false
                shelf.loadedOnce = true
                guard let data = result.output, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    shelf.problem = "Couldn’t read your plugins. " + (result.error ?? "")
                    return
                }
                shelf.take(object)
            }
        }
    }

    private func take(_ object: [String: Any]) {
        let available = (object["available"] as? [[String: Any]] ?? []).compactMap { p -> Offered? in
            guard let id = p["pluginId"] as? String, let name = p["name"] as? String else { return nil }
            return Offered(id: id, name: name, marketplace: p["marketplaceName"] as? String ?? "",
                           description: (p["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                           installs: p["installCount"] as? Int ?? 0)
        }
        let byID = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        installed = (object["installed"] as? [[String: Any]] ?? []).compactMap { p -> Installed? in
            // Claude Code's own, built in: not yours to turn off or remove.
            guard let id = p["id"] as? String, !id.hasSuffix("@builtin"), p["scope"] as? String != "builtin" else { return nil }
            let parts = id.split(separator: "@", maxSplits: 1).map(String.init)
            var description = byID[id]?.description
            if description?.isEmpty != false, let path = p["installPath"] as? String {
                let manifest = URL(fileURLWithPath: path).appendingPathComponent(".claude-plugin/plugin.json")
                if let data = try? Data(contentsOf: manifest), let m = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    description = m["description"] as? String
                }
            }
            return Installed(id: id, name: parts.first ?? id, marketplace: parts.count > 1 ? parts[1] : "",
                             description: description, enabled: p["enabled"] as? Bool ?? false, scope: p["scope"] as? String ?? "user")
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let have = Set(installed.map(\.id))
        offered = available.filter { !have.contains($0.id) }.sorted { $0.installs > $1.installs }
    }

    func setEnabled(_ plugin: Installed, _ on: Bool) {
        change(plugin.id, ["plugin", on ? "enable" : "disable", plugin.id, "--json", "--scope", plugin.scope]) { shelf in
            if let i = shelf.installed.firstIndex(where: { $0.id == plugin.id }) { shelf.installed[i].enabled = on }
        }
    }

    /// Installs it, or says to finish in a session when the marketplace wants you to approve something first.
    func install(_ plugin: Offered, needsYou: @escaping @MainActor (String) -> Void) {
        change(plugin.id, ["plugin", "install", plugin.id, "--json"], failed: { why in
            // Only when it waits for your approval; anything else is said here.
            if why.contains("-y") || why.lowercased().contains("confirm") || why.lowercased().contains("approve") {
                needsYou("claude plugin install " + AgentSessionRef.shellQuote(plugin.id))
            } else {
                PluginShelf.shared.problem = "Couldn’t add \(Self.displayName(plugin.name)): \(why)"
            }
        }) { shelf in
            shelf.offered.removeAll { $0.id == plugin.id }
            shelf.installed.append(Installed(id: plugin.id, name: plugin.name, marketplace: plugin.marketplace,
                                             description: plugin.description, enabled: true, scope: "user"))
            shelf.installed.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    func remove(_ plugin: Installed) {
        change(plugin.id, ["plugin", "uninstall", plugin.id, "--json", "--scope", plugin.scope]) { shelf in
            shelf.installed.removeAll { $0.id == plugin.id }
        }
    }

    private func change(_ id: String, _ arguments: [String], failed: (@MainActor (String) -> Void)? = nil,
                        done: @escaping @MainActor (PluginShelf) -> Void) {
        guard let claude, !busy.contains(id) else { return }
        busy.insert(id)
        problem = nil
        Task.detached(priority: .userInitiated) {
            let result = Self.run(claude, arguments, timeout: 180)
            await MainActor.run {
                let shelf = PluginShelf.shared
                shelf.busy.remove(id)
                if result.ok {
                    done(shelf)
                    shelf.changedSince = true
                } else if let failed {
                    failed(result.error ?? "")
                } else {
                    shelf.problem = result.error.map { "That didn’t work: \($0)" } ?? "That didn’t work."
                }
            }
        }
    }

    struct Result: Sendable { var ok: Bool; var output: Data?; var error: String? }

    nonisolated static func run(_ claude: String, _ arguments: [String], timeout: TimeInterval) -> Result {
        let process = Process(), out = Pipe(), err = Pipe()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = arguments
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return Result(ok: false, error: error.localizedDescription) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if process.isRunning { process.terminate() } }
        // Both pipes at once, so a full one can't stall the other.
        final class Box: @unchecked Sendable { var data = Data() }
        let errBox = Box()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { errBox.data = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        let errData = errBox.data
        process.waitUntilExit()
        // A --json answer says how it went on its last line; "already on" is as good as done.
        let json = (try? JSONSerialization.jsonObject(with: data.split(separator: 0x0A).last.map { Data($0) } ?? Data())) as? [String: Any]
        let ok = process.terminationStatus == 0 || json?["alreadyInGoalState"] as? Bool == true
        var message: String?
        if !ok {
            // The marketplace showed a command that needs your approval (-y).
            if json?["shownCommand"] != nil { return Result(ok: false, output: data, error: "needs your approval (-y)") }
            message = (json?["message"] as? String) ?? (json?["error"] as? String)
                ?? String(decoding: errData, as: UTF8.self).split(separator: "\n").first.map(String.init)
        }
        return Result(ok: ok, output: data, error: message)
    }
}
