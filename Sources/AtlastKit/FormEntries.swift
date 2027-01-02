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
    /// One site can't push the others' out.
    static let siteLimit = 500
    private static let mostCounts = 1_000_000

    private static func file(_ profile: String) -> URL { Atlast.directory(for: profile).appending(path: "form-entries.json") }
    nonisolated(unsafe) private static var cache: [String: [FormEntry]] = [:]
    private static let lock = NSLock()

    static func all(profile: String) -> [FormEntry] {
        lock.lock(); defer { lock.unlock() }
        if let known = cache[profile] { return known }
        let read: [FormEntry] = Atlast.read(file(profile)) ?? []
        let kept = read.filter { !isSecret($0.field) }
        cache[profile] = kept
        if kept.count < read.count { Atlast.write(kept, to: file(profile)) } // passwords kept here by mistake go
        return kept
    }

    private static func write(_ entries: [FormEntry], profile: String) {
        var ofSite: [String: Int] = [:]
        let kept = Array(entries.sorted { $0.lastUsed > $1.lastUsed }.filter { entry in
            guard let site = entry.site else { return true }
            ofSite[site, default: 0] += 1
            return ofSite[site]! <= siteLimit
        }.prefix(limit))
        lock.lock(); cache[profile] = kept; lock.unlock()
        Atlast.write(kept, to: file(profile))
    }

    /// A form was sent: what was in its fields is kept (or counted again).
    static func record(_ typed: [(field: String, value: String)], site: String, profile: String, at now: Date = Date()) {
        let fresh = typed.compactMap { t -> (String, String)? in
            let value = t.value.trimmingCharacters(in: .whitespacesAndNewlines)
            let field = t.field.trimmingCharacters(in: .whitespacesAndNewlines)
            return field.isEmpty || field.count > 200 || isSecret(field) || !worthKeeping(value) ? nil : (field, value)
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
                out[i].count = min(out[i].count, mostCounts) + min(entry.count, mostCounts)
                out[i].lastUsed = max(out[i].lastUsed, entry.lastUsed)
            } else {
                out.append(entry)
            }
        }
        return out
    }

    /// A field whose name says it's for a password, a code or the like, whatever kind of field it is by now
    /// ("Show password" makes it a text field).
    static func isSecret(_ field: String) -> Bool {
        field.range(of: secretNames, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static let secretNames = #"passw|passwd|passcode|passphrase|pwd|^pass$|[_\-.\[]pass\]?$|^pass[_-]?\d|mot.?de.?passe|\bmdp|kennwort|contrase|senha|secret(?!ar)|^pin$|[_-]pin$|cvv|cvc|\bcsc\b|^ssn$|[_-]ssn|security.?(code|answer)|\botp|[_-]otp|one.?time.?code|2fa|totp"#

    /// Not a password-like secret, a card number, a one-time code, or a whole paragraph.
    static func worthKeeping(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 200, !value.contains("\n") else { return false }
        let digits = value.filter(\.isNumber)
        let onlyDigits = value.allSatisfy { $0.isNumber || $0 == " " || $0 == "-" }
        if onlyDigits, CardEntry.valid(digits) { return false } // a card number
        return true
    }

    /// What to offer under a field: what was typed in it on this site first, then in fields of that name
    /// elsewhere (and from Chrome), most used first, starting with what's typed so far. "Vichy", "VICHY" and "vichy" are
    /// one, as it's best written.
    static func suggestions(_ entries: [FormEntry], field: String, site: String, typed: String, max: Int = 6) -> [FormEntry] {
        let name = field.lowercased(), start = typed.lowercased()
        let matching = entries.filter { e in
            e.field.lowercased() == name && (start.isEmpty || (e.value.lowercased().hasPrefix(start) && e.value.lowercased() != start))
        }
        func rank(_ e: FormEntry) -> (Int, Int, Date) { (e.site == site ? 0 : 1, -e.count, e.lastUsed) }
        func sooner(_ x: (Int, Int, Date), _ y: (Int, Int, Date)) -> Bool { x.0 != y.0 ? x.0 < y.0 : x.1 != y.1 ? x.1 < y.1 : x.2 > y.2 }
        return Dictionary(grouping: matching) { same($0.value) }.values
            .map { spellings -> (FormEntry, (Int, Int, Date)) in
                let best = spellings.min { a, b in oneCase(a.value) != oneCase(b.value) ? oneCase(b.value) : sooner(rank(a), rank(b)) }!
                return (best, (spellings.contains { $0.site == site } ? 0 : 1, -spellings.reduce(0) { $0 + $1.count }, spellings.map(\.lastUsed).max()!))
            }
            .sorted { sooner($0.1, $1.1) }
            .prefix(max).map(\.0)
    }

    /// What two spellings of one thing share: capitals and extra spaces don't count.
    static func same(_ value: String) -> String { value.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    /// All small letters, or all capitals.
    private static func oneCase(_ value: String) -> Bool { value == value.lowercased() || value == value.uppercased() }

    static func remove(_ entry: FormEntry, profile: String) {
        write(all(profile: profile).filter { !($0.field.lowercased() == entry.field.lowercased() && same($0.value) == same(entry.value)) }, profile: profile)
    }

    static func clear(profile: String) { write([], profile: profile) }

    // MARK: From Chrome

    /// What Chrome kept of what you typed (its "autocomplete" entries), from a profile folder of Chrome
    /// or a browser built like it. They're not encrypted: no key needed, nothing asked.
    static func fromChrome(_ directory: URL) -> [FormEntry] {
        guard let db = SQLiteCopy(directory.appending(path: "Web Data")) else { return [] }
        return db.rows("SELECT name, value, count, date_last_used, date_created FROM autofill") { row in
            let value = row.text(1).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !row.text(0).isEmpty, !isSecret(row.text(0)), worthKeeping(value) else { return nil }
            let stamp = max(row.int(3), row.int(4))
            // Seconds since 1970 here (Chrome's other tables count microseconds since 1601).
            let date = stamp > 100_000_000_000 ? Date(timeIntervalSince1970: Double(stamp) / 1_000_000 - 11_644_473_600)
                : Date(timeIntervalSince1970: Double(stamp))
            return FormEntry(site: nil, field: row.text(0), value: value, count: min(max(1, Int(row.int(2))), mostCounts), lastUsed: date)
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
