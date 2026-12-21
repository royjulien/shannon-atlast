import AppKit
import SwiftUI
import Observation

/// Connects Atlast to Claude apps without the Terminal: it registers Atlast's connector
/// (atlast-mcp, inside the app) in each app's MCP settings and keeps the path up to date.
@MainActor @Observable
final class ClaudeConnector {
    enum Status: Equatable {
        case checking, notInstalled, notConnected, connected, connecting, failed(String)
    }

    var code: Status = .checking
    var desktop: Status = .checking
    var desktopNeedsRestart = false

    static let shimPath = Bundle.main.bundleURL.appending(path: "Contents/MacOS/atlast-mcp").path
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let codeConfig = home.appending(path: ".claude.json")
    private static let desktopConfig = home.appending(path: "Library/Application Support/Claude/claude_desktop_config.json")
    private static let desktopBundleID = "com.anthropic.claudefordesktop"
    private static let cliCandidates = [".local/bin/claude", ".claude/local/claude", ".npm-global/bin/claude", ".bun/bin/claude"]
        .map { home.appending(path: $0).path } + ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"]

    var anyConnected: Bool { code == .connected || desktop == .connected }

    // MARK: Status

    func refresh() {
        code = codeStatus()
        desktop = desktopStatus()
        // The test copy never touches Claude's settings: they belong to the real Atlast.
        guard !Atlast.isTestCopy else { return }
        // The app moved (e.g. into /Applications): quietly point existing connections at the new place.
        if registeredPath(in: Self.codeConfig, key: "mcpServers").map({ $0 != Self.shimPath }) == true { connectCode() }
        if registeredPath(in: Self.desktopConfig, key: "mcpServers").map({ $0 != Self.shimPath }) == true { connectDesktop() }
    }

    private func codeStatus() -> Status {
        if registeredPath(in: Self.codeConfig, key: "mcpServers") == Self.shimPath { return .connected }
        let installed = cliPath != nil || FileManager.default.fileExists(atPath: Self.codeConfig.path)
        return installed ? .notConnected : .notInstalled
    }

    private func desktopStatus() -> Status {
        if registeredPath(in: Self.desktopConfig, key: "mcpServers") == Self.shimPath { return .connected }
        let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.desktopBundleID) != nil
        return installed ? .notConnected : .notInstalled
    }

    private var cliPath: String? {
        Self.cliCandidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func registeredPath(in file: URL, key: String) -> String? {
        guard let data = try? Data(contentsOf: file),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let servers = root[key] as? [String: Any],
              let atlast = servers["atlast"] as? [String: Any] else { return nil }
        return atlast["command"] as? String
    }

    // MARK: Connect

    /// Claude Code: uses its own `claude mcp add` when found, else writes the same entry to ~/.claude.json.
    func connectCode() {
        guard !Atlast.isTestCopy else { return }
        code = .connecting
        let shim = Self.shimPath
        let cli = cliPath
        Task {
            var ok = false
            if let cli {
                ok = await Self.run(cli, ["mcp", "remove", "--scope", "user", "atlast"], allowFailure: true) != nil
                ok = await Self.run(cli, ["mcp", "add", "--scope", "user", "atlast", "--", shim]) != nil
            }
            if !ok {
                ok = Self.writeServer(to: Self.codeConfig, entry: ["type": "stdio", "command": shim, "args": [], "env": [:]])
            }
            code = ok ? codeStatus() : .failed("Couldn't update Claude Code's settings.")
        }
    }

    /// Claude desktop: adds Atlast to its MCP config. It reads that file when it starts.
    func connectDesktop() {
        guard !Atlast.isTestCopy else { return }
        desktop = .connecting
        let ok = Self.writeServer(to: Self.desktopConfig, entry: ["command": Self.shimPath, "args": []])
        desktop = ok ? desktopStatus() : .failed("Couldn't update Claude's settings.")
        if ok { desktopNeedsRestart = NSRunningApplication.runningApplications(withBundleIdentifier: Self.desktopBundleID).first != nil }
    }

    func restartDesktop() {
        desktopNeedsRestart = false
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.desktopBundleID)
        running.forEach { $0.terminate() }
        Task {
            for _ in 0..<50 where running.contains(where: { !$0.isTerminated }) {
                try? await Task.sleep(for: .milliseconds(100))
            }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.desktopBundleID) {
                OtherApp.launch(url)
            }
        }
    }

    /// The one-line command for any other app or terminal that speaks MCP.
    static var command: String {
        let path = shimPath.contains(" ") ? "\"\(shimPath)\"" : shimPath
        return "claude mcp add atlast -- \(path)"
    }

    func copySetup() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.command, forType: .string)
    }

    // MARK: Helpers

    private static func writeServer(to file: URL, entry: [String: Any]) -> Bool {
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: file) {
            guard let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
            root = existing
            // Keep a one-time backup of the user's file before the first change.
            let backup = file.appendingPathExtension("atlast-backup")
            if !FileManager.default.fileExists(atPath: backup.path) { try? data.write(to: backup) }
        }
        var servers = root["mcpServers"] as? [String: Any] ?? [:]
        servers["atlast"] = entry
        root["mcpServers"] = servers
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .withoutEscapingSlashes]) else { return false }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? data.write(to: file, options: .atomic)) != nil
    }

    /// Runs a command off the main thread; returns its output, or nil if it failed.
    private static func run(_ path: String, _ arguments: [String], allowFailure: Bool = false) async -> String? {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (environment["PATH"] ?? "")
            process.environment = environment
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            guard (try? process.run()) != nil else { return nil }
            process.waitUntilExit()
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            return process.terminationStatus == 0 || allowFailure ? output : nil
        }.value
    }
}
