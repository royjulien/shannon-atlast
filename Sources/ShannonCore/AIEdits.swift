import Foundation

/// What ChatGPT and Grok changed in a file, as Claude Code writes its own edits ("structuredPatch"), so Chat lists
/// their files, counts their lines and opens them beside the chat like Claude's. Before, only Claude's and Gemini's were.
struct AIEdit {
    var path: String
    /// Each `{"lines": ["-old", "+new", " same"]}`, with `oldStart` and `newStart` when that's known.
    var hunks: [[String: Any]]

    /// From the folder it works in, when the patch doesn't say it whole.
    func at(_ cwd: String?) -> AIEdit {
        guard !path.hasPrefix("/"), !path.hasPrefix("~"), let cwd else { return self }
        var edit = self
        edit.path = (cwd as NSString).appendingPathComponent(path)
        return edit
    }

    /// A change Codex made: `{"type": "update", "unified_diff": "@@ -1,2 +1,2 @@…"}`, or a whole file added or deleted.
    init?(path: String, codex change: [String: Any]) {
        self.path = change["move_path"] as? String ?? path
        let whole = change["content"] as? String ?? ""
        switch change["type"] as? String {
        case "add": hunks = Self.whole(whole, "+")
        case "delete": hunks = Self.whole(whole, "-")
        case "update": hunks = Self.unified(change["unified_diff"] as? String ?? "")
        default: return nil
        }
    }

    init(path: String, hunks: [[String: Any]]) { self.path = path; self.hunks = hunks }

    private static func whole(_ text: String, _ sign: String) -> [[String: Any]] {
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines.isEmpty ? [] : [["oldStart": 1, "newStart": 1, "lines": lines.map { sign + $0 }]]
    }

    static func unified(_ diff: String) -> [[String: Any]] {
        var hunks: [(old: Int, new: Int, lines: [String])] = []
        for line in diff.components(separatedBy: "\n") {
            if line.hasPrefix("@@"), let m = line.firstMatch(of: /^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@/), let old = Int(m.1), let new = Int(m.2) {
                hunks.append((old, new, []))
            } else if !hunks.isEmpty, !line.isEmpty {
                hunks[hunks.count - 1].lines.append(line)
            }
        }
        return hunks.map { ["oldStart": $0.old, "newStart": $0.new, "lines": $0.lines] }
    }

    /// The files of a patch as Codex writes one, before it's made: "*** Update File: a.js", then "@@", "-old", "+new".
    static func patch(_ text: String) -> [AIEdit] {
        var edits: [AIEdit] = [], lines: [String] = []
        func close() {
            if !lines.isEmpty, !edits.isEmpty { edits[edits.count - 1].hunks.append(["lines": lines]) }
            lines = []
        }
        for line in text.components(separatedBy: "\n") {
            if let m = line.firstMatch(of: /^\*\*\* (?:Update|Add|Delete) File: (.+)$/) {
                close()
                edits.append(AIEdit(path: m.1.trimmingCharacters(in: .whitespaces), hunks: []))
            } else if let m = line.firstMatch(of: /^\*\*\* Move to: (.+)$/), !edits.isEmpty {
                edits[edits.count - 1].path = m.1.trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("@@") || line.hasPrefix("*** ") {
                close()
            } else if let sign = line.first, "+- ".contains(sign) {
                lines.append(line)
            }
        }
        close()
        return edits
    }

    /// The patches in a script Codex runs (`await tools.apply_patch("*** Begin Patch\n…")`), read before they're made:
    /// what it asks to change is in Chat while it waits for your yes. One put together as it runs can't be.
    static func inScript(_ script: String) -> [AIEdit] {
        var edits: [AIEdit] = [], rest = script[...]
        while let start = rest.range(of: "*** Begin Patch"), let end = rest.range(of: "*** End Patch", range: start.upperBound..<rest.endIndex) {
            let before = rest[..<start.lowerBound], body = String(rest[start.lowerBound..<end.upperBound])
            rest = rest[end.upperBound...]
            if before.hasSuffix("String.raw`") {
                edits += patch(body)
            } else if before.hasSuffix("`") {
                guard !body.contains("${") else { continue }
                edits += patch(body.replacing(/\\(.)/) { String($0.1) })
            } else if let quote = before.last, "\"'".contains(quote) {
                let json = quote == "'" ? body.replacingOccurrences(of: "\\'", with: "'").replacing(/(\\.)|"/) { $0.1.map(String.init) ?? "\\\"" } : body
                if let text = try? JSONSerialization.jsonObject(with: Data("\"\(json)\"".utf8), options: .fragmentsAllowed) as? String { edits += patch(text) }
            }
        }
        return edits
    }

    /// A file before and after (Grok's): what differs, with a few lines around it.
    init(path: String, old: String, new: String) {
        self.path = path
        let old = old.isEmpty ? [] : old.components(separatedBy: "\n"), new = new.isEmpty ? [] : new.components(separatedBy: "\n")
        var top = 0, bottom = 0
        while top < min(old.count, new.count), old[top] == new[top] { top += 1 }
        while bottom < min(old.count, new.count) - top, old[old.count - 1 - bottom] == new[new.count - 1 - bottom] { bottom += 1 }
        guard top + bottom < max(old.count, new.count) else { hunks = []; return }
        let from = max(0, top - 3), after = min(3, bottom)
        let lines = old[from..<top].map { " " + $0 } + old[top..<(old.count - bottom)].map { "-" + $0 }
            + new[top..<(new.count - bottom)].map { "+" + $0 } + new[(new.count - bottom)..<(new.count - bottom + after)].map { " " + $0 }
        hunks = [["oldStart": from + 1, "newStart": from + 1, "lines": lines]]
    }
}

extension AIMirror {
    /// The edits a call of Codex's says it will make, with an id each: its own for the first of `apply_patch`, which
    /// is nothing else; a script's come after it.
    mutating func codexEdits(_ call: String, name: String, arguments: [String: Any], at time: Date) -> [String]? {
        let text = arguments["input"] as? String ?? arguments["patch"] as? String ?? ""
        guard text.contains("*** Begin Patch") else { return nil }
        let isPatch = name == "apply_patch", edits = (isPatch ? AIEdit.patch(text) : AIEdit.inScript(text)).map { $0.at(cwd) }
        guard !edits.isEmpty else { return nil }
        var lines = isPatch ? [] : tool(id: call, name: name, input: arguments, at: time)
        for (i, edit) in edits.enumerated() {
            let id = isPatch && i == 0 ? call : "\(call)#\(i)"
            foreseen.append((call, id, edit.path, isPatch))
            lines += tool(id: id, name: "Edit", input: ["file_path": edit.path, "structuredPatch": edit.hunks], at: time)
        }
        return lines
    }

    /// It made them (or you said no): the lines as they are in the files now.
    mutating func codexChanged(_ item: [String: Any], at time: Date) -> [String] {
        let failed = ["failed", "declined"].contains(item["status"] as? String), id = item["id"] as? String ?? UUID().uuidString
        var lines: [String] = []
        for (i, change) in (item["changes"] as? [String: [String: Any]] ?? [:]).sorted(by: { $0.key < $1.key }).enumerated() {
            guard let edit = AIEdit(path: change.key, codex: change.value)?.at(cwd) else { continue }
            var its = "\(id)#\(i)"
            if let known = foreseen.firstIndex(where: { $0.path == edit.path }) {
                its = foreseen.remove(at: known).id
            } else {
                lines += tool(id: its, name: "Edit", input: ["file_path": edit.path, "structuredPatch": edit.hunks], at: time)
            }
            lines += result(id: its, output: "", isError: failed, patch: edit.hunks, at: time)
        }
        return lines
    }

    /// The call is over. Codex says each change it made: one it said nothing of wasn't (`apply_patch` alone has its
    /// own answer).
    mutating func codexEditsEnded(_ call: String, output: String, isError: Bool, at time: Date) -> [String] {
        let left = foreseen.filter { $0.call == call }
        foreseen.removeAll { $0.call == call }
        return left.flatMap { result(id: $0.id, output: $0.isPatch ? output : "", isError: isError || !$0.isPatch, at: time) }
    }

    /// The file an ACP tool call changed: `{"type": "diff", "path", "oldText", "newText"}` in its content.
    static func acpEdit(_ update: [String: Any], cwd: String?) -> AIEdit? {
        (update["content"] as? [[String: Any]])?.lazy.compactMap { item in
            guard item["type"] as? String == "diff", let path = item["path"] as? String, let new = item["newText"] as? String else { return nil }
            return AIEdit(path: path, old: item["oldText"] as? String ?? "", new: new).at(cwd)
        }.first
    }
}
