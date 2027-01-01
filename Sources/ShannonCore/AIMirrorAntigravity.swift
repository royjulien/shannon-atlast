import Foundation

// Antigravity CLI keeps a conversation in `~/.gemini/antigravity-cli/brain/<id>/.system_generated/logs/transcript_full.jsonl`:
// a line for each step, numbered, written once it's done. Seen with 1.6.4.
extension AIMirror {
    /// `USER_INPUT` is your message, `PLANNER_RESPONSE` what the AI says and the tools it calls. Each of their results is a
    /// step of its own, in the order they were called: the first is the step right after. A turn ends with an answer
    /// that calls nothing. One you stopped says nothing here, which its screen does (`finishTurn`).
    mutating func antigravity(_ step: [String: Any], now: Date) -> [String] {
        guard let number = step["step_index"] as? Int else { return [] }
        let time = Self.date(step["created_at"]) ?? now, content = step["content"] as? String ?? ""
        lastActivity = time
        switch step["type"] as? String {
        case "USER_INPUT":
            guard let text = Self.antigravityMessage(content) else { return [] }
            (antigravityProblem, antigravityAsked) = (nil, [:])
            return prompt(text, at: time)
        case "PLANNER_RESPONSE":
            antigravityProblem = nil
            if let id = step["model"] as? String {
                let (model, effort) = AIProvider.antigravityModel(id)
                noteModel(model, effort: effort)
            }
            var lines = text(content, at: time)
            let calls = step["tool_calls"] as? [[String: Any]] ?? []
            for (i, call) in calls.enumerated() {
                let name = call["name"] as? String ?? "tool", args = call["args"] as? [String: Any] ?? [:], result = number + 1 + i
                if name == "ask_question" { antigravityAsked[result] = (args["questions"] as? [[String: Any]] ?? []).map { $0["question"] as? String ?? "" } }
                let (tool, input) = Self.antigravityTool(name, args)
                lines += self.tool(id: Self.antigravityID(result), name: tool, input: input, at: time)
            }
            if let new = step["input_tokens"] as? Int {
                let cached = step["cache_read_tokens"] as? Int ?? 0 // not counted in the first
                lines += usage(input: new + cached, cached: cached, output: step["output_tokens"] as? Int ?? 0, at: time)
            }
            guard calls.isEmpty else { return lines }
            lines += endTurn(at: time)
            // Anything before your next message is a turn of its own: a command in the background that ended.
            ownTurn = byItself
            return lines
        case "ERROR_MESSAGE":
            // One for each time it tries again: said once, and once more if it gives up.
            guard let error = step["error"] as? String, !error.isEmpty else { return [] }
            let words = Self.antigravityError(error), isNew = antigravityProblem == nil
            antigravityProblem = words
            return isNew ? flush(at: time) + [notice(AIScreen.Notice("\(words) \(ai.name) is trying again.", isError: false), at: time)] : []
        default:
            let failed = ["ERROR", "INVALID", "CANCELED", "CANCELLED"].contains(step["status"] as? String ?? "") || (step["exit_code"] as? Int ?? 0) != 0
            var output = Self.antigravityResult(content)
            if let asked = antigravityAsked.removeValue(forKey: number) { output = Self.antigravityAnswers(output, to: asked) }
            return result(id: Self.antigravityID(number), output: output, isError: failed, at: time)
        }
    }

    /// It stopped trying.
    mutating func gaveUp(at time: Date) -> [String] {
        guard let problem = antigravityProblem else { return [] }
        antigravityProblem = nil
        return [notice(AIScreen.Notice(problem, isError: true), at: time)]
    }

    private static func antigravityID(_ step: Int) -> String { "step-\(step)" }

    /// What you wrote, without what its app adds (the time, a changed setting); nil when you wrote nothing.
    static func antigravityMessage(_ content: String) -> String? {
        guard let open = content.range(of: "<USER_REQUEST>") else { return nil }
        let end = content.range(of: "</USER_REQUEST>", options: .backwards, range: open.upperBound..<content.endIndex)?.lowerBound ?? content.endIndex
        let text = content[open.upperBound..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Without when it began and ended, in its first two lines.
    static func antigravityResult(_ content: String) -> String {
        var lines = content.split(separator: "\n", omittingEmptySubsequences: false)[...]
        while let first = lines.first, first.hasPrefix("Created At: ") || first.hasPrefix("Completed At: ") { lines = lines.dropFirst() }
        return lines.joined(separator: "\n")
    }

    /// "API error (attempt 1): Error 429, Message: Resource has been exhausted (e.g. check quota)., Status: …": what it says.
    static func antigravityError(_ error: String) -> String {
        var text = error.firstMatch(of: /Message: (.*?)(?:, Status: |$)/).map { String($0.1) } ?? error
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix(".") { text.removeLast() }
        return text + "."
    }

    /// "A1: Green\nA2: Today", as Claude Code writes your answers.
    static func antigravityAnswers(_ output: String, to asked: [String]) -> String {
        let answers = output.split(separator: "\n").reduce(into: [(Int, String)]()) { list, line in
            if let m = line.wholeMatch(of: /A(\d+): (.*)/), let n = Int(m.1) { list.append((n, m.2 == "User Skipped" ? "Skipped" : String(m.2))) } else if !list.isEmpty { list[list.count - 1].1 += "\n" + line }
        }
        let said = answers.compactMap { n, answer in asked.indices.contains(n - 1) ? "\"\(asked[n - 1])\"=\"\(answer)\"" : nil }
        return said.isEmpty ? output : said.joined(separator: ", ")
    }

    /// Its tools as Chat knows them.
    static func antigravityTool(_ name: String, _ args: [String: Any]) -> (String, [String: Any]) {
        func s(_ key: String) -> String { args[key] as? String ?? "" }
        switch name {
        case "run_command": return ("Bash", ["command": s("CommandLine"), "description": s("toolSummary")].filter { !$0.value.isEmpty })
        case "read_file": return ("Read", ["file_path": s("Path")])
        case "write_file": return ("Write", ["file_path": s("Path"), "content": s("Content")])
        case "edit_file":
            guard let edits = args["Edits"] as? [[String: Any]], !edits.isEmpty else {
                return ("Edit", ["file_path": s("Path"), "old_string": s("Target"), "new_string": s("Replacement")])
            }
            func lines(_ edit: [String: Any], _ key: String, _ sign: String) -> [String] {
                (edit[key] as? String).map { $0.isEmpty ? [] : $0.components(separatedBy: "\n").map { sign + $0 } } ?? []
            }
            return ("Edit", ["file_path": s("Path"), "structuredPatch": edits.map { ["lines": lines($0, "Target", "-") + lines($0, "Replacement", "+")] }])
        case "search_web": return ("WebSearch", ["query": s("query")])
        case "call_mcp_tool":
            // Named as Claude Code names them: the browser's are known by it.
            return ("mcp__\(s("ServerName"))__\(s("ToolName"))", args["Arguments"] as? [String: Any] ?? [:])
        case "ask_question":
            let questions = (args["questions"] as? [[String: Any]] ?? []).map { q -> [String: Any] in
                ["question": q["question"] as? String ?? "", "multiSelect": q["is_multi_select"] as? Bool ?? false,
                 "options": (q["options"] as? [String] ?? []).map { ["label": $0] }]
            }
            return ("AskUserQuestion", ["questions": questions])
        case "update_steps":
            let steps = (args["steps"] as? [[String: Any]] ?? []).map { step -> [String: Any] in
                let status = step["status"] as? String ?? "pending"
                return ["content": step["title"] as? String ?? "", "status": ["done", "skipped", "failed"].contains(status) ? "completed" : status]
            }
            return ("TodoWrite", ["todos": steps])
        case "manage_task": return (s("Action") == "kill" ? "KillShell" : "BashOutput", args)
        case "send_message", "invoke_subagent", "define_subagent", "manage_subagents": return ("SendMessage", args)
        case "run_workflow", "swarm": return ("Workflow", args)
        default: return (name, args)
        }
    }
}
