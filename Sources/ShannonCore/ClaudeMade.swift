import Foundation

/// A page, design or doc Claude made (or changed) on claude.ai from a chat on this Mac.
public struct MadeThing: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case design, page, doc }
    /// The artifact's slug, or the doc's link.
    public var id: String
    public var kind: Kind
    public var title: String
    public var url: URL
    /// The Claude session that made it (the first that touched it).
    public var session: String
    /// That session's folder.
    public var folder: String?
    public var made: Date
    public var changed: Date
}

/// A task Claude scheduled on Claude's servers (/schedule), as its chats last saw it.
public struct CloudTask: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var cron: String
    public var enabled: Bool
    public var session: String
    public var folder: String?
    /// When a chat last saw it like this.
    public var seen: Date
}

/// What Claude made and scheduled, read from the chats' own files (`~/.claude/projects/*/…jsonl`): each call
/// to make or change a page says what it made and where it is. Nothing is asked of claude.ai. Each file is
/// read once, then only what was added to it.
public struct MadeIndex: Codable, Sendable {
    public static let version = 2
    public var version = MadeIndex.version
    var files: [String: FileState] = [:]

    public init() {}

    /// A call to make or change a page, as one chat's file said.
    struct Touch: Codable, Hashable, Sendable {
        var id: String
        var url: URL
        var title: String?
        /// The artifact type it was made from, if any.
        var type: String?
        var canvas = false
        var doc = false
        var time: Date
        var session: String
    }

    /// What a chat said about a scheduled task: the task as it is, it's gone, or the whole list.
    struct TaskNews: Codable, Hashable, Sendable {
        var time: Date
        var session: String
        var task: CloudTask?
        var gone: String?
        /// A full list: any task not in it is gone.
        var list: [CloudTask]?
    }

    /// A call whose answer hasn't been read yet.
    struct Call: Codable, Hashable, Sendable {
        var tool: String
        var slug: String?
        var title: String?
        var type: String?
        var canvas = false
        var action: String?
        var trigger: String?
        var time: Date
    }

    struct FileState: Codable, Sendable {
        var size: UInt64 = 0
        var modified: Date = .distantPast
        /// Read up to here (the end of the last whole line).
        var offset: UInt64 = 0
        var session: String
        var folder: String?
        var title: String?
        var aiTitle: String?
        var pending: [String: Call] = [:]
        var touches: [Touch] = []
        var deleted: [String: Date] = [:]
        var tasks: [TaskNews] = []
        /// Artifact types that are designs (from the guide's "start from this account's Design type").
        var designTypes: Set<String> = []
        /// The file is gone (Claude Code clears old chats after a month): what it said is kept.
        var gone: Bool?
    }

    // MARK: Reading

    /// Reads what's new in every chat file under `root` (normally `~/.claude/projects`). Files that went away
    /// are forgotten. Returns whether anything changed.
    @discardableResult
    public mutating func refresh(root: URL) -> Bool {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey],
                                         options: [.skipsHiddenFiles]) else { return false }
        var seen = Set<String>(), changed = false
        for case let url as URL in walker where url.pathExtension == "jsonl" {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let path = url.path, size = UInt64(values?.fileSize ?? 0), modified = values?.contentModificationDate ?? .distantPast
            seen.insert(path)
            var state = files[path] ?? FileState(session: Self.session(of: url))
            if state.size == size, state.modified == modified, state.gone != true { continue }
            state.gone = nil
            // Smaller than before: rewritten, so read it again from the start.
            if size < state.offset { state = FileState(session: state.session) }
            state.size = size
            state.modified = modified
            Self.read(url, into: &state)
            files[path] = state
            changed = true
        }
        // A chat file that went away: what it made stays listed, and what it deleted stays deleted.
        for path in Set(files.keys).subtracting(seen) where files[path]?.gone != true {
            guard var state = files[path] else { continue }
            if state.touches.isEmpty, state.deleted.isEmpty, state.tasks.isEmpty, state.designTypes.isEmpty, state.title == nil, state.aiTitle == nil {
                files[path] = nil
            } else {
                state.gone = true
                state.pending = [:]
                files[path] = state
            }
            changed = true
        }
        return changed
    }

    /// `…/<session>.jsonl`, or a subagent's `…/<session>/subagents/agent-….jsonl`.
    static func session(of url: URL) -> String {
        let parent = url.deletingLastPathComponent()
        if parent.lastPathComponent == "subagents" { return parent.deletingLastPathComponent().lastPathComponent }
        return url.deletingPathExtension().lastPathComponent
    }

    static func read(_ url: URL, into state: inout FileState) {
        guard let file = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? file.close() }
        try? file.seek(toOffset: state.offset)
        var carry = Data()
        while true {
            guard let chunk = try? file.read(upToCount: 8 << 20), !chunk.isEmpty else { break }
            var data = carry
            data.append(chunk)
            guard let lastNewline = data.lastIndex(of: 0x0A) else { carry = data; continue }
            let whole = data[data.startIndex...lastNewline]
            read(lines: whole, into: &state)
            state.offset += UInt64(whole.count)
            carry = Data(data[(lastNewline + 1)...])
        }
    }

    /// Lines that can't be about pages or tasks are skipped without being parsed.
    static func read(lines: Data, into state: inout FileState) {
        lines.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            var start = 0
            let count = raw.count
            while start < count {
                let rest = count - start
                let end = memchr(base + start, 0x0A, rest).map { UnsafeRawPointer($0) - base } ?? count
                let line = UnsafeRawBufferPointer(start: base + start, count: end - start)
                if !line.isEmpty { readLine(line, into: &state) }
                start = end + 1
            }
        }
    }

    private static let artifactsTool = Array("claude-artifacts__".utf8)
    private static let docsTool = Array("Claude_Docs__".utf8)
    private static let triggerTool = Array("\"RemoteTrigger\"".utf8)
    private static let toolResult = Array("\"tool_result\"".utf8)
    private static let titleMark = Array("-title\"".utf8)
    private static let cwdMark = Array("\"cwd\":\"".utf8)

    private static func has(_ line: UnsafeRawBufferPointer, _ needle: [UInt8]) -> Bool {
        needle.withUnsafeBytes { n in memmem(line.baseAddress, line.count, n.baseAddress, n.count) != nil }
    }

    private static func readLine(_ line: UnsafeRawBufferPointer, into state: inout FileState) {
        if state.folder == nil, let cwd = quickString(after: cwdMark, in: line) { state.folder = cwd }
        let calls = has(line, artifactsTool) || has(line, docsTool) || has(line, triggerTool)
        let answers = !state.pending.isEmpty && has(line, toolResult)
            && state.pending.keys.contains { has(line, Array($0.utf8)) }
        let titled = has(line, titleMark)
        guard calls || answers || titled,
              let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { return }
        let time = (object["timestamp"] as? String).flatMap(parseDate) ?? state.modified
        switch object["type"] as? String {
        case "custom-title": if let t = object["customTitle"] as? String, !t.isEmpty { state.title = t }
        case "ai-title": if let t = object["aiTitle"] as? String, !t.isEmpty { state.aiTitle = t }
        default: break
        }
        guard let blocks = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return }
        for block in blocks {
            switch block["type"] as? String {
            case "tool_use": call(block, time: time, into: &state)
            case "tool_result": answer(block, time: time, into: &state)
            default: break
            }
        }
    }

    private static func call(_ block: [String: Any], time: Date, into state: inout FileState) {
        guard let id = block["id"] as? String, let name = block["name"] as? String else { return }
        let input = block["input"] as? [String: Any] ?? [:]
        let tool: String
        if name == "RemoteTrigger" { tool = name }
        else if let r = name.range(of: "claude-artifacts__") { tool = String(name[r.upperBound...]) }
        else if let r = name.range(of: "Claude_Docs__") {
            // Only what makes, changes or deletes a doc; reading one isn't making it.
            let verb = String(name[r.upperBound...])
            guard ["batch", "create", "update", "delete"].contains(verb) else { return }
            tool = verb == "delete" ? "doc-delete" : "doc"
        }
        else { return }
        let watched: Set<String> = ["RemoteTrigger", "doc", "doc-delete", "publish_version", "publish_files", "edit_version", "create_from_type",
                                    "delete_artifact", "guide"]
        guard watched.contains(tool) else { return }
        var call = Call(tool: tool, time: time)
        call.slug = input["slug"] as? String
        call.title = (input["title"] as? String) ?? (((input["container"] as? [String: Any])?["create"] as? [String: Any])?["name"] as? String)
        if tool == "create_from_type" { call.type = call.slug; call.slug = nil }
        if tool == "guide" { guard input["intent"] as? String == "design" else { return } }
        if let files = input["files"] as? [[String: Any]] {
            call.canvas = files.contains { ($0["as"] as? String)?.hasSuffix("canvas.json") == true }
        }
        call.action = input["action"] as? String
        call.trigger = input["trigger_id"] as? String
        state.pending[id] = call
    }

    private static func answer(_ block: [String: Any], time: Date, into state: inout FileState) {
        guard let id = block["tool_use_id"] as? String, let call = state.pending.removeValue(forKey: id) else { return }
        guard block["is_error"] as? Bool != true else { return }
        let text = resultText(block["content"])
        switch call.tool {
        case "guide":
            // "Start from this account's Design type. Call create_from_type with slug "…""
            if let slug = firstMatch(#"create_from_type with slug "([0-9a-fA-F-]{36})""#, in: text) { state.designTypes.insert(slug) }
        case "delete_artifact":
            if let slug = call.slug, !text.lowercased().contains("failed") { state.deleted[slug] = time }
        case "doc-delete":
            // Its answer names the doc in its frame, as the others do.
            if let gone = text.range(of: #""frame":"#).flatMap({ firstObject(in: String(text[$0.upperBound...])) })?["slug"] as? String,
               !text.lowercased().contains("refus") { state.deleted[gone] = time }
        case "RemoteTrigger":
            task(call, text: text, time: time, into: &state)
        default:
            // A doc's answer says which doc it is in its "frame".
            let made = call.tool == "doc" ? text.range(of: #""frame":"#).flatMap { firstObject(in: String(text[$0.upperBound...])) } : firstObject(in: text)
            let link = made?["url"] as? String
            guard let link, let url = URL(string: link), url.host == "claude.ai" else { return }
            let slug = (made?["slug"] as? String) ?? call.slug ?? link
            var title = (made?["title"] as? String) ?? call.title
            if title?.trimmingCharacters(in: .whitespaces).isEmpty == true { title = nil }
            let type = call.type ?? ((made?["type"] as? [String: Any])?["slug"] as? String)
            state.touches.append(Touch(id: slug, url: url, title: title, type: type, canvas: call.canvas, doc: call.tool == "doc",
                                       time: time, session: state.session))
        }
    }

    private static func task(_ call: Call, text: String, time: Date, into state: inout FileState) {
        guard text.hasPrefix("HTTP 2") else { return }
        switch call.action {
        case "delete":
            if let id = call.trigger { state.tasks.append(TaskNews(time: time, session: state.session, gone: id)) }
        case "list":
            guard let list = firstObject(in: text)?["data"] as? [[String: Any]] else { return }
            // Only a list that says it's whole.
            guard firstObject(in: text)?["has_more"] as? Bool == false else { return }
            state.tasks.append(TaskNews(time: time, session: state.session,
                                        list: list.compactMap { cloudTask($0, time: time, state: state) }))
        case "create", "update", "get", "run":
            let object = firstObject(in: text)
            guard let trigger = (object?["trigger"] as? [String: Any]) ?? object, let task = cloudTask(trigger, time: time, state: state)
            else { return }
            state.tasks.append(TaskNews(time: time, session: state.session, task: task))
        default: break
        }
    }

    private static func cloudTask(_ t: [String: Any], time: Date, state: FileState) -> CloudTask? {
        // One that runs once has no cron line.
        guard let id = t["id"] as? String, id.hasPrefix("trig") else { return nil }
        let cron = t["cron_expression"] as? String ?? ""
        let ended = (t["ended_reason"] as? String).map { !$0.isEmpty } ?? false
        return CloudTask(id: id, name: (t["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Scheduled task", cron: cron,
                         enabled: (t["enabled"] as? Bool ?? true) && !ended, session: state.session, folder: state.folder, seen: time)
    }

    // MARK: What it adds up to

    /// Everything made, newest change first. A thing deleted after its last change is left out.
    public var things: [MadeThing] {
        let all = files.values
        let designTypes = all.reduce(into: Set<String>()) { $0.formUnion($1.designTypes) }
        let deleted = all.reduce(into: [String: Date]()) { out, f in f.deleted.forEach { out[$0] = max(out[$0] ?? .distantPast, $1) } }
        // A session's folder is its own file's; a helper it started may have worked somewhere else.
        var folders: [String: String] = [:]
        for (_, f) in files.sorted(by: { Self.isHelper($0.key) && !Self.isHelper($1.key) }) {
            if let folder = f.folder { folders[f.session] = folder }
        }
        let touches = all.flatMap(\.touches).sorted { $0.time < $1.time }
        var out: [String: MadeThing] = [:]
        var traits: [String: (type: String?, canvas: Bool, doc: Bool)] = [:]
        for t in touches {
            var trait = traits[t.id] ?? (nil, false, false)
            trait.type = trait.type ?? t.type
            trait.canvas = trait.canvas || t.canvas
            trait.doc = trait.doc || t.doc
            traits[t.id] = trait
            if var thing = out[t.id] {
                thing.changed = t.time
                thing.url = t.url
                if let title = t.title { thing.title = title }
                out[t.id] = thing
            } else {
                out[t.id] = MadeThing(id: t.id, kind: .page, title: t.title ?? "Untitled", url: t.url, session: t.session,
                                      folder: folders[t.session], made: t.time, changed: t.time)
            }
        }
        for (id, trait) in traits {
            out[id]?.kind = trait.doc ? .doc : trait.canvas || trait.type.map(designTypes.contains) == true ? .design : .page
        }
        return out.values
            .filter { thing in deleted[thing.id].map { $0 < thing.changed } ?? true }
            .sorted { $0.changed != $1.changed ? $0.changed > $1.changed : $0.id < $1.id }
    }

    /// Tasks scheduled on Claude's servers, as the latest chat to see each one left it.
    public var cloudTasks: [CloudTask] {
        let news = files.values.flatMap(\.tasks).sorted { $0.time < $1.time }
        var tasks: [String: CloudTask] = [:]
        for n in news {
            if let task = n.task { tasks[task.id] = task }
            if let gone = n.gone { tasks[gone] = nil }
            if let list = n.list {
                let listed = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                tasks = listed
            }
        }
        return tasks.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The name a session goes by: the one you gave it, else Claude's.
    public func title(ofSession id: String) -> String? {
        let mine = files.first { !Self.isHelper($0.key) && $0.value.session == id }?.value
        return mine?.title ?? mine?.aiTitle
    }

    /// A subagent's file, under its session's `subagents` folder.
    static func isHelper(_ path: String) -> Bool { path.contains("/subagents/") }

    // MARK: Helpers

    private static func parseDate(_ s: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(s)) ?? (try? Date.ISO8601FormatStyle().parse(s))
    }

    /// The text of a tool's answer: a string, or its text blocks.
    static func resultText(_ content: Any?) -> String {
        if let s = content as? String { return s }
        if let blocks = content as? [[String: Any]] { return blocks.compactMap { $0["text"] as? String }.joined() }
        return ""
    }

    /// The first `{…}` in a text that may say something before it and after it.
    static func firstObject(in text: String) -> [String: Any]? {
        let bytes = Array(text.utf8)
        var i = 0
        while let open = bytes[i...].firstIndex(of: UInt8(ascii: "{")) {
            var depth = 0, inString = false, escaped = false
            var j = open
            while j < bytes.count {
                let b = bytes[j]
                if inString {
                    if escaped { escaped = false } else if b == UInt8(ascii: "\\") { escaped = true } else if b == UInt8(ascii: "\"") { inString = false }
                } else if b == UInt8(ascii: "\"") { inString = true }
                else if b == UInt8(ascii: "{") { depth += 1 }
                else if b == UInt8(ascii: "}") {
                    depth -= 1
                    if depth == 0 { break }
                }
                j += 1
            }
            guard j < bytes.count else { return nil }
            if let object = try? JSONSerialization.jsonObject(with: Data(bytes[open...j])) as? [String: Any] { return object }
            i = open + 1
        }
        return nil
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    /// The JSON string right after `mark` (`"cwd":"`), without parsing the whole line.
    private static func quickString(after mark: [UInt8], in line: UnsafeRawBufferPointer) -> String? {
        guard let found = mark.withUnsafeBytes({ n in memmem(line.baseAddress, line.count, n.baseAddress, n.count) }) else { return nil }
        let start = UnsafeRawPointer(found) - line.baseAddress! + mark.count
        var end = start, escaped = false
        while end < line.count {
            let b = line[end]
            if escaped { escaped = false } else if b == UInt8(ascii: "\\") { escaped = true } else if b == UInt8(ascii: "\"") { break }
            end += 1
        }
        guard end < line.count else { return nil }
        let quoted = Data([UInt8(ascii: "\"")] + Array(line[start..<end]) + [UInt8(ascii: "\"")])
        return try? JSONSerialization.jsonObject(with: quoted, options: .fragmentsAllowed) as? String
    }
}
