import Foundation

/// What Claude does, in words anyone reads: "Running the tests" while it happens, "Ran the tests" once it's done.
public enum StepWords {
    /// While it happens.
    public static func doing(_ call: Conversation.ToolCall) -> String { capital(words(call, done: false)) }
    /// Afterwards.
    public static func did(_ call: Conversation.ToolCall) -> String { capital(words(call, done: true)) }

    /// The same for an agent's step, of which only the name and what's between its parentheses are kept.
    public static func doing(tool name: String, _ summary: String) -> String {
        doing(Conversation.ToolCall(id: "", name: name, summary: summary))
    }
    public static func did(tool name: String, _ summary: String) -> String {
        did(Conversation.ToolCall(id: "", name: name, summary: summary))
    }

    private static func words(_ call: Conversation.ToolCall, done: Bool) -> String {
        func pick(_ doing: String, _ did: String) -> String { done ? did : doing }
        let file = ((call.path ?? call.summary) as NSString).lastPathComponent
        switch call.name {
        case "BashOutput", "Monitor": return pick("waiting for a command", "waited for a command")
        case "KillShell", "KillBash", "TaskStop": return pick("stopping a command", "stopped a command")
        case "Write": return file.isEmpty ? pick("writing a file", "wrote a file") : pick("writing ", "wrote ") + file
        case "Read", "NotebookRead": return file.isEmpty ? pick("reading a file", "read a file") : "read\(done ? "" : "ing") \(file)"
        case "WebSearch": return pick("searching the web", "searched the web")
        case "WebFetch": return pick("reading ", "read ") + (URL(string: call.summary)?.host().map(site) ?? "a web page")
        case "SendMessage": return pick("talking to an agent", "talked to an agent")
        case "Workflow": return pick("starting a workflow", "started a workflow")
        case "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "EnterPlanMode", "ExitPlanMode": return pick("planning the steps", "planned the steps")
        case "ToolSearch": return pick("getting its tools ready", "got its tools ready")
        case "Skill": return call.summary.isEmpty ? pick("using a skill", "used a skill") : pick("using", "used") + " the \(call.summary) skill"
        default: break
        }
        switch ToolKind(call.name) {
        case .shell: return shell(call, done: done)
        case .edit: return file.isEmpty ? pick("changing a file", "changed a file") : pick("changing ", "changed ") + file
        case .read: return pick("looking through the files", "looked through the files")
        case .web: return pick("looking on the web", "looked on the web")
        case .agent: return call.summary.isEmpty ? pick("working with an agent", "asked an agent") : pick("working with an agent: ", "asked an agent: ") + call.summary
        case .question: return pick("asking you something", "asked you something")
        case .browser: return browser(call.name, done: done)
        case .chat:
            let who = call.summary.isEmpty ? "another AI" : call.summary
            switch call.name.components(separatedBy: "__").last {
            case "chat_ask": return pick("asking ", "asked ") + who
            case "chat_wait": return pick("waiting for the other chat", "waited for the other chat")
            default: return pick("looking at the linked chats", "looked at the linked chats")
            }
        case .other:
            guard let app = app(of: call.name) else { return pick("working", "did one more step") }
            return pick("using ", "used ") + app
        }
    }

    // MARK: Commands

    /// What a command is for: as Claude says it, else told from the command itself.
    private static func shell(_ call: Conversation.ToolCall, done: Bool) -> String {
        func pick(_ doing: String, _ did: String) -> String { done ? did : doing }
        if runsTests(call.summary) { return pick("running the tests", "ran the tests") }
        if let about = call.about, let said = turned(about, done: done) { return said }
        let command = call.summary
        func has(_ pattern: String) -> Bool { command.range(of: pattern, options: .regularExpression) != nil }
        if has(#"\bgit (.* )?push\b"#) { return pick("sending the changes to GitHub", "sent the changes to GitHub") }
        if has(#"\bgit (.* )?commit\b"#) { return pick("saving the changes", "saved the changes") }
        if has(#"\bgit (.* )?(status|diff|log|show|blame)\b"#) { return pick("looking at the changes", "looked at the changes") }
        if has(#"\b((npm|pnpm|yarn|bun) (i|ci|install|add)|pip3? install|brew install|bundle install|cargo add|swift package resolve)\b"#) { return pick("installing what it needs", "installed what it needs") }
        if has(#"\b((npm|pnpm|yarn|bun) (run )?build|swift build|cargo build|go build|xcodebuild|tsc|gradlew? .*(build|assemble))\b|^make\b"#) { return pick("building it", "built it") }
        if has(#"^(cd [^&;]+(&&|;) *)?(ls|cat|head|tail|grep|rg|find|fd|sed -n|wc|tree|pwd|stat|file)\b"#) { return pick("looking through the files", "looked through the files") }
        return pick("running a command", "ran a command")
    }

    public static func runsTests(_ command: String) -> Bool {
        command.range(of: #"\b((npm|pnpm|yarn|bun|deno|cargo|go|swift|make|mvn|phpunit|dotnet|mix)( run)?( -\S+)* test|pytest|jest|vitest|rspec|phpunit|ctest|playwright test|gradlew? .*test|xcodebuild .*\btest)\b"#,
                      options: .regularExpression) != nil
    }

    /// "Run the tests" → "running the tests" or "ran the tests". Nil when it doesn't start with a verb it knows.
    static func turned(_ about: String, done: Bool) -> String? {
        let line = about.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !line.isEmpty, !line.contains("\n") else { return nil }
        var words = line.components(separatedBy: " ")
        guard let first = turned(verb: words[0], done: done) else { return nil }
        words[0] = first
        // "Build and run the app": both.
        for i in words.indices.dropFirst(2) where words[i - 1] == "and" || words[i - 1] == "then" {
            if words[i] == words[i].lowercased(), let next = turned(verb: words[i], done: done) { words[i] = next }
        }
        return words.joined(separator: " ")
    }

    private static let irregular = [
        "begin": "began", "bring": "brought", "build": "built", "catch": "caught", "choose": "chose", "cut": "cut", "dig": "dug", "do": "did", "draw": "drew",
        "find": "found", "get": "got", "give": "gave", "go": "went", "hide": "hid", "hold": "held", "keep": "kept", "leave": "left", "let": "let", "make": "made",
        "overwrite": "overwrote", "pay": "paid", "put": "put", "quit": "quit", "read": "read", "rebuild": "rebuilt", "redo": "redid", "rerun": "reran", "reset": "reset",
        "rewrite": "rewrote", "run": "ran", "see": "saw", "send": "sent", "set": "set", "shut": "shut", "spin": "spun", "split": "split", "take": "took", "tell": "told",
        "undo": "undid", "write": "wrote",
    ]
    private static let doubled: Set = [
        "begin", "commit", "crop", "cut", "debug", "dig", "drop", "get", "grep", "log", "let", "map", "pin", "plan", "plug", "put", "quit", "rerun", "reset", "run", "scan", "set",
        "ship", "shut", "skip", "spin", "split", "step", "stop", "strip", "submit", "swap", "tag", "trim", "unzip", "wrap", "zip",
    ]
    private static let regular = Set("""
        add adjust analyze apply approve archive ask attach boot calculate call capture change check clean clear click clone close collect combine commit compare compile compress compute \
        configure confirm connect convert copy count create crop debug decode decrypt define delete deploy describe detect determine diagnose disable discard display download drop dump \
        edit enable encode ensure enter estimate evaluate examine execute expand explore export extract fetch fill filter fix follow force format generate grep group identify ignore \
        implement import improve include index inline initialize insert inspect install investigate join kill launch lint list load locate log look lower map mark match measure merge migrate \
        minify monitor mount move name normalize open optimize organize output package parse patch pin ping plan play plug poll prepare press preview print probe process prune publish pull push \
        query queue raise record redirect reduce refactor refresh regenerate register release reload remove rename render reorder replace replay report reproduce request require resize resolve \
        restart restore resume retrieve retry review revert rotate round sample save scan score scrape scroll search seed select serve share ship show simulate skip sort stage start stash stat step stop store \
        stream strip submit summarize swap switch sync tag tail test time toggle touch trace track transform trigger trim try tune turn type uninstall unpack unzip update upgrade upload use validate verify \
        view visit wait walk warm watch wipe wrap zip
        """.split(separator: " ").map(String.init))

    static func turned(verb word: String, done: Bool) -> String? {
        let verb = word.lowercased()
        guard regular.contains(verb) || irregular[verb] != nil else { return nil }
        let last = verb.suffix(1)
        if done {
            if let past = irregular[verb] { return past }
            if verb == "show" { return "showed" }
            if doubled.contains(verb) { return verb + last + "ed" }
            if last == "e" { return verb + "d" }
            if last == "y", let before = verb.dropLast().last, !"aeiou".contains(before) { return verb.dropLast() + "ied" }
            return verb + "ed"
        }
        if doubled.contains(verb) { return verb + last + "ing" }
        if last == "e", verb != "see" { return verb.dropLast() + "ing" }
        return verb + "ing"
    }

    // MARK: The browser and other apps

    private static func browser(_ tool: String, done: Bool) -> String {
        func pick(_ doing: String, _ did: String) -> String { done ? did : doing }
        switch tool.components(separatedBy: "__").last ?? "" {
        case "tab_open", "navigate": return pick("opening a page", "opened a page")
        case "tab_close": return pick("closing a tab", "closed a tab")
        case "snapshot", "get_text", "scroll": return pick("reading the page", "read the page")
        case "screenshot": return pick("looking at the page", "looked at the page")
        case "wait_for": return pick("waiting for the page", "waited for the page")
        case "request_user": return pick("asking you something", "asked you something")
        case "routine_change": return pick("changing a routine", "changed a routine")
        case "routine_create", "routines_list": return pick("scheduling a routine", "scheduled a routine")
        default: return pick("working on the page", "worked on the page")
        }
    }

    /// The app a tool of a connected one belongs to: "mcp__claude_ai_Google_Drive__read" → "Google Drive".
    static func app(of tool: String) -> String? {
        let parts = tool.components(separatedBy: "__")
        guard parts.count >= 3, parts[0] == "mcp" else { return nil }
        var name = parts[1]
        if name.hasPrefix("claude_ai_") { name.removeFirst("claude_ai_".count) }
        if name.hasPrefix("plugin_") { name = name.split(separator: "_").last.map(String.init) ?? name }
        let words = name.split { "_-".contains($0) }.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    private static func site(_ host: String) -> String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
    static func capital(_ words: String) -> String { words.prefix(1).uppercased() + words.dropFirst() }

    /// "50 s", "2 min", "1 h 5 min".
    public static func time(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s < 60 { return "\(s) s" }
        let minutes = Int((Double(s) / 60).rounded())
        return minutes < 60 ? "\(minutes) min" : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// A clock counting up: "0:03", "4:10", "1:02:10".
    public static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}

extension Conversation.Turn {
    /// The steps before the answer, in one line: "Ran the tests, changed 1 file".
    public var workSummary: String {
        let every = work.compactMap { step -> Conversation.ToolCall? in if case .tool(let call) = step { call } else { nil } }
        // Only what was done: not what still waits for a yes, what you said no to, or an edit that failed. A command
        // that failed did run; it isn't said to have done what it's for.
        let calls = every.filter { $0.happened || ($0.isError && !$0.refused && ToolKind($0.name) == .shell) }
        let of = Dictionary(grouping: calls) { ToolKind($0.name) }
        func n(_ count: Int, _ one: String, _ many: String) -> String { count == 1 ? "1 \(one)" : "\(count) \(many)" }
        func files(_ calls: [Conversation.ToolCall]) -> Int { Set(calls.map { $0.path ?? $0.summary }).count }
        var said: [String] = []
        if let commands = of[.shell] {
            let others = commands.filter { !StepWords.runsTests($0.summary) }
            if others.count < commands.count { said.append(others.isEmpty ? "ran the tests" : "ran the tests and " + n(others.count, "command", "commands")) }
            else if commands.count == 1, commands[0].happened, case let did = StepWords.did(commands[0]), did.count <= 48 { said.append(did.prefix(1).lowercased() + did.dropFirst()) }
            else { said.append("ran " + n(commands.count, "command", "commands")) }
        }
        if let edits = of[.edit] { said.append("changed " + n(files(edits), "file", "files")) }
        if let reads = of[.read] {
            let whole = reads.filter { $0.name == "Read" || $0.name == "NotebookRead" }
            said.append(whole.isEmpty ? "looked through the files" : "read " + n(files(whole), "file", "files"))
        }
        if of[.web] != nil { said.append("looked on the web") }
        if of[.browser] != nil { said.append("used the browser") }
        if let chats = of[.chat]?.filter({ $0.name.hasSuffix("chat_ask") }), !chats.isEmpty {
            let who = Set(chats.map(\.summary))
            said.append("asked " + (who.count == 1 && who.first?.isEmpty == false ? who.first! : "other AIs"))
        }
        if let agents = of[.agent] {
            let started = agents.filter { $0.name != "SendMessage" }.count
            said.append(started == 0 ? "talked to an agent" : "started " + n(started, "agent", "agents"))
        }
        if let asked = of[.question] {
            // ChatGPT's come one by one, and again with your answer.
            let count = Set(asked.flatMap { call in call.questions.isEmpty ? [call.id] : call.questions.map(\.text) }).count
            said.append("asked you " + n(count, "question", "questions"))
        }
        let plans = Set(["TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "ToolSearch"])
        if let others = of[.other]?.filter({ !plans.contains($0.name) }), !others.isEmpty {
            let apps = Set(others.map { StepWords.app(of: $0.name) })
            if apps.count == 1, let app = apps.first ?? nil { said.append("used \(app)") } else { said.append("did " + n(others.count, "other step", "other steps")) }
        }
        let plain = every.filter { !plans.contains($0.name) }
        if said.isEmpty, !plain.isEmpty { return n(plain.count, "step", "steps") + (plain.contains { $0.result == nil } ? ", not done yet" : ", not done") }
        return said.isEmpty ? "Thought it through" : StepWords.capital(said.joined(separator: ", "))
    }

    /// Its first steps are still under way, or wait for your yes: there's nothing to sum up.
    public var nothingDoneYet: Bool {
        guard cutShort == nil else { return false }
        var any = false
        for case .tool(let call) in work { if call.result != nil { return false }; any = true }
        return any
    }

    public enum CutShort: Sendable { case refused, stopped }
    /// It ended without an answer: you said no to what it asked, or stopped it.
    public var cutShort: CutShort? {
        guard case .notice(Conversation.stopped)? = steps.last else { return nil }
        if case .tool(let call)? = steps.dropLast().last, call.refused { return .refused }
        return .stopped
    }

    /// What it does right now: the step without a result yet, the latest one first.
    public var doingNow: String? {
        for step in steps.reversed() {
            switch step {
            case .tool(let call): return call.result == nil ? StepWords.doing(call) : nil
            case .notice, .note: continue
            case .text, .message: return nil
            }
        }
        return nil
    }
}
