import Network
import SwiftUI
import UserNotifications

/// The phone's side of the link to your Mac: what the Mac shows, by the Wi-Fi or iCloud, and what you asked for that
/// it hasn't done yet.
@MainActor @Observable
final class MacLink {
    static let shared = MacLink()

    private(set) var pair: Pair?
    private(set) var list: ChatList?
    private(set) var talks: [UUID: Talk] = [:]

    /// Whether the Mac answers.
    enum Reach: Equatable { case looking, near, far, silent }
    private(set) var reach = Reach.looking
    /// What stops iCloud, in words.
    private(set) var trouble: String?
    /// The Mac disconnected this phone.
    private(set) var isGone = false
    /// Scanned, and waiting for the Mac's first word.
    private(set) var isConnecting = false
    private(set) var connectTrouble: String?

    /// What you sent that the chat doesn't show yet.
    struct Sent: Codable, Equatable, Identifiable {
        let id: UUID, chat: UUID?, text: String, photos: Int, at: Date
        var isHeard = false
        /// It wasn't sent after all: what to give the Mac again.
        var again: Order.What?
    }
    private(set) var sent: [Sent] = []
    /// What went wrong with something you asked, by its chat; under nil for a new one.
    private(set) var problems: [UUID?: String] = [:]
    /// Questions you've answered here, until the Mac says they're over.
    private(set) var answered: Set<UUID> = []
    /// The chat a new one became.
    private(set) var started: UUID?
    /// From a notification: the chat it was about opens.
    var cameFor: ChatState?

    var isActive = false { didSet { if isActive != oldValue { isActive ? wake() : rest() } } }
    /// The chat on screen.
    var chat: UUID? { didSet { if chat != oldValue { earlier = 0; sayHere() } } }
    private var earlier = 0

    @ObservationIgnored private var queue = OrderQueue()
    /// Done or on their way, to say what came of them.
    @ObservationIgnored private var recent: [UUID: Order] = [:]
    @ObservationIgnored private var told: Set<UUID> = []
    @ObservationIgnored private var newest = Newest()
    @ObservationIgnored private var numbers = Numbering()
    @ObservationIgnored private var finder: NearFinder?
    @ObservationIgnored private var cloud: CloudRoad?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var waitsUntil = Date.distantPast
    @ObservationIgnored private var hereSent: (number: Int64, at: Date)?
    /// The first word the Mac hasn't answered since it last did.
    @ObservationIgnored private var askedAt: Date?
    @ObservationIgnored private var headed: (id: UUID, near: Date?, cloud: Date?)?
    /// The code just scanned, until the Mac's first page. `hellos`: how often it was said on the Wi-Fi.
    @ObservationIgnored private var joining: (pair: Pair, data: Data, number: Int64, hellos: Int)?
    /// Half seconds left to wait for that page.
    @ObservationIgnored private var patience = 0

    private static let shelf = KeyShelf(service: "Shannon Mac")
    private let store = Store()

    private init() {
        #if DEBUG
        if let demo = Demo.wanted { (pair, list, talks) = demo; reach = .near; grow(); return }
        #endif
        // The keychain outlives an app that's deleted: put back, it starts anew.
        if !UserDefaults.standard.bool(forKey: "isInstalled") { Self.shelf.save([]); UserDefaults.standard.set(true, forKey: "isInstalled") }
        pair = Self.shelf.load()?.first
        guard pair != nil else { return }
        list = store.read("list")
        talks = store.read("talks") ?? [:]
        queue = store.read("orders") ?? OrderQueue()
        sent = store.read("sent") ?? []
    }

    #if DEBUG
    private func grow() {
        guard let chat = Demo.growing else { return }
        // It comes a moment after you open the chat, as from the Mac.
        let all = talks[chat]
        talks[chat] = nil
        Task { try? await Task.sleep(for: .seconds(1.5)); talks[chat] = all }
        Task {
            var had = 0
            while true {
                try? await Task.sleep(for: .milliseconds(500))
                guard earlier > had, var talk = talks[chat] else { continue }
                had = earlier
                var old = Talk(chat: chat)
                for n in 0..<20 { Demo.grow(&old, -1000 * had + n) }
                talk.parts.insert(contentsOf: old.parts, at: 0)
                talks[chat] = talk
            }
        }
        Task { for n in 120..<100_000 { try? await Task.sleep(for: .seconds(4)); if let talk = talks[chat] { var talk = talk; Demo.grow(&talk, n); talks[chat] = talk } } }
    }
    #endif

    // MARK: Connecting

    var phoneName: String { UIDevice.current.name }

    func connect(to code: String) {
        guard let invite = Invite(link: code) else { connectTrouble = "That isn’t Shannon’s code. It’s on your Mac, in Settings, under iPhone."; return }
        guard let (join, new) = try? invite.accept(phone: phoneName) else { connectTrouble = "That code couldn’t be read. Show a new one on your Mac."; return }
        forget()
        connectTrouble = nil
        isConnecting = true
        let number = numbers.next()
        joining = (new, join, number, 0)
        pair = nil
        begin(new)
        patience = Self.patience
        Task {
            // Its first page is the proof that the Mac took this phone. Time spent on iOS's own questions doesn't count.
            while joining?.number == number, patience > 0 {
                try? await Task.sleep(for: .milliseconds(500))
                if isActive { patience -= 1 }
            }
            guard joining?.number == number else { return }
            let isRefused = finder?.isRefused == true
            forget()
            connectTrouble = isRefused
                ? "Shannon isn’t allowed to find your Mac on the Wi-Fi. In your iPhone’s Settings, open Shannon and turn on Local Network, then scan the code again."
                : "Your Mac didn’t answer. Check that both are on the same Wi-Fi, or signed in with the same Apple Account, then scan the code again."
        }
    }
    private static let patience = 80

    private func connected(_ new: Pair) {
        isConnecting = false
        joining = nil
        pair = new
        Self.shelf.save([new])
        UIApplication.shared.registerForRemoteNotifications()
        sayHere()
        if let cloud { Task { try? await cloud.listen(as: .phone); await notify() } }
    }

    /// Takes the Mac off this phone, and tells it.
    func disconnect() {
        if !isGone, let pair {
            let goodbye = queue.add(.leave), line = finder?.line, cloud = cloud
            if let parcel = try? pair.order(goodbye) {
                line?.send(parcel)
                keepAwake { try? await cloud?.send(parcel); try? await cloud?.subscribe([:]) }
            }
        }
        // The line has a moment to take it.
        let old = finder
        finder = nil
        Task { try? await Task.sleep(for: .seconds(1)); old?.stop() }
        forget()
    }

    private func forget() {
        end()
        (isConnecting, joining) = (false, nil)
        Self.shelf.save([])
        store.clear()
        (pair, list, talks, sent, problems, answered) = (nil, nil, [:], [], [:], [])
        (queue, recent, told, newest) = (OrderQueue(), [:], [], Newest())
        (isGone, trouble, started, chat, hereSent, askedAt, headed) = (false, nil, nil, nil, nil, nil, nil)
    }

    // MARK: Being there

    private func wake() {
        guard !Demo.isOn else { return }
        // Back from iOS's question about the Wi-Fi, most often: what was tried before the answer came to nothing.
        if let joining { patience = Self.patience; return begin(joining.pair) }
        guard let pair else { return }
        begin(pair)
        sayHere()
    }

    private func rest() {
        // Not while it connects: iOS asks about the Wi-Fi then, and the app counts as left until you answer.
        guard !Demo.isOn, joining == nil else { return }
        sayHere()
        flush()
        // What's still to send goes before iOS stops the app.
        keepAwake { [self] in await pushOrders(force: true) }
        let old = finder
        finder = nil
        loop?.cancel()
        loop = nil
        Task { try? await Task.sleep(for: .milliseconds(300)); old?.stop() }
        if pair != nil { reach = .looking }
    }

    private func end() {
        finder?.stop()
        loop?.cancel()
        (finder, loop, cloud) = (nil, nil, nil)
    }

    private func begin(_ pair: Pair) {
        end()
        if Self.hasCloud { cloud = CloudRoad(pair: pair.id) }
        let finder = NearFinder(at: Self.fixed, hello: { [weak self] in self?.hello(pair) }, accepts: { (try? pair.open(ChatList.self, $0, from: .mac)) != nil })
        finder.onUp = { [weak self] _ in self?.reach = .near; self?.sayHere() }
        finder.onDown = { [weak self] in if self?.reach == .near { self?.reach = .looking }; self?.headed?.near = nil; self?.askedAt = Date() }
        finder.onParcel = { [weak self] in self?.got($0, pair) }
        finder.start()
        self.finder = finder
        askedAt = Date()
        loop = Task { [weak self] in
            var looked = Date.distantPast, joined = false
            while !Task.isCancelled, let self {
                if let join = joining, !joined, let cloud { joined = (try? await cloud.join(join.data, number: join.number)) != nil }
                sayHereIfDue()
                await pushOrders(force: false)
                // Near, nothing comes by iCloud that isn't here already.
                if finder.line == nil, Date().timeIntervalSince(looked) > 1.8, Date() > waitsUntil { looked = Date(); await look(pair) }
                watchForSilence()
                expire()
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        // The Mac's first page can take a while the first time.
        if let cloud, joining == nil { Task { try? await cloud.listen(as: .phone); await notify() } }
    }

    private func look(_ pair: Pair) async {
        guard let cloud else { return }
        do {
            let parcels = try await cloud.look(mine: [Parcel.here])
            for parcel in parcels.sorted(by: { $0.number < $1.number }) { got(parcel, pair) }
            trouble = nil
        } catch {
            switch error as? CloudRoad.Trouble {
            case .noAccount: trouble = "Sign in to iCloud on this iPhone to reach your Mac when you’re out."
            case .gone: if joining == nil, finder?.line == nil { isGone = true }
            case .wait(let seconds): waitsUntil = Date().addingTimeInterval(min(60, seconds))
            default: waitsUntil = Date().addingTimeInterval(3) // no internet, most often
            }
        }
    }

    /// iCloud woke the app: the list is there before you open it.
    func woke() async -> Bool {
        guard let pair, !isActive, Self.hasCloud else { return pair != nil }
        let before = list
        if cloud == nil { cloud = CloudRoad(pair: pair.id) }
        await look(pair)
        flush()
        return list != before
    }

    // MARK: What the phone says of itself

    private func hello(_ pair: Pair) -> Parcel? {
        // The Mac takes a code once. If its answer was lost it knows this phone by now, so every other time it's greeted as one it knows.
        if let joining, joining.hellos % 2 == 0 {
            self.joining?.hellos += 1
            return Parcel(pair: pair.id, kind: .join, name: "join", number: joining.number, body: joining.data)
        }
        joining?.hellos += 1
        return here(pair)
    }

    private func here(_ pair: Pair) -> Parcel? {
        let number = numbers.next()
        hereSent = (number, Date())
        if askedAt == nil { askedAt = Date() }
        return try? pair.page(Parcel.here, Here(isOpen: isActive, chat: chat, earlier: earlier, phone: phoneName), from: .phone, number: number)
    }

    private func sayHere() {
        guard let pair, !Demo.isOn, let parcel = here(pair) else { return }
        if let line = finder?.line { line.send(parcel) } else if let cloud { keepAwake { try? await cloud.send(parcel) } }
    }

    private func sayHereIfDue() {
        guard pair != nil, isActive, Date().timeIntervalSince(hereSent?.at ?? .distantPast) > (finder?.line == nil ? 20 : 10) else { return }
        sayHere()
    }

    func askForEarlier() { earlier += 1; sayHere() }

    private func watchForSilence() {
        guard pair != nil else { return }
        // The line can outlive the Mac's attention: it fell asleep, or went out of reach. A photo on its way takes longer.
        if let line = finder?.line {
            if let askedAt, Date().timeIntervalSince(askedAt) > (line.isBusy ? 40 : 9) { line.end() }
            return
        }
        if let askedAt, Date().timeIntervalSince(askedAt) > (cloud == nil ? 14 : 24) { reach = .silent }
    }

    // MARK: What the Mac says

    private func got(_ parcel: Parcel, _ pair: Pair) {
        guard parcel.kind == .page else { return }
        switch parcel.name {
        case Parcel.list:
            guard let new = try? pair.open(ChatList.self, parcel, from: .mac) else { return }
            if isConnecting { connected(pair) }
            guard newest.takes(parcel.name, parcel.number) else { return }
            if list != new { list = new }
            isGone = false
            // It has read what this phone said last, or nearly: it's awake.
            if finder?.line != nil { reach = .near; askedAt = nil }
            else if let hereSent, new.read >= hereSent.number || (new.read > 0 && Date().timeIntervalSince1970 * 1000 - Double(new.read) < 45_000) { reach = .far; askedAt = nil }
            heard(new.outcomes)
        case Parcel.talk:
            guard newest.takes(parcel.name, parcel.number), let new = try? pair.open(Talk.self, parcel, from: .mac) else { return }
            talks[new.chat] = new
            settle(new)
            if let open = new.question?.id { answered = answered.filter { $0 == open } } else { answered = [] }
        default: break
        }
        flushSoon()
    }

    private func heard(_ outcomes: [Outcome]) {
        for (order, outcome) in queue.heard(outcomes) {
            recent[order.id] = order // given before the app was last closed
            if let i = sent.firstIndex(where: { $0.id == order.id }) { sent[i].isHeard = true }
            if case .start = order.what { sent.removeAll { $0.id == order.id }; if let chat = outcome.chat { started = chat } }
        }
        // Some only turn out later not to have worked.
        for outcome in outcomes {
            guard let problem = outcome.problem, let order = recent[outcome.id], told.insert(outcome.id).inserted else { continue }
            failed(order, problem)
        }
        save(orders: true)
    }

    /// It says so, and your words stay, to send again.
    private func failed(_ order: Order, _ problem: String) {
        problems[order.chat] = problem
        switch order.what {
        case .say(let chat, let text, let photos): lost(order, chat, text, photos.count)
        case .start(_, _, _, let text, let photos): lost(order, nil, text, photos.count)
        case .pick(_, let question, _, _), .answer(_, let question, _): answered.remove(question)
        case .stop, .run, .sendAgain, .leave: break
        }
    }

    private func lost(_ order: Order, _ chat: UUID?, _ text: String, _ photos: Int) {
        sent.removeAll { $0.id == order.id }
        sent.append(Sent(id: order.id, chat: chat, text: text, photos: photos, at: order.at, isHeard: true, again: order.what))
    }

    func remove(_ message: Sent) {
        sent.removeAll { $0.id == message.id }
        save(orders: true)
    }

    func sendAgain(_ message: Sent) {
        guard let what = message.again else { return }
        sent.removeAll { $0.id == message.id }
        give(what)
    }

    /// The Mac was away too long for these.
    private func expire() {
        let old = queue.expire()
        guard !old.isEmpty else { return }
        for order in old {
            let what = switch order.what {
            case .say, .start, .sendAgain: "your message wasn’t sent"
            case .pick, .answer: "your answer wasn’t given"
            case .stop: "it wasn’t stopped"
            case .run: "the command didn’t run"
            case .leave: ""
            }
            if case .leave = order.what { continue }
            failed(order, "Your Mac didn’t answer, so \(what).")
        }
        save(orders: true)
    }

    /// Your messages the chat shows by now.
    private func settle(_ talk: Talk) {
        let shown = talk.parts.suffix(40).compactMap { part -> (String, Date?)? in if case .you(let text, _, let at) = part.kind { (text, at) } else { nil } }
        sent.removeAll { message in
            guard message.chat == talk.chat, message.isHeard, message.again == nil else { return false }
            if talk.unsent.contains(where: { $0.hasPrefix(message.text) }) || talk.waiting.contains(where: { $0.hasPrefix(message.text) }) { return true }
            let key = String(message.text.prefix(200))
            // Both clocks are Apple's, a moment apart at most.
            if shown.contains(where: { text, at in (at.map { $0 > message.at.addingTimeInterval(-10) } ?? true) && (key.isEmpty ? true : text.contains(key)) }) { return true }
            return talk.state != .working && Date().timeIntervalSince(message.at) > 600
        }
    }

    // MARK: Orders

    func give(_ what: Order.What) {
        let order = queue.add(what)
        recent[order.id] = order
        switch what {
        case .say(let chat, let text, let photos):
            problems[chat] = nil
            sent.append(Sent(id: order.id, chat: chat, text: text, photos: photos.count, at: order.at))
        case .start(_, _, _, let text, let photos):
            problems[nil] = nil
            sent.append(Sent(id: order.id, chat: nil, text: text, photos: photos.count, at: order.at))
        case .pick(let chat, let question, _, _), .answer(let chat, let question, _): problems[chat] = nil; answered.insert(question)
        case .run(let chat, _), .stop(let chat), .sendAgain(let chat, _): problems[chat] = nil
        case .leave: break
        }
        save(orders: true)
        if let line = finder?.line, queue.first?.id == order.id, let pair, let parcel = try? pair.order(order) { headed = (order.id, Date(), nil); line.send(parcel) }
    }

    /// Not sent yet: taken back.
    func takeBack(_ id: UUID) {
        guard headed?.id != id else { return }
        queue.remove(id)
        sent.removeAll { $0.id == id }
        save(orders: true)
    }

    func dismissProblem(_ chat: UUID?) { problems[chat] = nil }
    func openedStarted() { started = nil }

    /// The first one waiting goes by the Wi-Fi, and through iCloud when that's not there or doesn't answer. Twice is
    /// fine: the Mac does each once.
    private func pushOrders(force: Bool) async {
        guard let pair, let order = queue.first, let parcel = try? pair.order(order) else { headed = nil; return }
        if headed?.id != order.id { headed = (order.id, nil, nil) }
        let now = Date()
        if let line = finder?.line, now.timeIntervalSince(headed?.near ?? .distantPast) > 5 { headed?.near = now; line.send(parcel) }
        let slow = finder?.line == nil || now.timeIntervalSince(order.at) > 4 || force
        guard slow, let cloud, headed?.cloud == nil || now.timeIntervalSince(headed?.cloud ?? now) > 60, now > waitsUntil else { return }
        headed?.cloud = now
        do { try await cloud.send(parcel) } catch {
            if headed?.id == order.id { headed?.cloud = nil }
            if case .wait(let seconds) = error as? CloudRoad.Trouble { waitsUntil = now.addingTimeInterval(min(60, seconds)) } else { waitsUntil = now.addingTimeInterval(2) }
        }
    }

    // MARK: Notifications

    @ObservationIgnored @AppStorage("tellsNeedsYou") var tellsNeedsYou = true
    @ObservationIgnored @AppStorage("tellsDone") var tellsDone = true

    /// iCloud sends them, so they come with the app closed. They say no more than this: iCloud can't be told a secret.
    func notify() async {
        guard let cloud, pair != nil else { return }
        let allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
        var words: [CloudRoad.News: String] = [:]
        if allowed, tellsNeedsYou { words[.needsYou] = "A chat needs you" }
        if allowed, tellsDone { words[.done] = "A chat is done" }
        try? await cloud.subscribe(words)
    }

    func askToNotify() async -> Bool {
        let yes = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        await notify()
        return yes
    }

    // MARK: Keeping

    @ObservationIgnored private var flushing: Task<Void, Never>?
    private func flushSoon() {
        guard flushing == nil else { return }
        flushing = Task { try? await Task.sleep(for: .seconds(3)); flushing = nil; flush() }
    }

    private func flush() {
        guard pair != nil else { return }
        store.write("list", list)
        // The chats you'd look at first, not all there ever were.
        let known = Set(list?.chats.map(\.id) ?? [])
        store.write("talks", talks.filter { known.contains($0.key) })
        save(orders: true)
    }

    private func save(orders: Bool) {
        guard !Demo.isOn else { return }
        store.write("orders", queue)
        store.write("sent", sent)
    }

    /// iOS gives an app that's left a few seconds to finish.
    private func keepAwake(_ work: @escaping @MainActor () async -> Void) {
        let application = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = application.beginBackgroundTask { application.endBackgroundTask(id) }
        Task { await work(); application.endBackgroundTask(id) }
    }

    /// In the simulator iCloud is there only when someone signed it in.
    private static let hasCloud: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["SHANNON_NO_CLOUD"] == nil
        #else
        true
        #endif
    }()

    private static var fixed: NWEndpoint? {
        #if DEBUG
        guard let port = ProcessInfo.processInfo.environment["SHANNON_PHONE_PORT"].flatMap(NWEndpoint.Port.init) else { return nil }
        return .hostPort(host: "127.0.0.1", port: port)
        #else
        nil
        #endif
    }
}

/// What the Mac last showed, for when the app opens. In the app's own folder, locked with the phone's passcode.
struct Store {
    private let folder = URL.applicationSupportDirectory.appending(path: "Mac", directoryHint: .isDirectory)

    func read<T: Decodable>(_ name: String) -> T? {
        (try? Data(contentsOf: folder.appending(path: name + ".json"))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    func write(_ name: String, _ value: some Encodable) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        try? JSONEncoder().encode(value).write(to: folder.appending(path: name + ".json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func clear() { try? FileManager.default.removeItem(at: folder) }
}
