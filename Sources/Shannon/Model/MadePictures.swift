import AppKit
import Observation
import AtlastKit
import ShannonCore

/// Pictures of what's in the Library, taken when Shannon shows a page: as a web tab, or in the Library. Kept on this
/// Mac beside your sessions, and gone with the thing's place in the Library.
@MainActor
@Observable
final class MadePictures {
    static let shared = MadePictures()

    /// Goes up when a picture is taken, by thing: what shows it looks again.
    private var taken: [String: Int] = [:]
    @ObservationIgnored private let kept = NSCache<NSString, NSImage>()
    @ObservationIgnored private var missing: Set<String> = []
    @ObservationIgnored private var folder: URL?

    func start(folder: URL) {
        self.folder = folder.appendingPathComponent("pictures", isDirectory: true)
        AtlastHost.onPageToKeep { [weak self] url in
            guard let self, let thing = Self.thing(at: url, in: ClaudeLibrary.shared.things) else { return nil }
            return { self.keep($0, of: thing) }
        }
    }

    /// The thing a page is, when Claude made it: by its address, or by its id in it.
    static func thing(at url: URL, in things: [MadeThing]) -> MadeThing? {
        let address = plain(url)
        return things.first { plain($0.url) == address }
            ?? things.first { $0.url.host() == url.host() && UUID(uuidString: $0.id) != nil && url.pathComponents.contains($0.id) }
    }

    /// Without what comes after ? and #, or a last slash.
    private static func plain(_ url: URL) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.query = nil
        parts?.fragment = nil
        let text = parts?.string ?? url.absoluteString
        return text.hasSuffix("/") ? String(text.dropLast()) : text
    }

    func picture(of thing: MadeThing) -> NSImage? {
        _ = taken[thing.id]
        if let image = kept.object(forKey: thing.id as NSString) { return image }
        guard !missing.contains(thing.id), let file = file(thing.id), let image = NSImage(contentsOf: file) else { missing.insert(thing.id); return nil }
        kept.setObject(image, forKey: thing.id as NSString)
        return image
    }

    /// Changes with the picture; nil without one. For the phone, which keeps those it has.
    func stamp(of thing: MadeThing) -> Int? {
        let times = taken[thing.id] ?? 0
        if let known = stamps[thing.id], known.times == times { return known.stamp }
        let made = file(thing.id).flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        let stamp = made.map { Int($0.timeIntervalSince1970) }
        stamps[thing.id] = (times, stamp)
        return stamp
    }
    @ObservationIgnored private var stamps: [String: (times: Int, stamp: Int?)] = [:]

    /// The picture as it's kept, a JPEG.
    func data(of thing: MadeThing) -> Data? { file(thing.id).flatMap { try? Data(contentsOf: $0) } }

    func forget(_ id: String) {
        kept.removeObject(forKey: id as NSString)
        if let file = file(id) { try? FileManager.default.removeItem(at: file) }
        taken[id, default: 0] += 1
    }

    private func keep(_ picture: Data, of thing: MadeThing) {
        guard let folder, let file = file(thing.id), let image = NSImage(data: picture) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? picture.write(to: file, options: .atomic)
        kept.setObject(image, forKey: thing.id as NSString)
        missing.remove(thing.id)
        taken[thing.id, default: 0] += 1
    }

    /// A doc's id is its whole address: only letters and numbers of it make the name.
    private func file(_ id: String) -> URL? {
        let name = String(id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" }.map(Character.init).suffix(80))
        return name.isEmpty ? nil : folder?.appendingPathComponent(name + ".jpg")
    }
}
