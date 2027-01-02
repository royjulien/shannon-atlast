import Foundation

/// Where the layout is kept between two runs: a JSON file, and beside it what may be needed to put one back by hand.
public struct LayoutStore: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    /// `layout.json` in Shannon's own folder; `SHANNON_SUPPORT_DIR` names another one, for the copies used in tests.
    public static func `default`() -> LayoutStore {
        let folder = ProcessInfo.processInfo.environment["SHANNON_SUPPORT_DIR"].map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? .applicationSupportDirectory.appending(path: "Shannon", directoryHint: .isDirectory)
        return LayoutStore(url: folder.appending(path: "layout.json"))
    }

    /// The file as it was before a save with fewer windows, in case that was a mistake.
    public var beforeLosingWindows: URL { url.appendingPathExtension("prev") }
    /// A file that couldn't be read, out of the way of the next save.
    public var unreadable: URL { url.appendingPathExtension("corrupt") }

    /// Nil when there's nothing to bring back. A window without chats is something: it has its profile and its pages.
    public func load() -> AppLayout? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let saved = Self.read(data) else {
            let files = FileManager.default
            try? files.removeItem(at: unreadable)
            try? files.moveItem(at: url, to: unreadable)
            return nil
        }
        return saved.windows.count + saved.closedWindows.count > 0 ? saved : nil
    }

    public func save(_ layout: AppLayout) throws {
        if let last = try? Data(contentsOf: url), let windows = Self.read(last)?.windows, windows.count > layout.windows.count {
            try? last.write(to: beforeLosingWindows, options: .atomic)
        }
        let json = JSONEncoder()
        json.outputFormatting = [.sortedKeys, .prettyPrinted]
        let data = try json.encode(layout.withoutEmptyClosed)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private static func read(_ data: Data) -> AppLayout? { try? JSONDecoder().decode(AppLayout.self, from: data) }
}
