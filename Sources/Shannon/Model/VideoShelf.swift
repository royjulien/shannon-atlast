import AppKit
import AVFoundation
import Observation
import ShannonCore

/// The videos your chats made (Videos), found in the chats' own files. Nothing is read before you first open the
/// page: then every chat (a few seconds), after that only what was added. The result is kept between launches.
@MainActor
@Observable
final class VideoShelf {
    static let shared = VideoShelf()

    private var found: [MadeVideo] = []
    /// Taken off the list by you (the files stay where they are).
    private var hidden = Set(UserDefaults.standard.stringArray(forKey: "videosHidden") ?? [])
    var videos: [MadeVideo] { hidden.isEmpty ? found : found.filter { !hidden.contains($0.path) } }
    /// Reading for the first time: nothing to show yet.
    private(set) var firstLook = true
    @ObservationIgnored private var index = VideoIndex()
    @ObservationIgnored private var reading = false
    @ObservationIgnored private var saved: URL?

    /// At launch: what was found last time, for Search.
    func start(folder: URL) {
        let saved = folder.appendingPathComponent("videos.json")
        self.saved = saved
        reading = true
        Task {
            let kept = await Task.detached(priority: .utility) { () -> (VideoIndex, [MadeVideo])? in
                guard let data = try? Data(contentsOf: saved), let index = try? JSONDecoder().decode(VideoIndex.self, from: data),
                      index.version == VideoIndex.version else { return nil }
                return (index, index.videos())
            }.value
            reading = false
            if let kept { (index, found, firstLook) = (kept.0, kept.1, false) }
        }
    }

    /// Reads what's new, and looks at which files are there.
    func refresh(folders: [String]) async {
        while reading { try? await Task.sleep(for: .milliseconds(50)) }
        guard !Task.isCancelled else { return }
        reading = true
        let index = index, saved = saved, home = OtherAIWatcher.home, claude = ClaudeLibrary.chats
        let (read, videos) = await Task.detached(priority: .userInitiated) {
            var index = index
            if index.refresh(home: home, claude: claude, folders: folders), let saved {
                try? FileManager.default.createDirectory(at: saved.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(index).write(to: saved, options: .atomic)
            }
            return (index, index.videos())
        }.value
        self.index = read
        reading = false
        if firstLook { firstLook = false }
        if videos != found { found = videos }
    }

    func remove(_ video: MadeVideo) {
        hidden.insert(video.path)
        UserDefaults.standard.set(Array(hidden), forKey: "videosHidden")
    }
}

/// A picture of each video and how long it runs. Taken a third of the way in: many start on black.
@MainActor
final class VideoPictures {
    static let shared = VideoPictures()
    final class About { let picture: NSImage?, seconds: Double?; init(_ picture: NSImage?, _ seconds: Double?) { self.picture = picture; self.seconds = seconds } }
    private let kept = NSCache<NSString, About>()

    private func key(_ video: MadeVideo) -> NSString { "\(video.path) \(video.changed.timeIntervalSince1970) \(video.size)" as NSString }

    func known(_ video: MadeVideo) -> About? { kept.object(forKey: key(video)) }

    func about(_ video: MadeVideo) async -> About {
        if let known = known(video) { return known }
        let (image, seconds) = await Self.look(video.url)
        let about = About(image.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }, seconds)
        if !Task.isCancelled { kept.setObject(about, forKey: key(video)) }
        return about
    }

    private nonisolated static func look(_ url: URL) async -> (CGImage?, Double?) {
        let asset = AVURLAsset(url: url)
        guard let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0 else { return (nil, nil) }
        let camera = AVAssetImageGenerator(asset: asset)
        camera.appliesPreferredTrackTransform = true
        camera.maximumSize = CGSize(width: 840, height: 840)
        // The nearest whole picture in the file will do: it needs no decoding of the ones before it.
        camera.requestedTimeToleranceBefore = .positiveInfinity
        camera.requestedTimeToleranceAfter = .positiveInfinity
        return (try? await camera.image(at: CMTime(seconds: length / 3, preferredTimescale: 600)).image, length)
    }

    /// "0:22", "12:05", "1:02:09".
    nonisolated static func clock(_ seconds: Double) -> String {
        let all = max(1, Int(seconds.rounded())), minutes = all / 60
        let end = String(format: "%02d", all % 60)
        return minutes < 60 ? "\(minutes):\(end)" : "\(minutes / 60):" + String(format: "%02d", minutes % 60) + ":\(end)"
    }
}

extension AppModel {
    // MARK: Videos

    func watch(_ video: MadeVideo, in windowID: UUID) {
        if place(of: windowID) != .videos { go(to: .videos, in: windowID) }
        watching[windowID] = video
        again { $0.watching[windowID] = $0.watching[windowID] }
    }

    func stopWatching(in windowID: UUID) {
        watching[windowID] = nil
        again { $0.watching[windowID] = $0.watching[windowID] }
        if let window = nsWindow(windowID), place(of: windowID) != nil { window.makeFirstResponder(nil) }
    }

    /// The name of the chat that made it.
    func chatTitle(of video: MadeVideo) -> String? {
        chatTitle(session: video.session) ?? PastChats.shared.all.first { $0.session == video.session }?.title ?? ClaudeLibrary.shared.sessionTitles[video.session]
    }

    func openChat(of video: MadeVideo, in windowID: UUID) {
        openPast(PastChat(ai: video.ai, session: video.session, title: chatTitle(of: video) ?? "", folder: video.folder ?? TerminalSession.homeDirectory, last: video.changed),
                 in: windowID)
    }
}
