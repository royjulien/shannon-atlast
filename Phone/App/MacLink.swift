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
    /// What the places beside the chats show, as the Mac last said, with what you've changed since.
    private(set) var places: Places?
    /// Made-up chats, for who has no Mac at hand.
    private(set) var isDemo = false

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
    struct Came: Equatable { var state: ChatState, chat: UUID? }
    var cameFor: Came?

    var isActive = false { didSet { if isActive != oldValue { isActive ? wake() : rest() } } }
    /// The chat on screen.
    var chat: UUID? { didSet { if chat != oldValue { earlier = 0; sayHere() } } }
    private var earlier = 0
    /// Where you are beside it: the Mac reads again what's in that place.
    var place = Place.chats { didSet { if place != oldValue { sayHere() } } }
    /// Schedules and plugins you changed, shown so until the Mac's page says so.
    private struct Wish { let id: UUID, what: Order.What; var isHeard = false }
    @ObservationIgnored private var wishes: [Wish] = []
    @ObservationIgnored private var said: Places?
    let pictures = PictureShelf()
    let film = FilmReel()
    let sight = MacSight()
    let signIns = SignInShelf()
    let folds = FoldShelf()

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
        signIns.say = { [weak self] in self?.sayHere() }
        #if DEBUG
        if Demo.isWanted { showExample(); grow(); return }
        #endif
        // The keychain outlives an app that's deleted: put back, it starts anew.
        if !UserDefaults.standard.bool(forKey: "isInstalled") { Self.shelf.save([]); UserDefaults.standard.set(true, forKey: "isInstalled") }
        pair = Self.shelf.load()?.first
        guard pair != nil else { return }
        list = store.read("list")
        said = store.read("places")
        places = said
        talks = store.read("talks") ?? [:]
        queue = store.read("orders") ?? OrderQueue()
        sent = store.read("sent") ?? []
    }

    // MARK: The example

    /// What the Mac would do, played here.
    private func act(_ order: Order) {
        func change(_ chat: UUID, _ state: ChatState, _ change: (inout Talk) -> Void) {
            guard let i = list?.chats.firstIndex(where: { $0.id == chat }) else { return }
            if list?.chats[i].state != state { list?.chats[i].at = Date() }
            list?.chats[i].state = state
            if state != .needsYou { list?.chats[i].question = nil; list?.chats[i].asks = nil }
            var talk = talks[chat] ?? Talk(chat: chat)
            talk.state = state
            (talk.doing, talk.since) = state == .working ? ("Thinking", Date()) : (nil, nil)
            change(&talk)
            talks[chat] = talk
            list?.chats[i].doing = talk.doing
            if case .said(let words, _) = talk.parts.last?.kind { list?.chats[i].said = AnswerWords.plain([words]) }
        }
        func part(_ kind: Talk.Kind) -> Talk.Part { .init(id: UUID().uuidString, kind) }
        func finish(_ chat: UUID, _ words: String) {
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                guard isDemo, talks[chat]?.state == .working else { return }
                change(chat, .done) { $0.parts.append(part(.said(words, commands: []))) }
            }
        }
        func begin(_ project: UUID?, _ ai: String, _ text: String, _ photos: Int) {
            let chat = UUID()
            list?.chats.append(.init(id: chat, title: String((text.isEmpty ? "New chat" : text).prefix(40)), ai: ai, profile: list?.projects.first { $0.id == project }?.profiles.first ?? "work", project: project, state: .working))
            change(chat, .working) { $0.parts.append(part(.you(text, pictures: photos, at: nil))) }
            finish(chat, Demo.answer)
            started = chat
        }
        sent.removeAll { $0.id == order.id }
        switch order.what {
        case .say(let chat, let text, let photos):
            change(chat, .working) { $0.question = nil; $0.parts.append(part(.you(text, pictures: photos.count, at: nil))) }
            finish(chat, Demo.answer)
        case .pick(let chat, _, _, let label), .answer(let chat, _, let label):
            let title = talks[chat]?.question?.title ?? ""
            change(chat, .working) { $0.question = nil; $0.parts.append(part(.asked([.init(question: title, answer: label)]))) }
            finish(chat, label.hasPrefix("No") ? "OK, I’ll leave it as it is." : "Done.")
        case .stop(let chat): change(chat, .quiet) { $0.parts.append(part(.end("You stopped it here."))) }
        case .run(let chat, let command):
            talks[chat]?.runs[command] = .running
            Task { try? await Task.sleep(for: .seconds(2)); talks[chat]?.runs[command] = .worked }
        case .start(let project, _, let ai, let text, let photos): begin(project, ai ?? "claude", text, photos.count)
        case .design(let project, _, let text, let photos): begin(project, "claude", text, photos.count)
        case .schedule(let id, let change):
            // Nothing says so later: what's shown is what is.
            said = places
            wishes = []
            if case .run = change {
                Task {
                    try? await Task.sleep(for: .seconds(3))
                    if let i = said?.schedules.firstIndex(where: { $0.id == id }) { said?.schedules[i].state = .done; said?.schedules[i].lastRun = Date(); showPlaces() }
                }
            }
        case .plugin: said = places; wishes = []
        case .sendAgain, .leave: break
        }
    }

    #if DEBUG
    /// In the example: a chat asks something, or is done.
    func pretend(_ chat: UUID, asks: Bool) {
        guard isDemo, let i = list?.chats.firstIndex(where: { $0.id == chat }) else { return }
        list?.chats[i].at = Date()
        list?.chats[i].state = asks ? .needsYou : .done
        if asks {
            let question = Talk.Question(id: UUID(), title: "Which of the three should I order from?", options: [.init(id: 1, label: "Northfield"), .init(id: 2, label: "Benton Mills")], takesWords: true)
            list?.chats[i].question = question
            list?.chats[i].asks = question.title
        }
    }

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

    /// The example, from the first screen: nothing in it is real, and nothing of it is kept.
    func showExample() {
        let demo = Demo.made()
        (isDemo, pair, list, talks, said, places, reach) = (true, demo.pair, demo.list, demo.talks, demo.places, demo.places, .near)
    }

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
        shareKey()
        UIApplication.shared.registerForRemoteNotifications()
        sayHere()
        if let cloud { Task { try? await cloud.listen(as: .phone); await notify() } }
    }

    /// Takes the Mac off this phone, and tells it.
    func disconnect() {
        if isDemo { return forget() }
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
        let wasDemo = isDemo
        end()
        (isConnecting, joining) = (false, nil)
        if !isDemo { Self.shelf.save([]); store.clear() }
        pictures.clear()
        film.clear()
        sight.close()
        signIns.leave()
        if !isDemo { WebPage.forgetEverything(); PageView.forgetChoices(); folds.clear() }
        (isDemo, places, said, wishes, place) = (false, nil, nil, [], .chats)
        (pair, list, talks, sent, problems, answered) = (nil, nil, [:], [], [:], [])
        (queue, recent, told, newest) = (OrderQueue(), [:], [], Newest())
        (isGone, trouble, started, chat, hereSent, askedAt, headed) = (false, nil, nil, nil, nil, nil, nil)
        if !wasDemo { shareKey(); showOutside(); UNUserNotificationCenter.current().removeAllDeliveredNotifications() }
    }

    // MARK: Being there

    private func wake() {
        guard !isDemo else { return }
        // Back from iOS's question about the Wi-Fi, most often: what was tried before the answer came to nothing.
        if let joining { patience = Self.patience; return begin(joining.pair) }
        guard let pair else { return }
        shareKey()
        begin(pair)
        sayHere()
        showOutside()
    }

    private func rest() {
        // Not while it connects: iOS asks about the Wi-Fi then, and the app counts as left until you answer.
        guard !isDemo, joining == nil else { return }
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
        find(pair)
        askedAt = Date()
        loop = Task { [weak self] in
            var looked = Date.distantPast, joined = false
            while !Task.isCancelled, let self {
                if let join = joining, !joined, let cloud { joined = (try? await cloud.join(join.data, number: join.number)) != nil }
                sayHereIfDue()
                await pushOrders(force: false)
                // Near, nothing comes by iCloud that isn't here already.
                if finder?.line == nil, Date().timeIntervalSince(looked) > 1.8, Date() > waitsUntil { looked = Date(); await look(pair) }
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
            case .gone: if joining == nil, finder?.line == nil, !isGone { isGone = true; WebPage.forgetEverything() }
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
        await IslandKeeper.shared.look(self)
        await clearNews()
        return list != before
    }

    /// Where a page opened from this chat gets its sign-ins; nil when the Mac gives none.
    func signInSource(for chat: UUID?) -> SignInSource? {
        guard let pair, !isDemo, list?.givesSignIns == true else { return nil }
        let guess = list?.chats.first { $0.id == chat }?.profile ?? list?.profiles.first?.id
        // Through iCloud it takes the Mac a look or two. One that isn't there isn't waited for.
        return SignInSource(shelf: signIns, pair: pair.id, chat: chat, guess: guess, patience: reach == .near ? .seconds(4) : reach == .silent ? .seconds(1) : .seconds(14))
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
        var here = Here(isOpen: isActive, chat: chat, earlier: earlier, phone: phoneName)
        here.place = place.rawValue
        here.pictures = pictures.wanted
        if let wanted = film.wanted { (here.film, here.filmHas) = (wanted.video, wanted.has) }
        here.sight = sight.asked
        here.signIns = signIns.wanted
        return try? pair.page(Parcel.here, here, from: .phone, number: number)
    }

    /// Its Mac on the Wi-Fi.
    private func find(_ pair: Pair) {
        let finder = NearFinder(at: Self.fixed, hello: { [weak self] in self?.hello(pair) }, accepts: { (try? pair.open(ChatList.self, $0, from: .mac)) != nil })
        finder.onUp = { [weak self] _ in self?.reach = .near; self?.sayHere() }
        finder.onDown = { [weak self] in if self?.reach == .near { self?.reach = .looking }; self?.headed?.near = nil; self?.askedAt = Date() }
        finder.onParcel = { [weak self] in self?.got($0, pair) }
        finder.start()
        self.finder = finder
    }

    func sayHere() {
        guard let pair, !isDemo, let parcel = here(pair) else { return }
        if let line = finder?.line { line.send(parcel) } else if let cloud { keepAwake { try? await cloud.send(parcel) } }
    }

    private func sayHereIfDue() {
        guard pair != nil, isActive, Date().timeIntervalSince(hereSent?.at ?? .distantPast) > (finder?.line == nil ? 20 : 10) else { return }
        sayHere()
    }

    /// For what has just come into sight, all of it at once.
    func sayHereSoon() {
        guard saying == nil, !isDemo else { return }
        saying = Task { try? await Task.sleep(for: .milliseconds(finder?.line == nil ? 900 : 150)); saying = nil; sayHere() }
    }
    @ObservationIgnored private var saying: Task<Void, Never>?

    /// You'd rather not wait for the next try.
    func tryAgain() {
        guard let pair, !isDemo else { return }
        reach = .looking
        (waitsUntil, headed) = (.distantPast, nil)
        begin(pair)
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
            if list != new { list = new; folds.hear(new); showOutside() }
            isGone = false
            // It has read what this phone said last, or nearly: it's awake.
            if finder?.line != nil { reach = .near; askedAt = nil }
            else if let hereSent, new.read >= hereSent.number || (new.read > 0 && Date().timeIntervalSince1970 * 1000 - Double(new.read) < 45_000) { reach = .far; askedAt = nil }
            heard(new.outcomes)
        case Parcel.places:
            guard newest.takes(parcel.name, parcel.number), let new = try? pair.open(Places.self, parcel, from: .mac) else { return }
            wishes.removeAll(where: \.isHeard)
            said = new
            showPlaces()
        case Parcel.pictures:
            guard let new = try? pair.open(Pictures.self, parcel, from: .mac) else { return }
            if pictures.take(new) { sayHereSoon() }
        case Parcel.film:
            film.take { try? pair.open(Film.self, parcel, from: .mac) }
        case Parcel.sight:
            guard newest.takes(parcel.name, parcel.number), let new = try? pair.open(Sight.State.self, parcel, from: .mac) else { return }
            sight.take(new)
        case Parcel.signIns:
            guard newest.takes(parcel.name, parcel.number), let new = try? pair.open(SignedIn.self, parcel, from: .mac) else { return }
            signIns.take(new)
        case Parcel.view:
            sight.take(parcel.number) { try? pair.open(Sight.View.self, parcel, from: .mac) }
        case Parcel.talk:
            guard newest.takes(parcel.name, parcel.number), let new = try? pair.open(Talk.self, parcel, from: .mac) else { return }
            talks[new.chat] = new
            settle(new)
        default: break
        }
        flushSoon()
    }

    private func heard(_ outcomes: [Outcome]) {
        for (order, outcome) in queue.heard(outcomes) {
            recent[order.id] = order // given before the app was last closed
            if let i = sent.firstIndex(where: { $0.id == order.id }) { sent[i].isHeard = true }
            if let i = wishes.firstIndex(where: { $0.id == order.id }) { wishes[i].isHeard = true }
            if order.what.isNewChat { sent.removeAll { $0.id == order.id }; if let chat = outcome.chat { started = chat } }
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
        problems[order.about] = problem
        switch order.what {
        case .say(let chat, let text, let photos): lost(order, chat, text, photos.count)
        case .start(_, _, _, let text, let photos), .design(_, _, let text, let photos): lost(order, nil, text, photos.count)
        case .schedule, .plugin: wishes.removeAll { $0.id == order.id }; showPlaces()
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
            case .say, .start, .design, .sendAgain: "your message wasn’t sent"
            case .schedule, .plugin: "nothing was changed"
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

    private func showPlaces() {
        var new = said
        for wish in wishes { new?.change(as: wish.what) }
        if places != new { places = new }
    }

    // MARK: Orders

    @discardableResult
    func give(_ what: Order.What) -> UUID {
        let order = queue.add(what)
        recent[order.id] = order
        switch what {
        case .say(let chat, let text, let photos):
            problems[chat] = nil
            sent.append(Sent(id: order.id, chat: chat, text: text, photos: photos.count, at: order.at))
        case .start(_, _, _, let text, let photos), .design(_, _, let text, let photos):
            problems[nil] = nil
            sent.append(Sent(id: order.id, chat: nil, text: text, photos: photos.count, at: order.at))
        case .pick(let chat, let question, _, _), .answer(let chat, let question, _): problems[chat] = nil; answered.insert(question)
        case .run(let chat, _), .stop(let chat), .sendAgain(let chat, _): problems[chat] = nil
        case .schedule, .plugin:
            problems[order.about] = nil
            wishes.append(Wish(id: order.id, what: what))
            showPlaces()
        case .leave: break
        }
        if isDemo { act(order); return order.id }
        save(orders: true)
        if let line = finder?.line, queue.first?.id == order.id, let pair, let parcel = try? pair.order(order) { headed = (order.id, Date(), nil); line.send(parcel) }
        showOutside()
        return order.id
    }

    /// An answer from a notification or the Dynamic Island, with the app closed: it stays awake until the Mac has it, or
    /// says that it doesn't.
    func answerFromOutside(_ what: Order.What) async {
        guard let pair, let chat = Order(number: 0, what).chat else { return }
        if cloud == nil, Self.hasCloud { cloud = CloudRoad(pair: pair.id) }
        let id = give(what), started = Date()
        var isWaiting: Bool { queue.waiting.contains { $0.id == id } }
        answering += 1
        while isWaiting, Date().timeIntervalSince(started) < 20 {
            // At home the Wi-Fi is quicker, and does without iCloud. Opened meanwhile, the app looks by itself.
            if finder == nil, !isActive { find(pair) }
            await pushOrders(force: true)
            if finder?.line == nil { await look(pair) }
            for _ in 0..<5 where isWaiting { try? await Task.sleep(for: .milliseconds(300)) }
        }
        answering -= 1
        if answering == 0, !isActive { finder?.stop(); finder = nil; reach = .looking }
        flush()
        // Else it goes when the Mac is there again: it waits in the queue.
        guard !isActive, let problem = problems[chat] else { return }
        let words = UNMutableNotificationContent()
        (words.title, words.body, words.userInfo) = ("Your answer wasn’t given", problem, ["chat": chat.uuidString])
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.uuidString, content: words, trigger: nil))
    }

    @ObservationIgnored private var answering = 0

    /// What shows outside the app: the Dynamic Island, and the notifications that are over.
    func showOutside() {
        guard outside == nil else { outsideAgain = true; return }
        outside = Task {
            repeat {
                outsideAgain = false
                await IslandKeeper.shared.look(self)
                await clearNews()
                try? await Task.sleep(for: .seconds(1))
            } while outsideAgain
            outside = nil
        }
    }
    @ObservationIgnored private var outside: Task<Void, Never>?
    @ObservationIgnored private var outsideAgain = false

    /// Answered or read somewhere else: its notification has nothing more to say.
    private func clearNews() async {
        guard let list, !isDemo else { return }
        let center = UNUserNotificationCenter.current()
        let over = await center.deliveredNotifications().filter { note in
            guard let chat = (note.request.content.userInfo["chat"] as? String).flatMap(UUID.init), note.date < Date().addingTimeInterval(-20) else { return false }
            let state = list.chats.first { $0.id == chat }.map { self.state(of: $0) }
            return state != .needsYou && state != .done
        }
        if !over.isEmpty { center.removeDeliveredNotifications(withIdentifiers: over.map(\.request.identifier)) }
    }

    /// For the helper that reads the notifications.
    func shareKey() {
        guard !isDemo else { return }
        let key = pair.map { NewsKey(pair: $0, hides: Lock.shared.isOn) }
        if NewsKey.load() != key { NewsKey.keep(key) }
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

    /// iCloud sends them, so they come with the app closed. They say no more than this, since iCloud can't be told a secret; on this
    /// iPhone, `NewsService` puts in what it's about.
    func notify() async {
        guard let cloud, pair != nil else { return }
        let allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
        var words: [CloudRoad.Kind: String] = [:]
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
        guard pair != nil, !isDemo else { return }
        store.write("list", list)
        store.write("places", said)
        // The chats you'd look at first, not all there ever were.
        let known = Set(list?.chats.map(\.id) ?? [])
        store.write("talks", talks.filter { known.contains($0.key) })
        save(orders: true)
    }

    private func save(orders: Bool) {
        guard !isDemo else { return }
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

private extension Places {
    /// As it will be once the Mac has done it.
    mutating func change(as what: Order.What) {
        switch what {
        case .plugin(let id, let isOn): if let i = plugins?.firstIndex(where: { $0.id == id }) { plugins?[i].isOn = isOn }
        case .schedule(let id, let change):
            guard let i = schedules.firstIndex(where: { $0.id == id }) else { return }
            switch change {
            case .run: schedules[i].state = .working
            case .pause: (schedules[i].isPaused, schedules[i].next) = (true, nil)
            case .resume: schedules[i].isPaused = false
            case .hide: schedules[i].isHidden = true
            case .show: schedules[i].isHidden = false
            case .delete: schedules.remove(at: i)
            case .move(let when): (schedules[i].when, schedules[i].words, schedules[i].next) = (when, when.words, nil)
            }
        default: break
        }
    }
}

extension Places.When {
    /// "Weekdays at 8:00 AM", until the Mac says it itself.
    var words: String {
        let time = Calendar.current.date(from: DateComponents(hour: hour, minute: minute))?.formatted(date: .omitted, time: .shortened) ?? ""
        return switch every {
        case .hourly: minute == 0 ? "Every hour" : "Every hour at :" + String(format: "%02d", minute)
        case .daily: "Every day at \(time)"
        case .weekdays: "Weekdays at \(time)"
        case .weekly: "Every \(Calendar.current.standaloneWeekdaySymbols[weekday - 1]) at \(time)"
        }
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
