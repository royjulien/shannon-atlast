import AppKit
import AtlastKit
import IOKit
import ShannonCore

/// While a game is in front, what the AIs do out of sight keeps to the Mac's efficiency cores (`RoomForGames`): their
/// pages, and the programs and commands in their terminals. Nothing stops; it takes longer.
@MainActor @Observable
final class GameRoom {
    static let shared = GameRoom()

    var isOn = UserDefaults.standard.object(forKey: "roomForGames") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isOn, forKey: "roomForGames")
            if !isOn { end() }
        }
    }

    @ObservationIgnored private var room = RoomForGames()
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var last: (at: ContinuousClock.Instant, used: [pid_t: UInt64])?
    @ObservationIgnored private var isLooking = false
    /// Those it slowed down.
    @ObservationIgnored private var slowed: Set<MacProcess> = []
    /// Those that ran in the background of their own accord: left as they are, with what they start.
    @ObservationIgnored private var theirOwn: Set<MacProcess> = []

    func start(_ model: AppModel) {
        self.model = model
        Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { _ in MainActor.assumeIsolated { GameRoom.shared.look() } }.tolerance = 1
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { GameRoom.shared.end() }
        }
    }

    private var front: pid_t? {
        #if DEBUG
        // A test copy is never in front, and no game of yours is started for it.
        if let stand = UserDefaults.standard.object(forKey: "gameInFront") as? Int { return stand == 0 ? nil : pid_t(stand) }
        #endif
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else { return nil }
        return app.processIdentifier
    }

    private func look() {
        guard isOn, !isLooking else { return }
        guard let front else { end(); return }
        isLooking = true
        let asked = Set([front, room.app].compactMap(\.self))
        Self.queue.async {
            let used = GraphicsUse.time(of: asked)
            DispatchQueue.main.async { MainActor.assumeIsolated { GameRoom.shared.take(used, front: front) } }
        }
    }

    private static let queue = DispatchQueue(label: "Shannon games", qos: .utility)

    private func take(_ used: [pid_t: UInt64], front: pid_t) {
        isLooking = false
        // You came back while it looked.
        guard isOn, self.front == front else { return }
        let now = ContinuousClock.now, before = last
        last = (now, used)
        guard let before else { return }
        let passed = (now - before.at) / .nanoseconds(1)
        let was = room.app
        room.look(front: front) { app in
            guard let now = used[app], let then = before.used[app], now > then, passed > 0 else { return 0 }
            return Double(now - then) / passed
        }
        if room.app != nil { makeRoom() } else if was != nil { end() }
        if room.app != was { DebugLog.write("room for a game: \(room.app.map(String.init) ?? "over") (\(slowed.count) processes)") }
    }

    private func makeRoom() {
        // WebKit puts pages that rest in the background by itself, and takes them out: those count with the others.
        if slowed.isEmpty { theirOwn = programs().filter(\.isInBackground) }
        let own = theirOwn.reduce(into: Set<MacProcess>()) { $0.formUnion($1.family) }
        // The game itself can be one an AI started: what you're making together.
        let game = room.app.map { Set(MacProcess($0).family) } ?? []
        for process in programs().subtracting(own).union(pages).subtracting(game) {
            slowed.insert(process)
            process.work(inBackground: true)
        }
    }

    /// Full speed again, also for what was started meanwhile.
    func end() {
        (room, last) = (RoomForGames(), nil)
        guard !slowed.isEmpty else { return }
        let own = theirOwn.reduce(into: Set<MacProcess>()) { $0.formUnion($1.family) }
        for process in slowed.union(programs()).subtracting(own).union(pages) { process.work(inBackground: false) }
        (slowed, theirOwn) = ([], [])
    }

    /// The AIs' pages nobody sees.
    private var pages: Set<MacProcess> { Set(AtlastHost.unseenPagesOfAIs.map(MacProcess.init)) }

    /// Everything that runs in the terminals the AIs are in.
    private func programs() -> Set<MacProcess> {
        guard let model else { return [] }
        let shells = model.agents.keys.compactMap { model.sessions.existing($0)?.shellPid }.filter { $0 > 1 }
        return shells.reduce(into: []) { $0.formUnion(MacProcess($1).family) }
    }
}

/// How long the graphics chip has worked for an app, as the chip's driver counts it. Empty where it doesn't say (Intel).
private enum GraphicsUse {
    static func time(of apps: Set<pid_t>) -> [pid_t: UInt64] {
        var found: [pid_t: UInt64] = [:], chips: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &chips) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(chips) }
        each(chips) { chip in
            var clients: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(chip, kIOServicePlane, &clients) == KERN_SUCCESS else { return }
            defer { IOObjectRelease(clients) }
            each(clients) { client in
                // "pid 123, Name"
                guard let creator = value("IOUserClientCreator", of: client) as? String,
                      let pid = creator.split(separator: ",").first.flatMap({ pid_t($0.dropFirst(4)) }), apps.contains(pid),
                      let uses = value("AppUsage", of: client) as? [[String: Any]] else { return }
                found[pid, default: 0] += uses.reduce(0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0) }
            }
        }
        return found
    }

    private static func each(_ list: io_iterator_t, _ body: (io_object_t) -> Void) {
        while case let one = IOIteratorNext(list), one != 0 {
            body(one)
            IOObjectRelease(one)
        }
    }

    private static func value(_ key: String, of entry: io_object_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
