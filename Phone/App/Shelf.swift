import SwiftUI

/// The pictures of what your chats made. Each comes from the Mac once, when it first comes into sight.
@MainActor @Observable
final class PictureShelf {
    /// Those that came: what shows one looks again.
    private var came: Set<String> = []
    @ObservationIgnored private var none: Set<String> = []
    /// In sight and not here yet, the latest last.
    @ObservationIgnored private var missing: [String] = []
    @ObservationIgnored private let kept = NSCache<NSString, UIImage>()
    @ObservationIgnored private let folder = URL.cachesDirectory.appending(path: "Pictures", directoryHint: .isDirectory)

    var wanted: [String]? { missing.isEmpty ? nil : Array(missing.suffix(Pictures.most)) }

    func picture(_ key: String) -> UIImage? {
        _ = came.contains(key)
        if let image = kept.object(forKey: key as NSString) { return image }
        guard let image = Demo.picture(key) ?? UIImage(contentsOfFile: file(key).path) else { return nil }
        kept.setObject(image, forKey: key as NSString)
        return image
    }

    /// It's on screen. True when it has to be asked for.
    func want(_ key: String) -> Bool {
        guard picture(key) == nil, !none.contains(key), !missing.contains(key) else { return false }
        missing.append(key)
        return true
    }

    /// Out of sight before it came: others go first.
    func leave(_ key: String) { missing.removeAll { $0 == key } }

    /// True when there are more to ask for.
    func take(_ new: Pictures) -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (key, data) in new.all {
            missing.removeAll { $0 == key }
            if data.isEmpty || UIImage(data: data) == nil { none.insert(key); continue }
            try? data.write(to: file(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            came.insert(key)
        }
        return !missing.isEmpty
    }

    func clear() {
        (came, none, missing) = ([], [], [])
        kept.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
    }

    /// A key is ours, and still never a way out of the folder.
    private func file(_ key: String) -> URL { folder.appending(path: String(key.filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(120)) + ".jpg") }
}

/// The video you opened, on its way from the Mac, and the last few, kept.
@MainActor @Observable
final class FilmReel {
    enum State: Equatable { case none, coming(Double), here(URL), trouble(String, canRetry: Bool) }
    private(set) var state = State.none
    @ObservationIgnored private var reel: Reel?
    /// One piece after the other, opened out of the way of what you do.
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let folder = URL.cachesDirectory.appending(path: "Films", directoryHint: .isDirectory)

    /// What to ask the Mac for.
    var wanted: (video: String, has: Int)? { reel.map { ($0.video, $0.has) } }

    /// True when the Mac has to send it.
    func open(_ video: String) -> Bool {
        stop()
        if let url = Demo.film(video) { state = .here(url); return false }
        let file = file(video)
        if FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            state = .here(file)
            return false
        }
        (reel, state) = (Reel(video), .coming(0))
        return true
    }

    func stop() { (reel, state) = (nil, .none) }

    /// The phone was disconnected: what it watched goes too.
    func clear() {
        stop()
        try? FileManager.default.removeItem(at: folder)
    }

    func take(_ open: @escaping @Sendable () -> Film?) {
        guard reel != nil else { return }
        let before = work
        work = Task {
            await before?.value
            let film = await Task.detached(priority: .userInitiated) { open() }.value
            guard let film, let video = reel?.video, film.video == video else { return }
            if let problem = film.problem { (reel, state) = (nil, .trouble(problem, canRetry: false)); return }
            guard let whole = reel?.take(film) else { state = .coming(reel?.share ?? 0); return }
            keep(whole, video)
        }
    }

    private func keep(_ data: Data, _ video: String) {
        let files = FileManager.default, file = file(video)
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        // The five you watched last.
        let old = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .sorted { Self.changed($0) > Self.changed($1) }.dropFirst(4)
        old.forEach { try? files.removeItem(at: $0) }
        reel = nil
        do { try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); state = .here(file) }
        catch { state = .trouble("There’s no room for this video on your iPhone.", canRetry: true) }
    }

    private static func changed(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
    private func file(_ video: String) -> URL { folder.appending(path: String(video.filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(80)) + ".mp4") }
}

/// A picture the Mac has, or a quiet stand-in until it's here.
struct MadePicture: View {
    let link: MacLink
    let key: String?
    let symbol: String
    var shape: CGFloat = 16.0 / 10

    var body: some View {
        Color.clear.aspectRatio(shape, contentMode: .fit)
            .overlay {
                if let key, let image = link.pictures.picture(key) { Image(uiImage: image).resizable().scaledToFill() } else {
                    ZStack { Ink.raised; Image(systemName: symbol).font(.system(size: 28, weight: .regular)).foregroundStyle(Ink.faint) }
                }
            }
            .clipped()
            .contentShape(.rect)
            .onAppear { if let key, link.pictures.want(key) { link.sayHereSoon() } }
            .onDisappear { if let key { link.pictures.leave(key) } }
            .onChange(of: key) { _, key in if let key, link.pictures.want(key) { link.sayHereSoon() } }
            .accessibilityHidden(true)
    }
}
