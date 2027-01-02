import AppKit
import AtlastKit
import AVFoundation
import CryptoKit
import PhoneLink
import ShannonCore

/// What the phone's places show, beside its chats: the Library, Videos, Scheduled, your account and its plugins, and
/// their pictures. The same for every phone, and worked out only while one looks.
@MainActor
final class PhonePlaces {
    static let shared = PhonePlaces()

    private var made: Places?
    private var madeAt = Date.distantPast
    private var looked: [Place: Date] = [:]
    /// The videos as they were last named to a phone: it can ask for these, and for no other file.
    private var videos: [String: MadeVideo] = [:]
    /// The videos opened on a phone from a chat's own words, wherever they are.
    private var named: [String: MadeVideo] = [:]
    private var lengths: [String: Double] = [:]
    private var measuring = false
    /// Plugins being switched, and to what.
    private var switching: [String: Bool] = [:]

    /// Something was changed from the phone: it sees that at once.
    func changed() { madeAt = .distantPast }

    /// `fresh`: someone looks at them. Else the last ones will do.
    func places(_ model: AppModel, fresh: Bool = true) -> Places {
        if let made, !fresh || Date().timeIntervalSince(madeAt) < 2 { return made }
        let new = make(model)
        (made, madeAt) = (new, Date())
        return new
    }

    /// You're in this place on the phone: what's in it is read again, as when you open it on the Mac.
    func look(at place: Place, _ model: AppModel) {
        guard Date().timeIntervalSince(looked[place] ?? .distantPast) > 30 else { return }
        looked[place] = Date()
        switch place {
        case .chats, .scheduled: break
        case .library, .design: ClaudeLibrary.shared.refresh()
        case .videos: Task { await VideoShelf.shared.refresh(folders: model.foldersInUse); measure() }
        case .account: PlanWatch.shared.refresh(ifOlderThan: 120)
        case .plugins: if !PluginShelf.shared.loadedOnce || switching.isEmpty { PluginShelf.shared.load() }
        }
    }

    private func make(_ model: AppModel) -> Places {
        var places = Places()
        places.person = NSFullUserName()
        let status = ClaudeAccount.shared.status
        if status?.signedIn == true { (places.account, places.plan) = (status?.email, status?.plan) }
        places.limits = AIProvider.allCases.flatMap { ai in
            (PlanWatch.shared.usage[ai]?.current(now: Date()) ?? []).map { .init(ai: ai.name, title: $0.title, percent: $0.percent, resetsAt: $0.resetsAt) }
        }

        // Which session is open where: asked once for all of them.
        var open: [String: UUID] = [:]
        for (pane, agent) in model.agents { if let session = agent.sessionID { open[session] = pane } }
        func chat(_ session: String) -> (String?, UUID?) {
            // Nothing of a private window goes to the phone.
            guard let pane = open[session], let (window, tab) = model.layout.location(ofPane: pane), !model.atlast(window).isPrivate else { return (ClaudeLibrary.shared.title(ofSession: session), nil) }
            return (model.title(ofPane: pane, in: tab), pane)
        }

        places.things = ClaudeLibrary.shared.things.prefix(Places.mostThings).map { thing(of: $0, chat($0.session), model) }
        places.isReadingThings = ClaudeLibrary.shared.firstLook
        var known: [String: MadeVideo] = [:]
        places.videos = VideoShelf.shared.videos.prefix(Places.mostVideos).map { video in
            let id = Self.id(of: video), (name, pane) = chat(video.session)
            known[id] = video
            return .init(id: id, name: video.name, chat: name ?? model.chatTitle(of: video), open: pane, from: Self.from(video.folder, video.changed, model), seconds: lengths[id])
        }
        videos = known
        places.isReadingVideos = VideoShelf.shared.firstLook
        places.schedules = RoutineBook.shared.routines.map { schedule(of: $0, model) }
        if PluginShelf.shared.loadedOnce {
            for (id, _) in switching where !PluginShelf.shared.busy.contains(id) { switching[id] = nil }
            places.plugins = PluginShelf.shared.installed.map { .init(id: $0.id, name: PluginShelf.displayName($0.name), what: $0.description, isOn: switching[$0.id] ?? $0.enabled) }
        }
        return places
    }

    private func thing(of thing: MadeThing, _ chat: (String?, UUID?), _ model: AppModel) -> Places.Thing {
        .init(id: thing.id, kind: .init(rawValue: thing.kind.rawValue) ?? .page, title: thing.title, url: thing.url, chat: chat.0, open: chat.1,
              from: Made.from(thing, model: model), picture: MadePictures.shared.stamp(of: thing).map { "\(Self.short(thing.id))-\($0)" })
    }

    /// What a chat made in its last answer, for its end. What it made before is in the Library: under a later answer
    /// it looked like a part of that one.
    func made(by chat: UUID, _ model: AppModel) -> (things: [Places.Thing], videos: [Places.Video]) {
        let places = places(model)
        return (Array(places.things.filter { $0.open == chat && isOfLastAnswer($0, chat, model) }.prefix(3)),
                Array(places.videos.filter { video in video.open == chat && videos[video.id].map { Self.isAfter($0.changed, chat, model) } ?? false }.prefix(3)))
    }

    func isOfLastAnswer(_ thing: Places.Thing, _ chat: UUID, _ model: AppModel) -> Bool {
        ClaudeLibrary.shared.things.first { $0.id == thing.id }.map { Self.isAfter($0.changed, chat, model) } ?? false
    }

    private static func isAfter(_ date: Date, _ chat: UUID, _ model: AppModel) -> Bool { model.agents[chat]?.usage?.lastPromptAt.map { date >= $0 } ?? false }

    /// "Shop, today".
    private static func from(_ folder: String?, _ date: Date, _ model: AppModel) -> String {
        let project = folder.map { Project.holding(folder: $0, in: model.projects)?.name ?? URL(fileURLWithPath: $0).lastPathComponent }, day = Made.day(date)
        return project.map { "\($0), \(day)" } ?? day.prefix(1).uppercased() + day.dropFirst()
    }

    private static func short(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined() }
    static func id(of video: MadeVideo) -> String { short("\(video.path) \(video.changed.timeIntervalSince1970) \(video.size)") }

    // MARK: Schedules

    private func schedule(of routine: Routine, _ model: AppModel) -> Places.Schedule {
        let tabs = model.layout.windows.flatMap(\.tabs).filter { $0.routineID == routine.id }
        let runs = RoutineRuns.grouped(tabs, routines: []).first?.all ?? []
        var all = runs.map { tab in
            Places.Schedule.Run(id: tab.id.uuidString, at: tab.ranAt, open: tab.panes.first?.id, state: tab.panes.first.map { model.phoneState(ofPane: $0.id, in: tab) } ?? .quiet)
        }
        all += (runs.flatMap { $0.earlierRuns ?? [] }).sorted { ($0.ranAt ?? .distantPast) > ($1.ranAt ?? .distantPast) }.map { .init(id: $0.id, at: $0.ranAt, open: nil, state: .quiet) }
        let last = routine.lastTab.flatMap { id in tabs.first { $0.id == id } }
        return .init(id: routine.id, name: routine.name, prompt: routine.prompt, words: routine.schedule(),
                     when: .init(.init(rawValue: routine.repeats.rawValue) ?? .daily, hour: routine.hour, minute: routine.minute, weekday: routine.weekday),
                     project: routine.projectID, ai: (routine.ai ?? .claude).rawValue, next: routine.paused ? nil : routine.next(after: .now), lastRun: routine.lastRun,
                     isPaused: routine.paused, isHidden: routine.hidesRuns == true, problem: routine.problem,
                     state: last.flatMap { tab in tab.panes.first.map { model.phoneState(ofPane: $0.id, in: tab) } } ?? .quiet,
                     runs: Array(all.prefix(Places.mostRuns)))
    }

    /// Returns why it couldn't, or the chat a run started.
    func change(_ id: UUID, _ change: Order.Change) -> Result<UUID?, RoutineProblem> {
        defer { changed() }
        let book = RoutineBook.shared
        guard var routine = book.routine(id) else { return .failure(RoutineProblem(message: "That schedule isn’t on your Mac anymore.")) }
        switch change {
        case .run:
            book.run(id)
            guard let now = book.routine(id) else { return .success(nil) }
            if let problem = now.problem { return .failure(RoutineProblem(message: problem)) }
        case .pause: book.setPaused(id, true)
        case .resume: book.setPaused(id, false)
        case .hide: book.setHidden([id], true)
        case .show: book.setHidden([id], false)
        case .delete: book.remove(id)
        case .move(let when):
            guard when.isSane, let repeats = Routine.Repeat(rawValue: when.every.rawValue) else { return .failure(RoutineProblem(message: "That time doesn’t work.")) }
            var new = routine
            (new.repeats, new.hour, new.minute, new.weekday) = (repeats, when.hour, when.minute, when.weekday)
            routine.edit(as: new)
            book.update(routine)
        }
        return .success(nil)
    }

    // MARK: Plugins

    /// Claude Code takes a few seconds to switch one. Returns what went wrong.
    func turn(_ id: String, on: Bool) async -> String? {
        let shelf = PluginShelf.shared
        if !shelf.loadedOnce { shelf.load() }
        for _ in 0..<240 where !shelf.loadedOnce || shelf.busy.contains(id) { try? await Task.sleep(for: .milliseconds(500)) }
        guard let plugin = shelf.installed.first(where: { $0.id == id }) else { return "That plugin isn’t on your Mac anymore." }
        guard plugin.enabled != on else { return nil }
        switching[id] = on
        shelf.setEnabled(plugin, on)
        changed()
        for _ in 0..<400 where shelf.busy.contains(id) { try? await Task.sleep(for: .milliseconds(500)) }
        switching[id] = nil
        changed()
        guard shelf.installed.first(where: { $0.id == id })?.enabled != on else { return nil }
        return "\(PluginShelf.displayName(plugin.name)) couldn’t be turned \(on ? "on" : "off")."
    }

    // MARK: Pictures

    /// Those asked for, small. One that isn't there comes back empty, so it isn't asked for for ever.
    func pictures(_ keys: [String], _ model: AppModel) async -> Pictures {
        let places = places(model)
        var all: [String: Data] = [:]
        for key in keys.prefix(Pictures.most) {
            if key.hasPrefix(Self.ofProfile) {
                all[key] = AtlastHost.profilePictures.first { Self.key(ofProfile: $0.id, $0.picture) == key }.flatMap { Self.jpeg($0.picture) } ?? Data()
            } else if key.hasPrefix("video-"), let video = video(String(key.dropFirst("video-".count))) {
                let about = await VideoPictures.shared.about(video)
                if let seconds = about.seconds { lengths[Self.id(of: video)] = seconds }
                all[key] = about.picture.flatMap(Self.jpeg) ?? Data()
            } else if let thing = places.things.first(where: { $0.picture == key }), let own = ClaudeLibrary.shared.things.first(where: { $0.id == thing.id }) {
                all[key] = MadePictures.shared.data(of: own) ?? Data()
            } else { all[key] = Data() }
        }
        return Pictures(all)
    }

    private static let ofProfile = "profile-"
    /// A new picture is another one.
    static func key(ofProfile id: String, _ picture: NSImage) -> String { ofProfile + short("\(id) \(picture.tiffRepresentation?.count ?? 0)") }
    /// The profiles with a picture, and what the phone asks it by. Worked out once for each picture.
    func pictureKeys() -> [String: String] {
        Dictionary(uniqueKeysWithValues: AtlastHost.profilePictures.map { one in
            if let had = profileKeys[one.id], had.picture === one.picture { return (one.id, had.key) }
            let key = Self.key(ofProfile: one.id, one.picture)
            profileKeys[one.id] = (one.picture, key)
            return (one.id, key)
        })
    }

    private static func jpeg(_ image: NSImage) -> Data? {
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: picture).representation(using: .jpeg, properties: [.compressionFactor: 0.7])
    }

    private var profileKeys: [String: (picture: NSImage, key: String)] = [:]

    /// How long the first ones run, for their list.
    private func measure() {
        guard !measuring else { return }
        measuring = true
        Task {
            for video in VideoShelf.shared.videos.prefix(60) where lengths[Self.id(of: video)] == nil {
                if let seconds = await VideoPictures.shared.about(video).seconds { lengths[Self.id(of: video)] = seconds }
            }
            measuring = false
            changed()
        }
    }

    // MARK: Videos

    enum FilmTrouble: Error { case gone, long, unreadable
        var words: String {
            switch self {
            case .gone: "This video isn’t on your Mac anymore."
            case .long: "This video is too long to send. Watch it on your Mac."
            case .unreadable: "Your Mac couldn’t read this video."
            }
        }
    }

    private var films: [String: Task<Data, any Error>] = [:]
    private func video(_ id: String) -> MadeVideo? { videos[id] ?? named[id] }

    /// A video a chat named, for the phone to ask for.
    func name(_ path: String, in chat: UUID, _ model: AppModel) -> Places.Video? {
        guard let about = try? FileManager.default.attributesOfItem(atPath: path), let size = (about[.size] as? NSNumber)?.uint64Value, let changed = about[.modificationDate] as? Date,
              let tab = model.layout.location(ofPane: chat)?.tab else { return nil }
        let agent = model.agents[chat], folder = agent?.cwd ?? tab.pane(chat)?.cwd
        let video = MadeVideo(path: path, ai: agent?.ai ?? .claude, session: agent?.sessionID ?? "", folder: folder, changed: changed, size: size, finished: true), id = Self.id(of: video)
        named[id] = video
        return .init(id: id, name: video.name, chat: model.title(ofPane: chat, in: tab), open: chat, from: Self.from(folder, changed, model), seconds: lengths[id])
    }

    /// The video, small enough to travel. The last one is kept, to go on where it stopped.
    func film(_ id: String) -> Task<Data, any Error> {
        if let task = films[id] { return task }
        films.values.forEach { $0.cancel() }
        let video = video(id)
        let task = Task.detached(priority: .userInitiated) { () throws -> Data in
            guard let video, FileManager.default.fileExists(atPath: video.path) else { throw FilmTrouble.gone }
            return try await Self.shrink(video.url)
        }
        films = [id: task]
        return task
    }
    /// Nobody watches one now.
    func forgetFilms() { films.values.forEach { $0.cancel() }; films = [:] }

    private nonisolated static let mostFilm: Int64 = 40_000_000

    /// The best size that isn't too big to send.
    private nonisolated static func shrink(_ url: URL) async throws -> Data {
        let asset = AVURLAsset(url: url)
        guard (try? await asset.load(.isExportable)) == true else { throw FilmTrouble.unreadable }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
        // One an iPhone plays as it is, and small: nothing to make.
        if size < 12_000_000, ["mp4", "m4v", "mov"].contains(url.pathExtension.lowercased()), await isPlain(asset) { return try Data(contentsOf: url) }
        for preset in [AVAssetExportPreset1280x720, AVAssetExportPreset960x540, AVAssetExportPreset640x480] {
            try Task.checkCancellation()
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            session.shouldOptimizeForNetworkUse = true
            session.outputFileType = .mp4
            let likely = (try? await session.estimatedOutputFileLengthInBytes) ?? 0
            if likely > (preset == AVAssetExportPreset640x480 ? mostFilm : 20_000_000) { continue }
            let out = FileManager.default.temporaryDirectory.appending(path: "film-\(UUID().uuidString).mp4")
            defer { try? FileManager.default.removeItem(at: out) }
            do { try await session.export(to: out, as: .mp4) } catch { if error is CancellationError { throw error }; throw FilmTrouble.unreadable }
            let data = try Data(contentsOf: out)
            guard data.count <= mostFilm else { continue }
            return data
        }
        throw FilmTrouble.long
    }

    private nonisolated static func isPlain(_ asset: AVURLAsset) async -> Bool {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first, let formats = try? await track.load(.formatDescriptions) else { return false }
        return formats.allSatisfy { [kCMVideoCodecType_H264, kCMVideoCodecType_HEVC].contains(CMFormatDescriptionGetMediaSubType($0)) }
    }
}
