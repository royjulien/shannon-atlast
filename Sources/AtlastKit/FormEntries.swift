import Foundation

/// Something you typed in a form (an ID, a number, a name, an address line), kept with the site and the
/// field it went in, and offered again under that field next time, as Chrome and Safari do. Passwords,
/// card numbers and one-time codes are never kept; nor what's typed in Claude's tabs.
struct FormEntry: Codable, Sendable, Hashable {
    /// The site it was typed on ("example.com"); nil for one brought from Chrome, which doesn't say.
    var site: String?
    /// The field's name (its `name`, else its `id`), as Chrome keys them.
    var field: String
    var value: String
    var count: Int
    var lastUsed: Date
}

enum FormEntries {
    static let limit = 5_000

    private static func file(_ profile: String) -> URL { Atlast.directory(for: profile).appending(path: "form-entries.json") }
    nonisolated(unsafe) private static var cache: [String: [FormEntry]] = [:]
    private static let lock = NSLock()

    static func all(profile: String) -> [FormEntry] {
        lock.lock(); defer { lock.unlock() }
        if let known = cache[profile] { return known }
        let read = (try? Data(contentsOf: file(profile))).flatMap { try? JSONDecoder().decode([FormEntry].self, from: $0) } ?? []
        cache[profile] = read
        return read
    }

    private static func write(_ entries: [FormEntry], profile: String) {
        let kept = Array(entries.sorted { $0.lastUsed > $1.lastUsed }.prefix(limit))
        lock.lock(); cache[profile] = kept; lock.unlock()
        try? FileManager.default.createDirectory(at: Atlast.directory(for: profile), withIntermediateDirectories: true)
        try? JSONEncoder().encode(kept).write(to: file(profile), options: .atomic)
    }

    /// A form was sent: what was in its fields is kept (or counted again).
    static func record(_ typed: [(field: String, value: String)], site: String, profile: String, at now: Date = Date()) {
        let fresh = typed.compactMap { t -> (String, String)? in
            let value = t.value.trimmingCharacters(in: .whitespacesAndNewlines)
            let field = t.field.trimmingCharacters(in: .whitespacesAndNewlines)
            return field.isEmpty || !worthKeeping(value) ? nil : (field, value)
        }
        guard !fresh.isEmpty else { return }
        write(merged(all(profile: profile), adding: fresh.map { FormEntry(site: site, field: $0.0, value: $0.1, count: 1, lastUsed: now) }),
              profile: profile)
    }

    /// Adds entries, counting again the ones already there (same site, field and value).
    static func merged(_ entries: [FormEntry], adding new: [FormEntry]) -> [FormEntry] {
        var out = entries
        for entry in new {
            if let i = out.firstIndex(where: { $0.site == entry.site && $0.field.lowercased() == entry.field.lowercased() && $0.value == entry.value }) {
                out[i].count += entry.count
                out[i].lastUsed = max(out[i].lastUsed, entry.lastUsed)
            } else {
                out.append(entry)
            }
        }
        return out
    }

    /// Not a password-like secret, a card number, a one-time code, or a whole paragraph.
    static func worthKeeping(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 200, !value.contains("\n") else { return false }
        let digits = value.filter(\.isNumber)
        let onlyDigits = value.allSatisfy { $0.isNumber || $0 == " " || $0 == "-" }
        if onlyDigits, (13...19).contains(digits.count), luhn(digits) { return false } // a card number
        return true
    }

    static func luhn(_ digits: String) -> Bool {
        var sum = 0
        for (i, c) in digits.reversed().enumerated() {
            guard var d = c.wholeNumberValue else { return false }
            if i % 2 == 1 { d *= 2; if d > 9 { d -= 9 } }
            sum += d
        }
        return sum % 10 == 0
    }

    /// What to offer under a field: what was typed in it on this site first, then in fields of that name
    /// elsewhere (and from Chrome), most used first, starting with what's typed so far.
    static func suggestions(_ entries: [FormEntry], field: String, site: String, typed: String, max: Int = 6) -> [FormEntry] {
        let name = field.lowercased(), start = typed.lowercased()
        let matching = entries.filter { e in
            e.field.lowercased() == name && (start.isEmpty || (e.value.lowercased().hasPrefix(start) && e.value.lowercased() != start))
        }
        func rank(_ e: FormEntry) -> (Int, Int, Date) { (e.site == site ? 0 : 1, -e.count, e.lastUsed) }
        var seen = Set<String>()
        return matching
            .sorted { a, b in
                let (x, y) = (rank(a), rank(b))
                return x.0 != y.0 ? x.0 < y.0 : x.1 != y.1 ? x.1 < y.1 : x.2 > y.2
            }
            .filter { seen.insert($0.value).inserted }
            .prefix(max).map { $0 }
    }

    /// The site a host belongs to ("shop.example.com" → "example.com"); an address like 127.0.0.1 stays whole.
    static func site(of host: String) -> String {
        host.allSatisfy { $0.isNumber || $0 == "." || $0 == ":" } || host.contains(":") ? host : PasswordVault.site(of: host)
    }

    static func remove(_ entry: FormEntry, profile: String) {
        write(all(profile: profile).filter { !($0.field.lowercased() == entry.field.lowercased() && $0.value == entry.value) }, profile: profile)
    }

    static func clear(profile: String) { write([], profile: profile) }

    // MARK: From Chrome

    /// What Chrome kept of what you typed (its "autocomplete" entries), from a profile folder of Chrome
    /// or a browser built like it. They're not encrypted: no key needed, nothing asked.
    static func fromChrome(_ directory: URL) -> [FormEntry] {
        guard let db = SQLiteCopy(directory.appending(path: "Web Data")) else { return [] }
        return db.rows("SELECT name, value, count, date_last_used, date_created FROM autofill") { row in
            let value = row.text(1).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !row.text(0).isEmpty, worthKeeping(value) else { return nil }
            let stamp = max(row.int(3), row.int(4))
            // Seconds since 1970 here (Chrome's other tables count microseconds since 1601).
            let date = stamp > 100_000_000_000 ? Date(timeIntervalSince1970: Double(stamp) / 1_000_000 - 11_644_473_600)
                : Date(timeIntervalSince1970: Double(stamp))
            return FormEntry(site: nil, field: row.text(0), value: value, count: max(1, Int(row.int(2))), lastUsed: date)
        }
    }

    /// Brings Chrome's entries into a profile: at import, and once for a profile imported before this.
    static func importChrome(_ imported: [FormEntry], profile: String) {
        try? FileManager.default.createDirectory(at: Atlast.directory(for: profile), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: marker(profile).path, contents: nil)
        guard !imported.isEmpty else { return }
        let have = all(profile: profile)
        let known = Set(have.filter { $0.site == nil }.map { "\($0.field.lowercased())\u{1F}\($0.value)" })
        write(have + imported.filter { !known.contains("\($0.field.lowercased())\u{1F}\($0.value)") }, profile: profile)
    }

    private static func marker(_ profile: String) -> URL { Atlast.directory(for: profile).appending(path: ".form-entries-from-chrome") }

    /// A profile brought from Chrome before entries came along gets them the first time a field asks.
    static func importChromeOnce(profile: String, chromeID: String?) {
        guard let chromeID, !FileManager.default.fileExists(atPath: marker(profile).path) else { return }
        #if DEBUG
        // The test copy never reads your own Chrome.
        if Atlast.isTestCopy, ProcessInfo.processInfo.environment["ATLAST_CHROME_ENTRIES"] == nil { return }
        #endif
        importChrome(fromChrome(ChromeProfile.root.appending(path: chromeID)), profile: profile)
    }
}
