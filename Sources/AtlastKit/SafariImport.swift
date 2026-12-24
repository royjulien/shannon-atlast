import AppKit
import UniformTypeIdentifiers

/// Safari's bookmarks, history and passwords. macOS lets no other app read Safari's files, so Safari exports
/// them first (File > Export Browsing Data to File…): a .zip holding Bookmarks.html, History.json and
/// Passwords.csv. Safari opens, and the file is picked as soon as you have it.
@MainActor
enum SafariImport {
    static let doneKey = "safariBroughtOver"

    static func run(into profile: Profile, browser: Browser) async {
        let go = await Dialogs.shared.confirm("Import from Safari",
            "macOS doesn’t let other apps read Safari’s data, so Safari exports it to a file first:\n\n1. In Safari, choose File > Export Browsing Data to File…\n2. Keep Bookmarks, History and Passwords checked, and save.\n3. Choose the file in the window Shannon opens next.\n\nEverything goes to \(profile.name), and Shannon offers to delete the file after.",
            action: "Open Safari")
        guard go else { return }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") {
            OtherApp.launch(app)
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip, .folder]
        panel.canChooseDirectories = true
        panel.message = "Choose the file Safari exported (Safari Export.zip)"
        panel.prompt = "Import"
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        // Not modal: you can go to Safari and come back to it.
        let chosen = await withCheckedContinuation { (done: CheckedContinuation<URL?, Never>) in
            panel.begin { done.resume(returning: $0 == .OK ? panel.url : nil) }
        }
        guard let file = chosen else { return }
        let id = profile.id
        let read: SafariExport
        do {
            read = try await Task.detached { try SafariExport.read(file) }.value
        } catch {
            await Dialogs.shared.tell("Nothing was imported", error.localizedDescription)
            return
        }

        if !read.bookmarks.isEmpty {
            profile.bookmarks = profile.bookmarks.isEmpty ? read.bookmarks : profile.bookmarks + [Bookmark(title: "From Safari", children: read.bookmarks)]
            profile.saveBookmarks()
        }
        await browser.history.merge(read.history, profile: id)
        var passwords = 0
        if !read.passwords.isEmpty {
            do {
                let new = read.passwords
                passwords = try await Task.detached {
                    let saved = try PasswordVault.load(profile: id)
                    let merged = PasswordVault.merge(saved, into: new)
                    if merged.count > saved.count { try PasswordVault.save(merged, profile: id) }
                    return merged.count - saved.count
                }.value
            } catch {
                PasswordVault.report(error)
            }
        }

        Atlast.defaults.set(true, forKey: doneKey)
        let links = read.bookmarks.flatMap(\.links).count
        let summary = ["\(links.formatted()) bookmarks", "\(read.history.count.formatted()) pages of history", "\(passwords.formatted()) new passwords"]
            .joined(separator: ", ")
        if read.passwords.isEmpty {
            await Dialogs.shared.tell("Safari’s things are in \(profile.name)", summary)
        } else if await Dialogs.shared.confirm("Safari’s things are in \(profile.name)",
                                                summary + "\n\nThe exported file holds your passwords unprotected. Delete it now?",
                                                action: "Delete File", danger: true, cancel: "Keep It") {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

/// What a Safari export holds, read from its .zip (or the folder it unzips to).
struct SafariExport: Sendable {
    var bookmarks: [Bookmark] = []
    var history: [Visit] = []
    var passwords: [SavedPassword] = []

    enum Failure: LocalizedError {
        case notAnExport
        var errorDescription: String? {
            "That file has no bookmarks, history or passwords from Safari. In Safari, choose File > Export Browsing Data to File…, then pick the .zip it saves."
        }
    }

    static func read(_ file: URL) throws -> SafariExport {
        let fm = FileManager.default
        var folder = file
        var unzipped: URL?
        if !file.hasDirectoryPath {
            let temp = fm.temporaryDirectory.appending(path: "safari-import-\(UUID().uuidString)")
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", file.path, temp.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else { try? fm.removeItem(at: temp); throw Failure.notAnExport }
            folder = temp
            unzipped = temp
        }
        // The passwords were written out unprotected: the copy unzipped here goes as soon as it's read.
        defer { if let unzipped { try? fm.removeItem(at: unzipped) } }

        var export = SafariExport()
        let files = (fm.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? []
        for url in files {
            let name = url.lastPathComponent.lowercased()
            if name.hasPrefix("._") { continue }
            if name.hasSuffix(".html"), name.contains("bookmark"), let text = try? String(contentsOf: url, encoding: .utf8) {
                export.bookmarks += bookmarks(html: text)
            } else if name.hasSuffix(".json"), name.contains("history"), let data = try? Data(contentsOf: url) {
                export.history += history(json: data)
            } else if name.hasSuffix(".csv"), name.contains("password"), let text = try? String(contentsOf: url, encoding: .utf8) {
                export.passwords += PasswordFile.parse(text)
            }
        }
        guard !export.bookmarks.isEmpty || !export.history.isEmpty || !export.passwords.isEmpty else { throw Failure.notAnExport }
        export.history.sort { $0.date > $1.date }
        return export
    }

    /// History.json: {"history": [{"url", "title", "time_usec"}…]}, the format browsers share for imports.
    static func history(json data: Data) -> [Visit] {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let items = (object as? [String: Any])?["history"] as? [[String: Any]] ?? object as? [[String: Any]] ?? []
        return items.compactMap { item in
            guard let url = item["url"] as? String, url.hasPrefix("http") else { return nil }
            let micro = (item["time_usec"] as? NSNumber)?.doubleValue ?? (item["visit_time"] as? NSNumber)?.doubleValue
            guard let micro else { return nil }
            return Visit(url: url, title: item["title"] as? String ?? "", date: Date(timeIntervalSince1970: micro / 1_000_000))
        }
    }

    /// Bookmarks.html, in the old Netscape format every browser exports: <H3> names a folder, the <DL> after
    /// it holds what's in it, and <A HREF> is a bookmark.
    static func bookmarks(html: String) -> [Bookmark] {
        var stack: [(title: String, items: [Bookmark])] = []
        var root: [Bookmark] = []
        var pendingFolder: String?
        var opened = false
        let scanner = Scanner(string: html)
        scanner.charactersToBeSkipped = nil
        while !scanner.isAtEnd {
            _ = scanner.scanUpToString("<")
            guard scanner.scanString("<") != nil, let tag = scanner.scanUpToString(">") else { break }
            _ = scanner.scanString(">")
            let upper = tag.uppercased()
            if upper.hasPrefix("H3") {
                pendingFolder = decode(scanner.scanUpToString("</") ?? "")
            } else if upper == "DL" || upper.hasPrefix("DL ") {
                // The first <DL> is the file itself; any other opens the folder just named.
                if opened { stack.append((pendingFolder ?? "Folder", [])) }
                opened = true
                pendingFolder = nil
            } else if upper == "/DL" {
                guard let folder = stack.popLast() else { continue }
                let made = Bookmark(title: folder.title, children: folder.items)
                if stack.isEmpty { root.append(made) } else { stack[stack.count - 1].items.append(made) }
            } else if upper.hasPrefix("A "), let href = attribute("HREF", in: tag) {
                let title = decode(scanner.scanUpToString("</") ?? "")
                let link = Bookmark(title: title.isEmpty ? href : title, url: href)
                if stack.isEmpty { root.append(link) } else { stack[stack.count - 1].items.append(link) }
            }
        }
        // A file cut short: keep what was in the folders still open.
        while let folder = stack.popLast() {
            let made = Bookmark(title: folder.title, children: folder.items)
            if stack.isEmpty { root.append(made) } else { stack[stack.count - 1].items.append(made) }
        }
        return root
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        guard let range = tag.range(of: name + "=\"", options: .caseInsensitive),
              let end = tag[range.upperBound...].firstIndex(of: "\"") else { return nil }
        return decode(String(tag[range.upperBound..<end]))
    }

    private static func decode(_ text: String) -> String {
        var out = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")] {
            out = out.replacingOccurrences(of: entity, with: character)
        }
        return out
    }
}
