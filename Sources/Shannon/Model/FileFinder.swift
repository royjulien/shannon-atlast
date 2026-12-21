import Foundation
import Combine
import ShannonCore

/// The files under a Claude session's folder, by name, so a file Claude names without its
/// folders (`vocabulary_lineage.yaml`, `data/synonyms.json`) can still be opened. Each
/// folder is listed once in the background (and again after a minute, when asked); until
/// then a lookup finds nothing, and `version` changes when a listing is ready so Chat's
/// text can make its links.
final class FileFinder: ObservableObject, @unchecked Sendable {
    static let shared = FileFinder()

    /// Changes each time a folder's listing is ready.
    @Published private(set) var version = 0

    private struct Listing {
        var byName: [String: [String]] // file name → paths relative to the folder
        var made: Date
    }

    private let lock = NSLock()
    private var listings: [String: Listing] = [:]
    private var listing: Set<String> = []

    /// The path, relative to `folder`, of the file `reference` names (a name, or the end of a
    /// path), the one with the fewest folders above it if several match. Nil if none does,
    /// or the folder isn't listed yet.
    func find(_ reference: String, in folder: String) -> String? {
        let name = (reference as NSString).lastPathComponent
        guard Self.looksLikeFile(name), Self.canList(folder) else { return nil }
        lock.lock()
        let entry = listings[folder]
        let stale = entry.map { Date().timeIntervalSince($0.made) > 60 } ?? true
        lock.unlock()
        if stale { list(folder) }
        guard let candidates = entry?.byName[name] else { return nil }
        let suffix = "/" + reference.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return candidates
            .filter { ("/" + $0).hasSuffix(suffix) }
            .min { a, b in
                let da = a.split(separator: "/").count, db = b.split(separator: "/").count
                return da != db ? da < db : a < b
            }
    }

    /// "file.ext": a name with an extension, so plain words in code spans aren't looked up.
    static func looksLikeFile(_ name: String) -> Bool {
        guard name.count < 200, !name.contains(" "), let dot = name.lastIndex(of: "."),
              dot != name.startIndex else { return false }
        let ext = name[name.index(after: dot)...]
        return (1...12).contains(ext.count) && ext.allSatisfy { $0.isLetter || $0.isNumber }
            && ext.contains(where: \.isLetter)
    }

    /// Not your home folder or the disk's root: too big to list, and not a project.
    static func canList(_ folder: String) -> Bool {
        let f = (folder as NSString).standardizingPath
        return f != "/" && f != (NSHomeDirectory() as NSString).standardizingPath && !f.isEmpty
    }

    private func list(_ folder: String) {
        lock.lock()
        guard !listing.contains(folder) else { lock.unlock(); return }
        listing.insert(folder)
        lock.unlock()
        DispatchQueue.global(qos: .utility).async { [self] in
            let byName = Self.scan(folder)
            lock.lock()
            listings[folder] = Listing(byName: byName, made: Date())
            listing.remove(folder)
            lock.unlock()
            DispatchQueue.main.async { self.version += 1 }
        }
    }

    private static func scan(_ folder: String) -> [String: [String]] {
        var byName: [String: [String]] = [:]
        for path in FileIndex.files(in: folder, limit: 60_000) {
            byName[(path as NSString).lastPathComponent, default: []].append(path)
        }
        return byName
    }
}
