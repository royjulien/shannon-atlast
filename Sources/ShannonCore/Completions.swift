import Foundation

/// What Chat's message field can complete, like Claude Code's own prompt:
/// `/` commands and `@` files.
public struct Completion: Equatable, Sendable, Identifiable {
    /// What replaces the token being typed ("/effort", "@Sources/App.swift").
    public let insert: String
    public let detail: String?
    /// Someone to ask ("@Codex"), with its mark.
    public let ai: AIProvider?
    public var id: String { insert }

    public init(insert: String, detail: String? = nil, ai: AIProvider? = nil) { self.insert = insert; self.detail = detail; self.ai = ai }
}

public enum SlashCommands {
    /// Claude Code's own commands.
    static let builtIn: [Completion] = [
        ("/add-dir", "Add a working directory"), ("/agents", "Manage subagents"),
        ("/btw", "Ask a side question without adding it to the conversation"), ("/clear", "Start a new conversation"),
        ("/compact", "Summarize the conversation to free context"), ("/config", "Open settings"),
        ("/context", "Show what fills the context"), ("/cost", "Show token use"), ("/doctor", "Check your installation"),
        ("/effort", "Set reasoning effort"), ("/exit", "Quit Claude Code"), ("/export", "Export the conversation"),
        ("/focus", "Show hidden messages"), ("/help", "Show help"), ("/hooks", "Manage hooks"),
        ("/init", "Write a CLAUDE.md for this project"), ("/login", "Sign in"), ("/logout", "Sign out"),
        ("/mcp", "Manage MCP servers"), ("/memory", "Edit memory files"), ("/model", "Switch model"),
        ("/permissions", "Manage permissions"), ("/plugin", "Manage plugins"), ("/release-notes", "What's new"),
        ("/resume", "Resume a conversation"), ("/review", "Review a pull request"), ("/rewind", "Go back to an earlier point"),
        ("/security-review", "Review pending changes for security issues"), ("/status", "Show status"),
        ("/statusline", "Set up the status line"), ("/tasks", "Show background tasks"), ("/todos", "Show the todo list"),
        ("/usage", "Show plan usage"), ("/vim", "Toggle vim keys"),
    ].map { Completion(insert: $0.0, detail: $0.1) }

    /// Claude Code's own commands first, then yours, then skills: from `~/.claude`, every
    /// `.claude` from the project folder up to (not including) your home folder, and
    /// installed plugins (`plugin:name`). Commands are `commands/**/*.md` (subfolders become
    /// `folder:name`), skills `skills/<name>/SKILL.md`.
    public static func all(projectFolder: String?) -> [Completion] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var roots: [(url: URL, prefix: String)] = [(home.appendingPathComponent(".claude"), "")]
        var folder = projectFolder.map { URL(fileURLWithPath: $0).standardizedFileURL }
        while let f = folder, f.path != home.path, f.path != "/" {
            roots.append((f.appendingPathComponent(".claude"), ""))
            folder = f.deletingLastPathComponent()
        }
        roots += plugins(home: home)
        var commands: [Completion] = [], skills: [Completion] = []
        for root in roots {
            commands += Self.commands(in: root.url.appendingPathComponent("commands"), prefix: root.prefix)
            skills += Self.skills(in: root.url.appendingPathComponent("skills"), prefix: root.prefix)
        }
        var seen = Set<String>()
        return (builtIn + commands + skills).filter { seen.insert($0.insert).inserted }
    }

    /// Installed plugins' folders, with their "name:" prefix.
    private static func plugins(home: URL) -> [(url: URL, prefix: String)] {
        let file = home.appendingPathComponent(".claude/plugins/installed_plugins.json")
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let plugins = json["plugins"] as? [String: [[String: Any]]] else { return [] }
        return plugins.sorted { $0.key < $1.key }.compactMap { key, installs in
            guard let path = installs.first?["installPath"] as? String else { return nil }
            let name = key.split(separator: "@").first.map(String.init) ?? key
            return (URL(fileURLWithPath: path), name + ":")
        }
    }

    /// Choices for a command's argument, offered once its name and a space are typed.
    static let arguments: [String: [Completion]] = ([
        "/model": [("opus", "Most capable"), ("sonnet", "Fast and capable"), ("haiku", "Fastest"),
                   ("fable", "Claude Fable"), ("default", "Your plan's default")],
        "/effort": [("low", nil), ("medium", nil), ("high", nil), ("xhigh", nil), ("max", nil)],
    ] as [String: [(String, String?)]]).mapValues { $0.map { Completion(insert: $0.0, detail: $0.1) } }

    /// For "/model so": the matching choices, each inserting the whole line ("/model sonnet").
    public static func argumentChoices(for draft: String) -> [Completion] {
        let parts = draft.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let choices = arguments[String(parts[0])], !parts[1].contains(" ") else { return [] }
        let typed = parts[1].lowercased()
        return choices.filter { typed.isEmpty || $0.insert.hasPrefix(typed) }
            .map { Completion(insert: parts[0] + " " + $0.insert, detail: $0.detail) }
    }

    /// Commands that, typed with nothing after them, open a dialog in the terminal
    /// (a picker or panel) instead of answering in the conversation. `/btw` always does.
    static let dialogs: Set<String> = [
        "/add-dir", "/agents", "/config", "/doctor", "/effort", "/export", "/help", "/hooks", "/ide", "/login",
        "/mcp", "/memory", "/model", "/output-style", "/permissions", "/plugin", "/resume", "/rewind",
        "/status", "/tasks", "/terminal-setup", "/theme", "/usage",
    ]

    public static func opensDialog(_ text: String) -> Bool {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ", maxSplits: 1)
        guard let name = parts.first.map(String.init) else { return false }
        return name == "/btw" || (parts.count == 1 && dialogs.contains(name))
    }

    /// Commands starting with what's typed (without its "/"), then ones containing it.
    public static func matching(_ typed: String, in all: [Completion], limit: Int = 60) -> [Completion] {
        let q = typed.lowercased()
        let prefix = all.filter { $0.insert.dropFirst().lowercased().hasPrefix(q) }
        let contains = all.filter { !$0.insert.dropFirst().lowercased().hasPrefix(q) && $0.insert.lowercased().contains(q) }
        return Array((prefix + contains).prefix(limit))
    }

    private static func commands(in folder: URL, prefix: String) -> [Completion] {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "md" }.map { url in
            let relative = url.path.dropFirst(folder.path.count + 1).dropLast(3)
            return Completion(insert: "/" + prefix + relative.replacingOccurrences(of: "/", with: ":"), detail: description(of: url))
        }
    }

    private static func skills(in folder: URL, prefix: String) -> [Completion] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.sorted().compactMap { name in
            let file = folder.appendingPathComponent(name).appendingPathComponent("SKILL.md")
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            return Completion(insert: "/" + prefix + name, detail: description(of: file))
        }
    }

    /// The `description:` of a Markdown file's front matter, shortened to a line.
    static func description(of url: URL) -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8), text.hasPrefix("---") else { return nil }
        for line in text.split(separator: "\n").dropFirst().prefix(30) {
            if line.hasPrefix("---") { break }
            if line.hasPrefix("description:") {
                let d = line.dropFirst("description:".count).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                return d.count > 90 ? String(d.prefix(90)) + "…" : d
            }
        }
        return nil
    }
}

/// The project's files for `@` mentions: a capped walk that skips hidden folders and
/// build output.
public enum FileIndex {
    static let skipped: Set<String> = ["node_modules", ".build", "build", "dist", "DerivedData", "Pods", "target", "vendor"]

    public static func files(in folder: String, limit: Int = 8000) -> [String] {
        let root = URL(fileURLWithPath: folder)
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var out: [String] = []
        for case let url as URL in walker {
            if skipped.contains(url.lastPathComponent) { walker.skipDescendants(); continue }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                if walker.level > 8 { walker.skipDescendants() }
                continue
            }
            out.append(String(url.path.dropFirst(root.path.count + 1)))
            if out.count >= limit { break }
        }
        return out
    }

    /// Files whose name starts with the query first, then names containing it, then paths.
    public static func matching(_ query: String, in files: [String], limit: Int = 8) -> [Completion] {
        let q = query.lowercased()
        func name(_ p: String) -> String { (p as NSString).lastPathComponent.lowercased() }
        var ranked: [(Int, String)] = []
        for f in files {
            let n = name(f)
            let rank = q.isEmpty ? 2 : n.hasPrefix(q) ? 0 : n.contains(q) ? 1 : f.lowercased().contains(q) ? 2 : -1
            if rank >= 0 { ranked.append((rank, f)) }
        }
        ranked.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.count < $1.1.count }
        return ranked.prefix(limit).map { Completion(insert: "@" + $0.1, detail: nil) }
    }
}
