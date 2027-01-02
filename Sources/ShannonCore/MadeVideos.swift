import Foundation

/// A video one of your chats made, still on this Mac.
public struct MadeVideo: Hashable, Sendable, Identifiable {
    public var path: String
    public var ai: AIProvider
    /// The chat that made it, and its folder.
    public var session: String
    public var folder: String?
    /// When the file last changed.
    public var changed: Date
    public var size: UInt64
    /// Not only something the chat worked with: a scene, a try, footage it downloaded.
    public var finished: Bool

    public init(path: String, ai: AIProvider, session: String, folder: String?, changed: Date, size: UInt64, finished: Bool) {
        self.path = path; self.ai = ai; self.session = session; self.folder = folder; self.changed = changed; self.size = size; self.finished = finished
    }

    public var id: String { path }
    public var url: URL { URL(fileURLWithPath: path) }
    /// Its file's name, without the ending.
    public var name: String { url.deletingPathExtension().lastPathComponent }
}

/// Finds the videos your chats made. No AI says "this is a video I made", so it's worked out: a file a chat named,
/// that's still there, and that didn't exist before that chat. Each chat's file is read once, then only what was
/// added to it, and only the lines with a video's name in them.
public struct VideoIndex: Codable, Sendable {
    public static let version = 1
    public var version = VideoIndex.version
    var files: [String: FileState] = [:]

    public init() {}

    /// A path a chat named.
    struct Named: Codable, Hashable, Sendable {
        var first: Date
        /// You named it first: a video you gave it, if it was already there.
        var byYou = false
        /// The AI named it in what it wrote to you.
        var told = false
    }

    struct FileState: Codable, Sendable {
        var ai: AIProvider
        var size: UInt64 = 0
        var modified: Date = .distantPast
        var offset: UInt64 = 0
        var session = ""
        var folder: String?
        var started: Date?
        /// Where its commands ran last: their output names files from there.
        var ranIn: String?
        var named: [String: Named] = [:]
        /// The ends of what the AI wrote to you up to a video's name: "Here it is: Spring Sale.mp4".
        var told: Set<String> = []
        /// The chat's file is gone (Claude Code clears old chats after a month): what it said is kept.
        var gone: Bool?
    }

    /// A chat that names thousands of videos sorts a collection; it isn't making them.
    static let most = 5000

    // MARK: Reading

    /// Reads what's new in every chat on this Mac (as `PastChatIndex.refresh`). Returns whether anything changed.
    @discardableResult
    public mutating func refresh(home: URL, claude: URL, folders: [String] = []) -> Bool {
        var chats = PastChatIndex.files(home: home, claude: claude, folders: folders)
        // What Claude's helpers did counts as its chat's.
        for chat in chats where chat.ai == .claude {
            chats += PastChatIndex.children(chat.url.deletingPathExtension().appending(path: "subagents"))
                .filter { $0.pathExtension == "jsonl" }.map { .init(url: $0, ai: .claude) }
        }
        var seen = Set<String>(), changed = false
        for chat in chats {
            let path = chat.url.path
            guard let about = try? FileManager.default.attributesOfItem(atPath: path), let size = (about[.size] as? NSNumber)?.uint64Value,
                  let modified = about[.modificationDate] as? Date else { continue }
            seen.insert(path)
            var state = files[path] ?? FileState(ai: chat.ai)
            if state.size == size, state.modified == modified, state.gone != true { continue }
            // Shorter than before: written anew.
            if size < state.offset { state = FileState(ai: chat.ai) }
            state.gone = nil
            (state.size, state.modified) = (size, modified)
            if state.folder == nil { state.folder = chat.folder }
            Self.read(chat.url, into: &state)
            files[path] = state
            changed = true
        }
        for path in Set(files.keys).subtracting(seen) where files[path]?.gone != true {
            if files[path]?.named.isEmpty == true { files[path] = nil } else { files[path]?.gone = true }
            changed = true
        }
        return changed
    }

    private static func read(_ url: URL, into state: inout FileState) {
        let packed = PackedFile.isPacked(url)
        if state.ai == .claude || (state.ai == .openai && !packed) {
            if state.ai == .claude, state.session.isEmpty { state.session = MadeIndex.session(of: url) }
            var tail = LineTail(at: state.offset)
            tail.read(url.path) { line, _ in take(line, into: &state) }
            state.offset = tail.lineStart
        } else if packed {
            var tail = LineTail()
            try? PackedFile.read(url) { tail.feed($0) { line, _ in take(line, into: &state) } }
        } else {
            // Grok's and Gemini's are small, and only make sense from their start.
            var mirror = AIMirror(ai: state.ai), lines: [String] = []
            if url.pathExtension == "json" {
                lines = (try? Data(contentsOf: url)).map { mirror.gemini($0) } ?? []
            } else {
                var tail = LineTail()
                tail.read(url.path) { line, _ in lines += mirror.lines(from: line, now: state.modified) }
            }
            lines += mirror.flush(at: state.modified)
            state.session = state.ai == .antigravity ? PastChatIndex.antigravityID(of: url) ?? state.session : state.ai == .grok ? url.deletingLastPathComponent().lastPathComponent : mirror.sessionID ?? state.session
            state.folder = state.folder ?? mirror.cwd
            for var line in lines { line.withUTF8 { claudeLine(UnsafeRawBufferPointer($0), into: &state) } }
        }
    }

    private static func take(_ line: UnsafeRawBufferPointer, into state: inout FileState) {
        state.ai == .openai ? codexLine(line, into: &state) : claudeLine(line, into: &state)
    }

    /// As Claude Code writes them, and as the other AIs' are mirrored.
    private static func claudeLine(_ line: UnsafeRawBufferPointer, into state: inout FileState) {
        if state.started == nil || state.folder == nil {
            if state.started == nil { state.started = MadeIndex.quickString(after: timeMark, in: line).flatMap(MadeIndex.parseDate) }
            if state.folder == nil { state.folder = MadeIndex.quickString(after: cwdMark, in: line) }
        }
        guard namesVideo(line), let object = TranscriptLine.object(line, whole: true), let kind = object["type"] as? String,
              kind == "user" || kind == "assistant", let content = (object["message"] as? [String: Any])?["content"] else { return }
        let time = (object["timestamp"] as? String).flatMap(MadeIndex.parseDate) ?? state.modified, folder = object["cwd"] as? String
        for block in content as? [[String: Any]] ?? [["type": "text", "text": content]] {
            switch block["type"] as? String {
            case "text": note(block["text"], who: kind == "assistant" ? .told : object["isMeta"] as? Bool == true ? .worked : .you, at: time, in: folder, into: &state)
            case "tool_use": note(block["input"], who: .worked, at: time, in: folder, into: &state)
            case "tool_result": note(block["content"], who: .worked, at: time, in: folder, into: &state)
            default: break
            }
        }
    }

    private static func codexLine(_ line: UnsafeRawBufferPointer, into state: inout FileState) {
        if state.session.isEmpty, let first = TranscriptLine.object(line, whole: true), first["type"] as? String == "session_meta",
           let about = first["payload"] as? [String: Any] {
            // A helper another chat started: that chat's work.
            let spawn = ((about["source"] as? [String: Any])?["subagent"] as? [String: Any])?["thread_spawn"] as? [String: Any]
            state.session = spawn?["parent_thread_id"] as? String ?? about["id"] as? String ?? ""
            state.folder = about["cwd"] as? String
            state.started = ((about["timestamp"] ?? first["timestamp"]) as? String).flatMap(MadeIndex.parseDate)
            return
        }
        guard namesVideo(line), let object = TranscriptLine.object(line, whole: true), object["type"] as? String == "response_item",
              let item = object["payload"] as? [String: Any], let kind = item["type"] as? String, kind != "reasoning" else { return }
        let time = (object["timestamp"] as? String).flatMap(MadeIndex.parseDate) ?? state.modified
        let who: Who = kind != "message" ? .worked : item["role"] as? String == "assistant" ? .told : item["role"] as? String == "user" ? .you : .worked
        note(kind == "message" ? item["content"] : item, who: who, at: time, in: nil, into: &state)
    }

    private static let timeMark = Array("\"timestamp\":\"".utf8), cwdMark = Array("\"cwd\":\"".utf8)

    // MARK: What a line names

    private enum Who { case you, told, worked }

    /// Every text in `value`, whatever it's folded in.
    private static func note(_ value: Any?, who: Who, at time: Date, in folder: String?, into state: inout FileState) {
        switch value {
        case let list as [Any]: for item in list { note(item, who: who, at: time, in: folder, into: &state) }
        case let object as [String: Any]:
            // Where the command runs, before what it says.
            for key in ["workdir", "cwd"] { if let at = object[key] as? String, at.hasPrefix("/") { state.ranIn = at } }
            for item in object.values { note(item, who: who, at: time, in: folder, into: &state) }
        case let text as String:
            // A call's arguments, as JSON in a string.
            if text.hasPrefix("{"), let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
                return note(object, who: who, at: time, in: folder, into: &state)
            }
            let found = names(in: text)
            guard !found.isEmpty else { return }
            if who == .worked, let at = ranIn(text) { state.ranIn = at }
            let from = [folder, state.ranIn, state.folder].compactMap { $0 }
            for name in found {
                if who == .told { state.told.insert(name.tail) }
                for path in Set(name.candidates.flatMap { paths($0, from: from) }) where state.named.count < most || state.named[path] != nil {
                    var named = state.named[path] ?? Named(first: time, byYou: who == .you)
                    if who == .told { named.told = true }
                    state.named[path] = named
                }
            }
        default: break
        }
    }

    /// The folder a command goes to first: `cd /Users/ana/shop && …`, or `workdir: "/Users/ana/shop"`.
    static func ranIn(_ text: String) -> String? {
        guard text.contains("cd ") || text.contains("workdir") else { return nil }
        for match in [text.firstMatch(of: /workdir["']?\s*[:=]\s*["'](\/[^"'\n]+)["']/)?.1, text.firstMatch(of: /(?:^|[\s;&"'`(])cd\s+["'](\/[^"'\n]+)["']/)?.1,
                      text.firstMatch(of: /(?:^|[\s;&"'`(])cd\s+(\/[^\s;&"'`)]+)/)?.1] {
            if let match { return String(match) }
        }
        return nil
    }

    /// The endings, small letters. `.ts` is nearly always code.
    static let endings = ["mp4", "mov", "m4v", "webm"].map { Array($0.utf8) }

    /// Where a video's name ends in `bytes`, from `start` on: the place of its "." and how long the ending is.
    private static func ending(in bytes: UnsafeRawBufferPointer, from start: Int) -> (dot: Int, length: Int)? {
        var from = start
        while let dot = TranscriptLine.find(UInt8(ascii: "."), in: bytes, from: from) {
            for ending in endings where dot + ending.count < bytes.count {
                guard ending.indices.allSatisfy({ bytes[dot + 1 + $0] | 0x20 == ending[$0] }) else { continue }
                let after = dot + 1 + ending.count
                // "movie.mp4v" isn't one, nor "a.mp4.part".
                if after < bytes.count, isWord(bytes[after]) || (bytes[after] == UInt8(ascii: ".") && after + 1 < bytes.count && isWord(bytes[after + 1])) { continue }
                return (dot, ending.count)
            }
            from = dot + 1
        }
        return nil
    }

    private static func isWord(_ byte: UInt8) -> Bool {
        (byte | 0x20 >= 97 && byte | 0x20 <= 122) || (byte >= 48 && byte <= 57) || byte == 95 || byte >= 0x80
    }

    static func namesVideo(_ line: UnsafeRawBufferPointer) -> Bool { ending(in: line, from: 0) != nil }

    struct Name: Hashable { var candidates: [String]; var tail: String }

    /// The videos a text names. Where a name with spaces starts can't be told, so it gives every way it could: the disk
    /// says which one is there.
    static func names(in text: String) -> [Name] {
        var text = text, out: [Name] = []
        text.withUTF8 { utf8 in
            let bytes = UnsafeRawBufferPointer(utf8)
            var from = 0
            while let (dot, length) = ending(in: bytes, from: from) {
                let end = dot + 1 + length
                from = end
                var starts: [Int] = [], at = dot, quoted = false
                back: while at > 0, dot - at < 400 {
                    let byte = bytes[at - 1]
                    switch byte {
                    case UInt8(ascii: "\n"), UInt8(ascii: "\r"), UInt8(ascii: "\t"), UInt8(ascii: "<"), UInt8(ascii: ">"), UInt8(ascii: "|"), UInt8(ascii: "*"),
                         UInt8(ascii: "{"), UInt8(ascii: "}"), UInt8(ascii: "$"), UInt8(ascii: ";"), UInt8(ascii: "?"): break back
                    case UInt8(ascii: "\""), UInt8(ascii: "`"), UInt8(ascii: "'"): quoted = true; break back
                    case UInt8(ascii: "\\"):
                        // "\ " is a space in a command's file name; any other is an end of line or a quote in code.
                        guard bytes[at] == UInt8(ascii: " ") else { if at < dot, "nrt\"'".utf8.contains(bytes[at]) { at += 1 }; break back }
                    case UInt8(ascii: " "), UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: "["), UInt8(ascii: "]"), UInt8(ascii: "="), UInt8(ascii: ","), UInt8(ascii: ":"):
                        if at - 2 < 0 || bytes[at - 2] != UInt8(ascii: "\\") { starts.append(at) }
                    default: break
                    }
                    at -= 1
                }
                /// Where the last word starts: all of the name, when it has no spaces.
                let word = starts.first ?? at
                func words(_ start: Int) -> String { String(decoding: UnsafeRawBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self).replacingOccurrences(of: "\\ ", with: " ") }
                var wanted = [word]
                // From a "/" that starts a word, or all that's between quotes, or in a link's brackets.
                wanted += (starts + [at]).filter { bytes[$0] == UInt8(ascii: "/") || (bytes[$0] == UInt8(ascii: "~") && $0 + 1 < dot && bytes[$0 + 1] == UInt8(ascii: "/")) }
                if quoted { wanted.append(at) }
                wanted += starts.filter { bytes[$0 - 1] == UInt8(ascii: "(") }
                var candidates: [String] = []
                for start in wanted where start < dot {
                    let name = words(start)
                    if name.hasPrefix("//") || candidates.contains(name) { continue }
                    candidates.append(name)
                    if name.contains("%"), let plain = name.removingPercentEncoding { candidates.append(plain) }
                }
                // An address: "https://shop.com/film.mp4" is on the web, "file:///Users/ana/film.mp4" is here.
                if words(word).hasPrefix("//") {
                    let path = String(words(word).dropFirst(2))
                    candidates = word >= 5 && words(word - 5).hasPrefix("file:") ? [path, path.removingPercentEncoding ?? path] : []
                }
                guard !candidates.isEmpty else { continue }
                let tail = words(max(at, dot - 120))
                out.append(Name(candidates: candidates, tail: tail.contains("%") ? tail.removingPercentEncoding ?? tail : tail))
            }
        }
        return out
    }

    /// The whole paths a name can be.
    static func paths(_ name: String, from folders: [String]) -> [String] {
        let whole = name.hasPrefix("~/") ? [NSHomeDirectory() + name.dropFirst()] : name.hasPrefix("/") ? [name] : folders.map { $0 + "/" + name }
        return whole.compactMap { path in
            var parts: [Substring] = []
            for part in path.split(separator: "/") {
                if part == ".." { _ = parts.popLast() } else if part != "." { parts.append(part) }
            }
            // ".mp4" alone is an ending somebody wrote about.
            guard let last = parts.last, !last.hasPrefix("."), last.utf8.count <= 255 else { return nil }
            return "/" + parts.joined(separator: "/")
        }
    }

    // MARK: What it adds up to

    /// A file on the disk now.
    public struct Found: Sendable { public var born: Date, changed: Date, size: UInt64 }

    public static func look(_ path: String) -> Found? {
        var about = stat()
        guard stat(path, &about) == 0, about.st_mode & S_IFMT == S_IFREG, about.st_size > 0 else { return nil }
        func date(_ t: timespec) -> Date { Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_nsec) / 1e9) }
        return Found(born: date(about.st_birthtimespec), changed: date(about.st_mtimespec), size: UInt64(about.st_size))
    }

    /// The videos your chats made that are still there, the last changed first.
    public func videos(home: String = NSHomeDirectory(), look: (String) -> Found? = Self.look) -> [MadeVideo] {
        struct Claim { var video: MadeVideo; var told: Bool; var born: Date; var first: Date }
        var claims: [String: Claim] = [:], found: [String: Found?] = [:]
        // A chat and its helpers are one.
        for chat in Dictionary(grouping: files.values.filter { !$0.session.isEmpty }, by: { $0.ai.rawValue + $0.session }).values {
            guard let started = chat.compactMap(\.started).min(), let last = chat.map(\.modified).max() else { continue }
            let told = Set(chat.flatMap(\.told)), folder = (chat.first { $0.folder != nil && !$0.named.isEmpty } ?? chat[0]).folder
            let named = chat.reduce(into: [String: Named]()) { all, file in
                all.merge(file.named) { a, b in Named(first: min(a.first, b.first), byYou: a.first <= b.first ? a.byYou : b.byYou, told: a.told || b.told) }
            }
            for (path, name) in named {
                let base = path.utf8.lastIndex(of: UInt8(ascii: "/")).map { String(path[path.index(after: $0)...]) } ?? path
                let said = name.told || told.contains { Self.ends($0, with: base) }
                guard Self.mayLook(path, home: home, folder: folder, told: said) else { continue }
                if found[path] == nil { found[path] = .some(look(path)) }
                guard case .some(.some(let file)) = found[path], file.born >= started.addingTimeInterval(-60) else { continue }
                if name.byYou, file.born < name.first { continue }
                // One it only worked with, made long after its last word: something else's.
                if !said, file.born > last.addingTimeInterval(3600) { continue }
                if let other = claims[path], other.told != said ? other.told : other.first <= name.first { continue }
                claims[path] = Claim(video: MadeVideo(path: path, ai: chat[0].ai, session: chat[0].session, folder: folder, changed: file.changed, size: file.size,
                                                      finished: said || !Self.isPiece(path, home: home)), told: said, born: file.born, first: name.first)
            }
        }
        // The same video put somewhere else too, maybe with another name, is there once: the one it told you about, or
        // the first. Two videos of the same size to the byte are the same one.
        var once: [UInt64: Claim] = [:]
        for claim in claims.values {
            if let other = once[claim.video.size] {
                func rank(_ c: Claim) -> (Int, Date, String) { (c.told ? 0 : c.video.finished ? 1 : 2, c.born, c.video.path) }
                if rank(other) <= rank(claim) { continue }
            }
            once[claim.video.size] = claim
        }
        return once.values.map(\.video).sorted { ($0.changed, $0.path) > ($1.changed, $1.path) }
    }

    /// Folders for what goes into a video, or was one before.
    static let pieces: Set<String> = ["source", "sources", "clip", "clips", "scene", "scenes", "segment", "segments", "part", "parts", "chunk", "chunks", "raw", "footage",
                                      "take", "takes", "stock", "input", "inputs", "previous", "old", "archive", "tmp", "temp", "work", "cache", "intermediate", "test-results"]

    static func isPiece(_ path: String, home: String) -> Bool {
        path.hasPrefix(home + "/Downloads/") || path.split(separator: "/").dropLast().contains { pieces.contains($0.lowercased()) }
    }

    /// "Here it is: Spring Sale.mp4" ends with "Sale.mp4" and with "Spring Sale.mp4", not with "ale.mp4".
    static func ends(_ said: String, with name: String) -> Bool {
        guard said.hasSuffix(name) else { return false }
        guard let before = said.dropLast(name.count).last else { return true }
        return !(before.isLetter || before.isNumber || before == "_" || before == "-" || before == ".")
    }

    /// Whether it's looked for on the disk at all. What a chat only worked with isn't when it's somewhere for passing
    /// or hidden files; and other apps' own folders never are: macOS would ask you about them.
    static func mayLook(_ path: String, home: String, folder: String?, told: Bool) -> Bool {
        if path.contains("/node_modules/") || path.hasPrefix(home + "/Library/") { return false }
        if path.hasPrefix("/Volumes/") {
            // Another disk may be asleep, or a server that's gone: only the one the chat works on.
            let disk = path.split(separator: "/").prefix(2).joined(separator: "/")
            return folder?.hasPrefix("/" + disk) == true
        }
        if told { return true }
        return !["/tmp/", "/private/", "/var/", "/System/", "/Applications/", "/usr/", "/opt/"].contains(where: path.hasPrefix)
            && !path.split(separator: "/").contains { $0.hasPrefix(".") }
    }
}
