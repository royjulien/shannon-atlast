import AppKit
import UniformTypeIdentifiers

/// Passwords read straight from the Chrome profile an Atlast profile came from, when they're needed: ones
/// saved or changed in Chrome since the import work too. Chrome keeps sites and usernames unencrypted, so
/// listing them asks for nothing; a password needs Chrome's key, which macOS asks about the first time.
@MainActor
final class ChromePasswords {
    static let shared = ChromePasswords()
    private var cache: [String: (changed: Date, logins: [SavedLogin])] = [:]

    /// Every account in the profile's Chrome profile; none if it didn't come from Chrome.
    func logins(profile: Profile) async -> [SavedLogin] {
        guard let chrome = profile.home.chromeID else { return [] }
        let directory = ChromeProfile.root.appending(path: chrome)
        let changed = ChromeImporter.passwordsChanged(in: directory)
        if let known = cache[chrome], known.changed == changed { return known.logins }
        let logins = await Task.detached { ChromeImporter.logins(in: directory) }.value
        cache[chrome] = (changed, logins)
        return logins
    }

    /// The accounts for a site, last used first, without the ones Atlast has itself.
    func logins(profile: Profile, site: String, except saved: [SavedLogin]) async -> [SavedLogin] {
        let known = Set(saved.filter { PasswordVault.site(of: $0.host) == site }.map(\.username))
        var seen = known
        return await logins(profile: profile)
            .filter { PasswordVault.site(of: $0.host) == site }
            .sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
            .filter { seen.insert($0.username).inserted }
    }

    func password(for login: SavedLogin, profile: Profile) async throws -> String? {
        guard let chrome = profile.home.chromeID else { return nil }
        let directory = ChromeProfile.root.appending(path: chrome)
        return try await Task.detached {
            try ChromeImporter.password(for: login, in: directory, key: try ChromeImporter.safeStorageKey())
        }.value
    }
}

/// Bringing passwords into a profile from elsewhere: another browser on this Mac (Chrome, Brave, Edge, Arc…
/// read straight from its files, after macOS asks to let Shannon use that browser's key), or a file exported
/// by the Passwords app, Safari, Firefox or a password manager.
@MainActor
enum PasswordImport {
    /// A browser built like Chrome: where it keeps its profiles, and the name of its key in the keychain.
    struct Browser: Identifiable, Sendable {
        let name: String
        let root: URL
        let keyName: String
        var id: String { name }
    }

    private static let support = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")

    static let known: [Browser] = [
        Browser(name: "Chrome", root: support.appending(path: "Google/Chrome"), keyName: "Chrome Safe Storage"),
        Browser(name: "Brave", root: support.appending(path: "BraveSoftware/Brave-Browser"), keyName: "Brave Safe Storage"),
        Browser(name: "Microsoft Edge", root: support.appending(path: "Microsoft Edge"), keyName: "Microsoft Edge Safe Storage"),
        Browser(name: "Arc", root: support.appending(path: "Arc/User Data"), keyName: "Arc Safe Storage"),
        Browser(name: "Vivaldi", root: support.appending(path: "Vivaldi"), keyName: "Vivaldi Safe Storage"),
        Browser(name: "Opera", root: support.appending(path: "com.operasoftware.Opera"), keyName: "Opera Safe Storage"),
        Browser(name: "Chromium", root: support.appending(path: "Chromium"), keyName: "Chromium Safe Storage"),
    ]

    /// The ones on this Mac with a profile that has passwords.
    static var installed: [Browser] { known.filter { !profileFolders(of: $0).isEmpty } }

    /// Its profile folders that hold a passwords file: "Default", "Profile 1"…, or the folder itself (Opera).
    nonisolated static func profileFolders(of browser: Browser) -> [URL] {
        let fm = FileManager.default
        let candidates = [browser.root] + ((try? fm.contentsOfDirectory(at: browser.root, includingPropertiesForKeys: nil)) ?? [])
        return candidates.filter { fm.fileExists(atPath: $0.appending(path: "Login Data").path) }
    }

    /// All of a browser's passwords, from every one of its profiles, into `profile`. Ones already saved there stay.
    static func fromBrowser(_ browser: Browser, into profile: Profile) async {
        let go = await Dialogs.shared.confirm("Import passwords from \(browser.name)?",
            "Every password saved in \(browser.name) goes to \(profile.name). macOS then asks to let Shannon use \(browser.name)’s “\(browser.keyName)” key: enter your Mac password and choose Always Allow.",
            action: "Import")
        guard go else { return }
        let id = profile.id
        do {
            let (added, locked) = try await Task.detached {
                let key = try ChromeImporter.safeStorageKey(service: browser.keyName)
                var found: [SavedPassword] = [], locked = 0
                for folder in profileFolders(of: browser) {
                    let read = ChromeImporter.allPasswords(in: folder, key: key)
                    found += read.passwords
                    locked += read.locked
                }
                let saved = try PasswordVault.load(profile: id)
                // What's already saved here wins over the import.
                let merged = PasswordVault.merge(saved, into: found)
                if merged.count > saved.count { try PasswordVault.save(merged, profile: id) }
                return (merged.count - saved.count, locked)
            }.value
            let more = locked > 0 ? " \(locked.formatted()) couldn’t be unlocked and stayed in \(browser.name)." : ""
            await Dialogs.shared.tell(added == 0 ? "No new passwords in \(browser.name)" : "\(added.formatted()) passwords added to \(profile.name)",
                                      (added == 0 ? "Everything there is already saved in \(profile.name)." : "Shannon fills them in when you sign in.") + more)
        } catch ChromeImportError.keychain(let status) where status == errSecUserCanceled || status == errSecAuthFailed {
            await Dialogs.shared.tell("Nothing was imported", "Shannon needs your permission to use \(browser.name)’s key. Try again and choose Allow.")
        } catch ChromeImportError.keychain(errSecItemNotFound) {
            await Dialogs.shared.tell("Nothing was imported", "\(browser.name)’s key isn’t in your keychain. Open \(browser.name) once, then try again.")
        } catch {
            PasswordVault.report(error)
        }
    }

    /// The Passwords app (and Safari, whose passwords are the same): macOS lets no other app read them, so
    /// Passwords exports them to a file first. Passwords opens, and the file is picked as soon as you have it.
    static func fromPasswordsApp(into profile: Profile) async {
        let go = await Dialogs.shared.confirm("Import from the Passwords app",
            "macOS doesn’t let other apps read your Mac’s passwords, so Passwords exports them to a file first:\n\n1. In Passwords, choose File > Export All Passwords to File…\n2. Save the file.\n3. Choose it in the window Shannon opens next.\n\nThey go to \(profile.name), and Shannon offers to delete the file after.",
            action: "Open Passwords")
        guard go else { return }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Passwords") {
            OtherApp.launch(app)
        }
        await fromFile(into: profile, message: "Choose the file Passwords exported (Passwords.csv)")
    }

    /// A passwords file: Passwords, Safari, Chrome, Firefox, 1Password, Bitwarden… export one with url,
    /// username and password columns.
    static func fromFile(into profile: Profile, message: String = "Choose an exported passwords file (.csv)") async {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.message = message
        panel.prompt = "Import"
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        // Not modal: you can go to Passwords and come back to it.
        let chosen = await withCheckedContinuation { (done: CheckedContinuation<URL?, Never>) in
            panel.begin { done.resume(returning: $0 == .OK ? panel.url : nil) }
        }
        guard let file = chosen else { return }
        let id = profile.id
        do {
            let count = try await Task.detached {
                let new = PasswordFile.parse(try String(contentsOf: file, encoding: .utf8))
                let saved = try PasswordVault.load(profile: id)
                let merged = PasswordVault.merge(saved, into: new)
                if merged.count > saved.count { try PasswordVault.save(merged, profile: id) }
                return merged.count - saved.count
            }.value
            let delete = await Dialogs.shared.confirm(count == 0 ? "No new passwords in that file" : "\(count.formatted()) passwords added to \(profile.name)",
                "The exported file holds your passwords unprotected. Delete it now?", action: "Delete file", danger: true, cancel: "Keep it")
            if delete { try FileManager.default.removeItem(at: file) }
        } catch {
            PasswordVault.report(error)
        }
    }
}

/// The Mac's own Passwords app, to look something up there.
@MainActor
enum MacPasswords {
    static func open() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Passwords") else { return }
        OtherApp.launch(app)
    }
}

/// A passwords file (CSV), as the Passwords app, Safari and Chrome export it: columns are found by name.
enum PasswordFile {
    static func parse(_ text: String) -> [SavedPassword] {
        var rows = rows(text)
        guard !rows.isEmpty else { return [] }
        let header = rows.removeFirst().map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(["\u{FEFF}"])).lowercased() }
        // Each app names them its own way: Passwords and Firefox "url", Bitwarden "login_uri"…
        func column(_ names: [String]) -> Int? { names.lazy.compactMap { header.firstIndex(of: $0) }.first }
        guard let url = column(["url", "login_uri", "website", "web site", "origin", "login url"]),
              let username = column(["username", "login_username", "user name", "login", "email"]),
              let password = column(["password", "login_password"]) else { return [] }
        return rows.compactMap { row in
            guard row.count > max(url, username, password), !row[password].isEmpty else { return nil }
            let address = row[url].contains("://") ? row[url] : "https://" + row[url]
            guard let parts = URLComponents(string: address), let scheme = parts.scheme, let host = parts.host, !host.isEmpty else { return nil }
            return SavedPassword(site: "\(scheme)://\(host)\(parts.port.map { ":\($0)" } ?? "")/", username: row[username],
                                 password: row[password], lastUsed: nil)
        }
    }

    /// Quoted fields may hold commas, line breaks and doubled quotes.
    static func rows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        var characters = text.makeIterator()
        var next = characters.next()
        while let c = next {
            next = characters.next()
            if quoted {
                if c != "\"" { field.append(c) } else if next == "\"" { field.append(c); next = characters.next() } else { quoted = false }
            } else if c == "\"" {
                quoted = true
            } else if c == "," {
                row.append(field); field = ""
            } else if c.isNewline {
                row.append(field); rows.append(row); row = []; field = ""
            } else {
                field.append(c)
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { $0 != [""] }
    }
}
