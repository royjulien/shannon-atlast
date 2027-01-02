import AppKit
import Observation
import UniformTypeIdentifiers

/// Something you copied, in Shannon or anywhere else on the Mac.
struct Copied: Identifiable {
    enum Thing: Equatable {
        case text(String)
        /// A screenshot, or a page's "Copy Image", in the format it was copied in.
        case picture(Data, NSPasteboard.PasteboardType)
        /// Copied in the Finder.
        case files([URL])
    }

    let id = UUID()
    let thing: Thing
    let when: Date
    /// The chat it was copied in, or the app.
    let from: String?
    /// The picture, ready to draw: a row is drawn often.
    let preview: NSImage?

    init(_ thing: Thing, when: Date = .now, from: String?) {
        (self.thing, self.when, self.from) = (thing, when, from)
        preview = if case .picture(let data, _) = thing { NSImage(data: data) } else { nil }
    }

    fileprivate var pictureSize: Int { if case .picture(let data, _) = thing { data.count } else { 0 } }
}

extension Date {
    /// How long ago, short: "now", "5 min ago", "3 hr ago", and the date itself once it's a day.
    func ago(_ now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(self)
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        return seconds < 86400 ? "\(Int(seconds / 3600)) hr ago" : formatted(date: .abbreviated, time: .shortened)
    }
}

/// The last things you copied, for the message field's + menu. Only in memory: gone when Shannon quits.
@MainActor @Observable
final class CopiedThings {
    /// The newest first, each once.
    private(set) var all: [Copied] = []

    private enum Most {
        static let things = 50
        /// For all the pictures together: a screenshot can be several megabytes.
        static let pictureBytes = 200 << 20
    }

    /// Names the chat you're in, for what's copied in Shannon.
    @ObservationIgnored var chatInFront: () -> String? = { nil }
    /// The clipboard's own count of its changes, when last looked at.
    @ObservationIgnored private var seen = NSPasteboard.general.changeCount
    @ObservationIgnored private var watching: Task<Void, Never>?

    /// macOS tells nobody that something was copied, so the count is looked at, a little more than twice a second.
    func watch() {
        guard watching == nil else { return }
        try? FileManager.default.removeItem(at: Self.savedPictures) // the last run's
        watching = Task { [weak self] in
            while !Task.isCancelled {
                // The tolerance lets the Mac wake up for this and other things at once.
                try? await Task.sleep(for: .milliseconds(400), tolerance: .milliseconds(200))
                guard let self else { return }
                look()
            }
        }
    }

    private func look() {
        let board = NSPasteboard.general
        if board.changeCount == seen { return }
        // The last one is still on its way; this one is seen once that's over.
        if isReading { return }
        (seen, isReading) = (board.changeCount, true)
        let app = NSWorkspace.shared.frontmostApplication
        let from = app == .current ? chatInFront() : app?.localizedName
        // The app it was copied in hands it over only now, and may be busy; from your iPhone it comes over the air.
        // Waited for here, all of Shannon stood still for as long, once for half a minute.
        Self.reader.async {
            let thing = NSPasteboard.general.copiedThing
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isReading = false
                    if let thing { self.keep(Copied(thing, from: from)) }
                }
            }
        }
    }

    @ObservationIgnored private var isReading = false
    private static let reader = DispatchQueue(label: "Shannon clipboard", qos: .utility)

    private func keep(_ new: Copied) {
        var room = Most.pictureBytes - new.pictureSize
        let older = all.filter { $0.thing != new.thing }.prefix(Most.things - 1).filter { old in
            room -= old.pictureSize
            return old.pictureSize == 0 || room >= 0
        }
        all = [new] + older
    }

    func forget(_ one: Copied) { all.removeAll { $0.id == one.id } }
    func forgetAll() { all = [] }

    /// On the clipboard again, as if just copied. It keeps its place in the list.
    func copyAgain(_ one: Copied) {
        let board = NSPasteboard.general
        board.clearContents()
        switch one.thing {
        case .text(let text): board.setString(text, forType: .string)
        case .picture(let data, let type): board.setData(data, forType: type)
        case .files(let files):
            board.writeObjects(files.map { $0 as NSURL })
            // Claude Code's ⌃V takes PNG data and nothing else. With the first picture's beside them, the files still
            // paste as files in the Finder.
            if let png = files.lazy.compactMap(Self.png).first { board.pasteboardItems?.first?.setData(png, forType: .png) }
        }
        seen = board.changeCount
    }

    // MARK: - As files, to send with a message

    /// Where a copied picture becomes a file, once it's sent. Emptied the next time Shannon opens.
    private static let savedPictures = URL.temporaryDirectory.appending(path: "Shannon Clips", directoryHint: .isDirectory)

    func files(of one: Copied) -> [URL] {
        switch one.thing {
        case .text: return []
        case .files(let files): return files
        case .picture(let data, _):
            let name = one.when.ISO8601Format().replacing(":", with: ".")
            let file = Self.savedPictures.appending(path: "Clip \(name).png")
            do {
                try FileManager.default.createDirectory(at: Self.savedPictures, withIntermediateDirectories: true)
                guard let png = Self.png(data) else { return [] }
                try png.write(to: file)
                return [file]
            } catch { return [] }
        }
    }

    private static func png(_ picture: Data) -> Data? {
        NSBitmapImageRep(data: picture)?.representation(using: .png, properties: [:])
    }

    /// Nil for a file that's no picture.
    private static func png(_ file: URL) -> Data? {
        guard let type = UTType(filenameExtension: file.pathExtension), type.conforms(to: .image) else { return nil }
        let data = try? Data(contentsOf: file)
        return type.conforms(to: .png) ? data : data.flatMap { png($0) }
    }
}

private extension NSPasteboard {
    /// Marks an app leaves on what isn't to be kept: a password manager's copies, most of all (nspasteboard.org).
    static let notToKeep: [PasteboardType] = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
                                             "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword"].map { PasteboardType($0) }
    static let pictures: [PasteboardType] = [.png, .tiff, .init("public.jpeg"), .init("public.heic")]

    /// What's on it, as the kind you'd say it is. A file copied in the Finder comes with its name as text and its icon as
    /// a picture; cells copied in a spreadsheet, with a picture of them. The app puts the kind it means first.
    var copiedThing: Copied.Thing? {
        let types = types ?? []
        if types.contains(where: Self.notToKeep.contains) { return nil }
        let files = readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { return .files(files) }
        let text = string(forType: .string).flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
        let first = types.first { Self.pictures.contains($0) || ($0 == .string && text != nil) }
        if let first, first != .string, let data = data(forType: first), NSBitmapImageRep(data: data) != nil { return .picture(data, first) }
        return text.map { .text($0) }
    }
}
