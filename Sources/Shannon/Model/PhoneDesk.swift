import AppKit
import AtlastKit
import Network
import PhoneLink
import ShannonCore
import SystemConfiguration

/// Your iPhone's way to the chats on this Mac. Nothing of it runs until you connect one: then the Mac shows each
/// phone the list of chats and the one it's on, and does what the phone asks (`Order`), over the Wi-Fi you share or
/// through your own iCloud. Everything is sealed with a key only the two have (`Pair`).
@MainActor @Observable
final class PhoneDesk {
    static let shared = PhoneDesk()

    /// The phones that may look and ask.
    private(set) var phones: [Pair] = []
    /// The code on show in Settings.
    private(set) var reception: Reception?
    /// The phone that just scanned it.
    private(set) var justAdded: UUID?
    /// Phones on the same Wi-Fi now.
    private(set) var near: Set<UUID> = []
    /// When each was last heard.
    private(set) var heard: [UUID: Date] = [:]
    /// Why it only works on the same Wi-Fi.
    private(set) var awayProblem: String?
    /// The keychain couldn't be read: nothing is written over it.
    private(set) var keysUnread = false

    /// Plugged in, the Mac stays awake for the phone: one that sleeps can't answer.
    var staysAwake = UserDefaults.standard.object(forKey: "phoneStaysAwake") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(staysAwake, forKey: "phoneStaysAwake")
            KeepAwake.shared.look()
        }
    }

    /// A page you open on the phone gets the sign-ins of its site from this Mac's browser.
    var givesSignIns = UserDefaults.standard.object(forKey: "phoneSignIns") as? Bool ?? true { didSet { UserDefaults.standard.set(givesSignIns, forKey: "phoneSignIns") } }

    static let macName = (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
    /// Signed for iCloud. Without it, `CKContainer` would stop the app.
    static let hasCloud: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil)
        return (value as? [String])?.contains(CloudRoad.container) == true
    }()

    /// Whether Settings has a page for it. A Mac that isn't signed for iCloud can't keep a phone's key, or be reached from
    /// outside; and before the app is in Apple's store, there's nothing to connect (`phoneEarly` is for who tries it first).
    var isOffered: Bool {
        #if DEBUG
        true
        #else
        Self.hasCloud && (isInStore || !phones.isEmpty || UserDefaults.standard.bool(forKey: "phoneEarly"))
        #endif
    }
    private(set) var isInStore = UserDefaults.standard.bool(forKey: "phoneInStore")
    @ObservationIgnored private var askedStore = Date.distantPast

    /// Asks Apple's store whether the iPhone app is there, when Settings opens, until it is.
    func lookInStore() async {
        guard Self.hasCloud, !isInStore, Date().timeIntervalSince(askedStore) > 3600 else { return }
        askedStore = Date()
        struct Answer: Decodable { let resultCount: Int }
        let country = Locale.current.region?.identifier ?? "US"
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=6854376573&country=\(country)"),
              let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)),
              let answer = try? JSONDecoder().decode(Answer.self, from: data), answer.resultCount > 0 else { return }
        isInStore = true
        UserDefaults.standard.set(true, forKey: "phoneInStore")
    }

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var links: [UUID: PhoneAtDesk] = [:]
    @ObservationIgnored private var strangers: [NearLine] = []
    @ObservationIgnored private var host: NearHost?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var guestCloud: CloudRoad?

    /// Chats that asked or finished and no phone was told about, and what was so before.
    @ObservationIgnored private var toTell: [UUID: CloudRoad.Kind] = [:]
    @ObservationIgnored private var states: [UUID: ChatState]?
    /// Waiting for their words since.
    @ObservationIgnored private var tellingSince: Date?
    @ObservationIgnored private let glance = PhoneGlance()

    func start(_ model: AppModel) {
        self.model = model
        let kept = load()
        keysUnread = kept == nil
        phones = kept ?? []
        phones.forEach(link)
        if !phones.isEmpty { open() }
    }

    // MARK: Connecting one

    func showCode() {
        justAdded = nil
        let new = Reception(mac: Self.macName)
        reception = new
        open()
        guard Self.hasCloud else { return }
        let cloud = CloudRoad(pair: new.invite.pair)
        guestCloud = cloud
        Task { [weak self] in
            // The phone makes the place in iCloud as it scans the code: looked for until then.
            while let self, self.reception?.invite == new.invite, !new.isOver() {
                if let parcels = try? await cloud.look(mine: []) { for parcel in parcels where parcel.kind == .join { self.welcome(parcel, by: nil) } }
                try? await Task.sleep(for: .seconds(2))
            }
            if let self, self.reception?.invite == new.invite { self.hideCode() }
        }
    }

    func hideCode() {
        reception = nil
        guestCloud = nil
        if phones.isEmpty { close() }
    }

    private func welcome(_ parcel: Parcel, by line: NearLine?) {
        guard let reception, parcel.pair == reception.invite.pair, let pair = reception.welcome(parcel.body) else { line?.end(); return }
        self.reception = nil // good for one phone
        guestCloud = nil
        phones.append(pair)
        save()
        justAdded = pair.id
        DebugLog.write("phone \(pair.id.uuidString.prefix(4)) connected, near=\(line != nil)")
        link(pair)
        if let line { links[pair.id]?.take(line) }
    }

    /// Disconnects a phone: its key goes, and what's in iCloud for it.
    func remove(_ id: UUID) {
        guard phones.contains(where: { $0.id == id }) else { return }
        phones.removeAll { $0.id == id }
        links.removeValue(forKey: id)?.end()
        near.remove(id)
        heard[id] = nil
        UserDefaults.standard.removeObject(forKey: "phoneOrders." + id.uuidString)
        save()
        if Self.hasCloud { Task { try? await CloudRoad(pair: id).remove() } }
        if phones.isEmpty, reception == nil { close() }
    }

    private func link(_ pair: Pair) {
        guard let model, links[pair.id] == nil else { return }
        let new = PhoneAtDesk(pair, model: model, hasCloud: Self.hasCloud)
        new.changed = { [weak self, weak new] in
            guard let self, let new else { return }
            if new.isNear { near.insert(pair.id) } else { near.remove(pair.id) }
            heard[pair.id] = new.heardAt
            if awayProblem != new.problem { awayProblem = new.problem }
        }
        new.left = { [weak self] in self?.remove(pair.id) }
        links[pair.id] = new
    }

    // MARK: Being there

    private func open() {
        if host == nil {
            var announced = true, port: UInt16?
            #if DEBUG
            // A copy tested behind what you do: this Mac only, so macOS has nothing to ask you.
            if BackgroundCopy.on { (announced, port) = (false, ProcessInfo.processInfo.environment["SHANNON_PHONE_PORT"].flatMap(UInt16.init)) }
            #endif
            let host = NearHost(announced: announced, port: port)
            host.onLine = { [weak self] in self?.greet($0) }
            host.start()
            self.host = host
        }
        if Self.hasCloud { NSApp.registerForRemoteNotifications() } // quiet ones, which ask nothing
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled, let self {
                self.look()
                // Quick only while a phone looks on.
                try? await Task.sleep(for: self.links.values.contains(where: \.isWatched) ? .milliseconds(300) : .seconds(2))
            }
        }
    }

    private func close() {
        loop?.cancel()
        host?.stop()
        (loop, host, states) = (nil, nil, nil)
        strangers.forEach { $0.end() }
        strangers = []
        toTell = [:]
    }

    /// Someone on the Wi-Fi: a phone that has its key, or one that has the code on show. Anyone else is let go.
    private func greet(_ line: NearLine) {
        guard strangers.count < 8 else { return line.end() }
        strangers.append(line)
        line.onEnd = { [weak self, weak line] in self?.strangers.removeAll { $0 === line } }
        line.onParcel = { [weak self, weak line] parcel in
            guard let self, let line else { return }
            strangers.removeAll { $0 === line }
            if parcel.kind == .join { return welcome(parcel, by: line) }
            guard let link = links[parcel.pair], link.knows(parcel) else { return line.end() }
            link.take(line, saying: parcel)
        }
        line.start()
        Task { [weak self, weak line] in
            try? await Task.sleep(for: .seconds(10))
            if let self, let line, strangers.contains(where: { $0 === line }) { line.end() }
        }
    }

    /// iCloud woke Shannon: something came.
    func woke() { links.values.forEach { $0.lookSoon() } }

    private func look() {
        guard let model, !model.launching, !links.isEmpty else { return }
        var list = model.chatsForPhone()
        glance.fill(&list, model, watched: links.values.contains(where: \.isWatched))
        note(list)
        for link in links.values { link.show(list) }
        if !links.values.contains(where: \.wantsFilm) { PhonePlaces.shared.forgetFilms() }
        tell(list)
    }

    // MARK: Telling the phone, once you're away

    private func note(_ list: ChatList) {
        let now = Dictionary(list.chats.filter { $0.isUnlisted != true }.map { ($0.id, $0.state) }) { a, _ in a }
        defer { states = now }
        guard let before = states else { return }
        for (chat, state) in now where before[chat] != state {
            switch state {
            case .needsYou: toTell[chat] = .needsYou
            case .done: if !isQuiet(chat) { toTell[chat] = .done }
            default: toTell[chat] = nil // answered, read, or at work again
            }
        }
        for chat in toTell.keys where now[chat] == nil { toTell[chat] = nil }
    }

    /// Done in the window that's in front, where it's never marked as news.
    func finishedInFront(_ pane: UUID) { if !links.isEmpty, !isQuiet(pane) { toTell[pane] = .done } }

    /// A schedule's run you didn't write to.
    private func isQuiet(_ pane: UUID) -> Bool { model?.layout.location(ofPane: pane).map { model?.isQuietRun($0.tab) == true } ?? true }

    /// Nobody has touched this Mac for a minute.
    private var isAway: Bool {
        #if DEBUG
        if BackgroundCopy.on { return true }
        #endif
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 60
    }

    /// Those that ask first, a few at a time: more than that, and you'd open the app anyway.
    private func tell(_ list: ChatList) {
        guard !toTell.isEmpty, isAway else { return }
        let news = list.chats.filter { toTell[$0.id] != nil }
        // Its words are read a moment later.
        if news.contains(where: { chat in toTell[chat.id] == .needsYou ? !links.values.contains { $0.canRead(chat.id) } : !glance.hasRead(chat.id) }), Date().timeIntervalSince(tellingSince ?? Date()) < 6 {
            if tellingSince == nil { tellingSince = Date() }
            return
        }
        let kinds = toTell
        (toTell, tellingSince) = ([:], nil)
        for kind in [CloudRoad.Kind.needsYou, .done] {
            for chat in news.filter({ kinds[$0.id] == kind }).prefix(3) { for link in links.values where !link.isWatched { link.tell(kind, chat, in: list) } }
        }
    }

    // MARK: Keeping them

    private static let shelf = KeyShelf(service: "Shannon phones")

    private func load() -> [Pair]? {
        #if DEBUG
        // A test copy isn't signed as the real one: its keys are in its own folder.
        guard let data = try? Data(contentsOf: file) else { return [] }
        return try? JSONDecoder().decode([Pair].self, from: data)
        #else
        // Only an app with a profile has this keychain; without one no phone was ever added.
        return Self.hasCloud ? Self.shelf.load() : []
        #endif
    }

    private func save() {
        #if DEBUG
        try? JSONEncoder().encode(phones).write(to: file)
        #else
        if !keysUnread { Self.shelf.save(phones) }
        #endif
    }

    #if DEBUG
    private var file: URL { (model?.supportFolder ?? FileManager.default.temporaryDirectory).appending(path: "phones.json") }
    #endif
}
