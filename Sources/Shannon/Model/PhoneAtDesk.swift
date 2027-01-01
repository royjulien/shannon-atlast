import AppKit
import AtlastKit
import PhoneLink
import ShannonCore

/// One phone, as the Mac serves it: what it's shown, by the quickest road there is, and its orders, each done once.
@MainActor
final class PhoneAtDesk {
    let pair: Pair
    var changed: (() -> Void)?
    /// It was disconnected on the phone.
    var left: (() -> Void)?
    private(set) var heardAt: Date?
    /// Why iCloud can't be used, in words.
    private(set) var problem: String?
    var isNear: Bool { line != nil }
    /// Someone looks at it now.
    var isWatched: Bool { here?.isOpen == true && heardAt.map { Date().timeIntervalSince($0) < 45 } == true }

    private unowned let model: AppModel
    private var line: NearLine?
    private let cloud: CloudRoad?
    private var here: Here?
    private var newest = Newest()
    private var numbers = Numbering()
    private var hereNumber: Int64 = 0
    private var book: OrderBook
    /// The last message given to each chat.
    private var saying: [UUID: Task<Void, Never>] = [:]
    private var reading: Task<Void, Never>?
    private var hurry = false

    /// What each road was last given.
    private struct Shown { var list: ChatList?, talk: Talk?, places: Places?, at = Date.distantPast }
    private var nearShown = Shown(), cloudShown = Shown()
    private var sendingToCloud = false
    private var cloudWaits = Date.distantPast

    /// The pictures it was given, and when: it asks again for one it didn't get.
    private var pictured: [String: Date] = [:]
    private var picturing = false
    private var filming: Filming?

    private var feed: (chat: UUID, path: String, feed: ConversationFeed, earlier: Int)?
    private var feeding = false
    /// The question each chat asks, by the id this time it's asked got.
    private var questions: [UUID: Asked] = [:]

    init(_ pair: Pair, model: AppModel, hasCloud: Bool) {
        self.pair = pair
        self.model = model
        cloud = hasCloud ? CloudRoad(pair: pair.id) : nil
        book = UserDefaults.standard.data(forKey: Self.key(pair.id)).flatMap { try? JSONDecoder().decode(OrderBook.self, from: $0) } ?? OrderBook()
        if cloud != nil { read() }
    }

    private static func key(_ id: UUID) -> String { "phoneOrders." + id.uuidString }

    func end() {
        reading?.cancel()
        filming?.work?.cancel()
        sight?.page?.close()
        sight = nil
        (changed, left) = (nil, nil)
        line?.end()
        line = nil
    }

    // MARK: On the same Wi-Fi

    /// Sealed with this phone's key: it's really the one.
    func knows(_ parcel: Parcel) -> Bool { (try? pair.open(Here.self, parcel, from: .phone)) != nil }

    func take(_ new: NearLine, saying parcel: Parcel? = nil) {
        let old = line
        line = new
        nearShown = Shown()
        filming?.sent = nil // it says how much it has
        pictured = [:]
        sight?.toldNear = nil
        sight?.viewNear = 0
        gave = nil
        new.onParcel = { [weak self] in self?.got($0) }
        new.onEnd = { [weak self, weak new] in
            guard let self, line === new else { return }
            line = nil
            changed?()
        }
        old?.end()
        if let parcel { got(parcel) }
        // Its first page says it's in, even before it asks for anything.
        if parcel == nil { heardAt = Date(); show(model.chatsForPhone()) }
        changed?()
    }

    // MARK: Through iCloud

    func lookSoon() { hurry = true }

    /// Often while you look at it from afar, and a while after. Else iCloud says when something came, and this is for
    /// when it doesn't.
    private var pause: TimeInterval {
        if hurry { return 0 }
        if isNear { return 60 }
        if isWatched { return 2 }
        let quiet = Date().timeIntervalSince(heardAt ?? madeAt)
        return quiet < 180 ? 3 : quiet < 24 * 3600 ? 10 : 60
    }
    private let madeAt = Date()

    private func read() {
        guard let cloud else { return }
        reading = Task { [weak self] in
            _ = try? await cloud.make()
            var listens = false, last = Date.distantPast
            while !Task.isCancelled {
                guard let self else { return }
                let every = pause
                guard Date().timeIntervalSince(last) >= every, Date() > cloudWaits else { try? await Task.sleep(for: .milliseconds(400)); continue }
                hurry = false
                last = Date()
                do {
                    let parcels = try await cloud.look(mine: Parcel.fromMac)
                    if Task.isCancelled { return }
                    set(problem: nil)
                    // In the order you gave them, whatever order iCloud has them in.
                    for parcel in parcels.sorted(by: { ($0.kind == .order ? 1 : 0, $0.number) < ($1.kind == .order ? 1 : 0, $1.number) }) { got(parcel) }
                    let done = parcels.filter { $0.kind == .order }.compactMap { UUID(uuidString: $0.name) }
                    if !done.isEmpty { try? await cloud.clear(orders: done) }
                    if !listens { listens = (try? await cloud.listen(as: .mac)) != nil }
                } catch { trouble(error) }
            }
        }
    }

    private func trouble(_ error: any Error) {
        switch error as? CloudRoad.Trouble {
        case .noAccount: set(problem: "This Mac isn’t signed in to iCloud. Your phone reaches it only on the same Wi-Fi.")
        case .wait(let seconds): cloudWaits = Date().addingTimeInterval(min(120, seconds))
        // Its place went without a word (another Apple Account, say): the phone makes it again when it connects.
        case .gone: set(problem: "Your phone’s place in iCloud isn’t there. Connect the phone again.")
        default: cloudWaits = Date().addingTimeInterval(5) // no internet, most often
        }
    }

    private func set(problem new: String?) {
        guard new != problem else { return }
        problem = new
        changed?()
    }

    /// Its question is on its screen by now.
    func canRead(_ chat: UUID) -> Bool { question(of: chat) != nil }

    /// `chat`: as it is in the list now.
    func tell(_ kind: CloudRoad.Kind, _ chat: ChatList.Chat, in list: ChatList) {
        guard let cloud else { return }
        var chat = chat
        if kind == .needsYou, let asked = question(of: chat.id) { (chat.question, chat.asks) = (Self.short(asked), asked.title) }
        guard let note = page(Parcel.note + UUID().uuidString, News(kind == .done, chat, in: list)) else { return }
        Task { do { try await cloud.tell(kind, note) } catch { DebugLog.write("phone: iCloud didn't take the news: \(error)") } }
    }

    // MARK: What it says

    private func got(_ parcel: Parcel) {
        switch parcel.kind {
        case .page:
            guard parcel.name == Parcel.here, let said = try? pair.open(Here.self, parcel, from: .phone), newest.takes(parcel.name, parcel.number) else { return }
            // One that lay in iCloud since yesterday isn't someone looking now.
            let isFresh = abs(Date().timeIntervalSince(said.at)) < 120
            here = isFresh ? said : nil
            hereNumber = parcel.number
            if isFresh { heardAt = Date() }
            if said.film != filming?.id { filming?.work?.cancel(); filming = nil }
            if filming?.sent == nil { filming?.sent = said.filmHas ?? 0 }
            lookOut()
            giveSignIns()
            changed?()
        case .order:
            do {
                let order = try pair.order(parcel)
                heardAt = Date()
                take(order)
            } catch Pair.Trouble.tooNew {
                guard let id = UUID(uuidString: parcel.name) else { return }
                book.refuse(id, number: Int(parcel.number), "Shannon on your Mac is too old for this. Update it, then try again.")
                keepBook()
                (nearShown.list, cloudShown.list) = (nil, nil)
            } catch {}
        case .join: break
        }
    }

    private func take(_ order: Order) {
        switch book.verdict(order) {
        case .known: break
        case .tooOld: take(order, Outcome(id: order.id, chat: order.chat, problem: "Your Mac got this too late, so it wasn’t done."))
        case .new:
            // Written down first: if Shannon stops halfway, it isn't done twice.
            take(order, Outcome(id: order.id, chat: order.chat))
            DebugLog.write("phone order \(order.number) \(Self.name(order.what))")
            // A chat's messages go in the order you sent them, also when its AI is still starting.
            let before: Task<Void, Never>? = if case .say(let chat, _, _) = order.what { saying[chat] } else { nil }
            let task = Task { [weak self] in
                await before?.value
                guard let self, let outcome = await self.carryOut(order) else { return }
                self.note(outcome)
            }
            if case .say(let chat, _, _) = order.what { saying[chat] = task }
        }
        // Said again when it asks again: it hadn't heard.
        nearShown.list = nil
        cloudShown.list = nil
    }

    private static func name(_ what: Order.What) -> String { String(describing: what).prefix { $0 != "(" }.description }

    private func take(_ order: Order, _ outcome: Outcome) { book.take(order, outcome); keepBook() }
    private func note(_ outcome: Outcome) { book.note(outcome); keepBook() }

    private func keepBook() {
        UserDefaults.standard.set(try? JSONEncoder().encode(book), forKey: Self.key(pair.id))
    }

    /// What there's to say of it afterwards; nil when it simply went.
    private func carryOut(_ order: Order) async -> Outcome? {
        func problem(_ words: String) -> Outcome { Outcome(id: order.id, chat: order.chat, problem: words) }
        if let chat = order.chat, model.layout.location(ofPane: chat) == nil { return problem("That chat was closed on your Mac.") }
        switch order.what {
        case .say(let chat, let text, let photos):
            let files = keep(photos)
            guard await model.readyForPhone(chat) else { return problem("This chat’s AI isn’t running on your Mac.") }
            model.send(text, attaching: files, toPane: chat, focus: false)
        case .pick(let chat, let id, let option, let label):
            guard let asked = questions[chat], asked.id == id, !asked.isAnswered else { return problem(Self.gone) }
            questions[chat]?.answeredAt = Date()
            switch asked.source {
            case .page(let question):
                guard let choice = question.choices.first(where: { $0.id == option && $0.title == label }) else { return problem(Self.gone) }
                question.answer(choice)
            case .terms(let terms):
                guard await model.answerTerms(terms, sharing: option == 1, in: chat) else {
                    questions[chat]?.answeredAt = nil
                    return problem(Self.gone)
                }
            case .stuck(let command): if option == 0 { CommandWatch.shared.stop(command) } else { CommandWatch.shared.keepWaiting(for: command) }
            case .screen(let ask?) where ask.title == AntigravityTrust.asks && option == -1: model.putOff[chat] = ask.title
            case .screen(let ask):
                let label = ask?.title == AntigravityTrust.asks ? ask?.options.first { $0.number == option }?.label : label
                guard let ask, let picked = ask.options.first(where: { $0.number == option && $0.label == label }),
                      await model.pick(picked, from: ask.current, seen: ask, in: chat) else {
                    questions[chat]?.answeredAt = nil
                    return problem(Self.gone)
                }
            }
        case .answer(let chat, let id, let words):
            guard let asked = questions[chat], asked.id == id, !asked.isAnswered else {
                model.giveBack(words, to: chat)
                return problem(Self.gone + " Your words are in the chat’s field on your Mac.")
            }
            questions[chat]?.answeredAt = Date()
            switch asked.source {
            case .page(let question): question.reply(words)
            case .stuck, .terms: break // it takes no words
            case .screen(let ask): if let ask { model.reply(words, to: ask, in: chat) }
            }
        case .stop(let chat): model.interrupt(pane: chat)
        case .run(let chat, let command):
            guard model.agents[chat] != nil else { return problem("This chat’s AI isn’t running.") }
            model.runForClaude(command, from: chat)
        case .sendAgain(let chat, let text): model.retry(text, in: chat)
        case .start(let project, let profile, let ai, let text, let photos):
            switch model.startFromPhone(text, files: keep(photos), ai: ai.flatMap(AIProvider.init(rawValue:)), project: project, profile: profile) {
            case .success(let chat): return Outcome(id: order.id, chat: chat)
            case .failure(let why): return problem(why.message)
            }
        case .design(let project, let profile, let text, let photos):
            switch model.startFromPhone(DesignPage.asked(text), files: keep(photos), ai: .claude, project: project, profile: profile) {
            case .success(let chat): return Outcome(id: order.id, chat: chat)
            case .failure(let why): return problem(why.message)
            }
        case .schedule(let id, let change): if case .failure(let why) = PhonePlaces.shared.change(id, change) { return problem(why.message) }
        case .plugin(let id, let isOn): if let why = await PhonePlaces.shared.turn(id, on: isOn) { return problem(why) }
        case .leave: left?()
        }
        return nil
    }

    private static let gone = "That question isn’t open anymore."

    /// Photos from the phone, where the AI can read them.
    private func keep(_ photos: [Data]) -> [URL] {
        guard !photos.isEmpty else { return [] }
        let folder = model.supportFolder.appending(path: PhoneTalk.photosFolder, directoryHint: .isDirectory), files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        // They were for a message sent long ago.
        for old in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            if let made = try? old.resourceValues(forKeys: [.creationDateKey]).creationDate, Date().timeIntervalSince(made) > 60 * 24 * 3600 { try? files.removeItem(at: old) }
        }
        return photos.prefix(10).compactMap { photo in
            guard NSBitmapImageRep(data: photo) != nil else { return nil }
            let url = folder.appending(path: "Photo \(UUID().uuidString.prefix(8)).jpg")
            return (try? photo.write(to: url)) != nil ? url : nil
        }
    }

    // MARK: What it's shown

    func show(_ chats: ChatList) {
        var list = chats
        list.read = hereNumber
        list.outcomes = book.latest
        for i in list.chats.indices where list.chats[i].state == .needsYou {
            if let asked = question(of: list.chats[i].id) { list.chats[i].question = Self.short(asked) }
        }
        var talk: Talk?
        if isWatched, let chat = here?.chat { talk = self.talk(of: chat, in: list) }
        if let chat = here?.chat, isWatched, list.chats.first(where: { $0.id == chat })?.state == .done { model.markSeen(pane: chat) }

        var places: Places?
        if isWatched, here?.version != nil {
            if let name = here?.place, let place = Place(rawValue: name) { PhonePlaces.shared.look(at: place, model) }
            places = PhonePlaces.shared.places(model)
            givePictures()
        }
        film()
        lookOut()
        giveSignIns()

        if let line, !line.isBehind {
            if list != nearShown.list, let page = page(Parcel.list, list) { line.send(page); nearShown.list = list }
            if let talk, talk != nearShown.talk, let page = page(Parcel.talk, talk) { line.send(page); nearShown.talk = talk }
            if let places, places != nearShown.places, let page = page(Parcel.places, places) { line.send(page); nearShown.places = places }
        }
        toCloud(list, talk, places)
    }

    /// A question the list has room for: all of it, or none.
    private static func short(_ question: Talk.Question) -> Talk.Question? {
        guard !question.onMac, !question.options.isEmpty || question.takesWords, (question.code?.count ?? 0) + (question.more?.count ?? 0) <= 600 else { return nil }
        return question
    }

    private func page(_ name: String, _ value: some Encodable) -> Parcel? { try? pair.page(name, value, from: .mac, number: numbers.next()) }

    /// iCloud gets a page every two seconds at most while you look from afar. While you don't, the list alone, for
    /// when you open the app: when a chat needs you or is done, else now and then.
    private func toCloud(_ list: ChatList, _ talk: Talk?, _ places: Places?) {
        guard let cloud, !sendingToCloud, Date() > cloudWaits else { return }
        let since = Date().timeIntervalSince(cloudShown.at)
        let watched = isWatched && !isNear
        func news(_ list: ChatList?) -> [UUID: ChatState]? { list.map { l in Dictionary(l.chats.filter { $0.isUnlisted != true && ($0.state == .needsYou || $0.state == .done) }.map { ($0.id, $0.state) }) { a, _ in a } } }
        let every: TimeInterval = watched || cloudShown.list == nil ? 1.5 : news(list) != news(cloudShown.list) ? 20 : 600
        guard since >= every else { return }
        var pages: [Parcel] = []
        if list != cloudShown.list, let page = page(Parcel.list, list) { pages.append(page) }
        if watched, let talk, talk != cloudShown.talk, let page = page(Parcel.talk, talk) { pages.append(page) }
        // The first one, for Search; after that only where you see it.
        let wantsPlaces = watched && (cloudShown.places == nil || here?.place.map { $0 != Place.chats.rawValue } == true)
        if wantsPlaces, let places, places != cloudShown.places, let page = page(Parcel.places, places) { pages.append(page) }
        guard !pages.isEmpty else { return }
        sendingToCloud = true
        Task { [weak self] in
            var error: (any Error)?
            do { for page in pages { try await cloud.send(page) } } catch let thrown { error = thrown }
            guard let self else { return }
            sendingToCloud = false
            cloudShown.at = Date()
            if let error { return trouble(error) }
            cloudShown.list = list
            if watched, let talk { cloudShown.talk = talk }
            if wantsPlaces, let places { cloudShown.places = places }
        }
    }

    // MARK: Pictures and videos

    /// Sealed apart from what you do on the Mac: a big one takes a moment.
    private func seal(_ name: String, _ value: some Encodable & Sendable) async -> Parcel? {
        let pair = pair, number = numbers.next()
        return await Task.detached(priority: .userInitiated) { try? pair.page(name, value, from: .mac, number: number) }.value
    }

    private func givePictures() {
        guard !picturing, let asked = here?.pictures, !asked.isEmpty, line?.isBehind != true else { return }
        let now = Date(), wanted = Array(asked.filter { now.timeIntervalSince(pictured[$0] ?? .distantPast) > 15 }.prefix(Pictures.most))
        guard !wanted.isEmpty, line != nil || now > cloudWaits else { return }
        picturing = true
        Task { [weak self, model] in
            let pictures = await PhonePlaces.shared.pictures(wanted, model)
            guard let parcel = await self?.seal(Parcel.pictures, pictures), let self else { self?.picturing = false; return }
            for key in wanted { pictured[key] = Date() }
            if let line { line.send(parcel) } else {
                do { try await cloud?.send(parcel) } catch { wanted.forEach { self.pictured[$0] = nil }; trouble(error) }
                // The next ones are written over these.
                try? await Task.sleep(for: .seconds(3))
            }
            picturing = false
        }
    }

    private struct Filming {
        let id: String
        var work: Task<Void, Never>?
        /// Pieces gone over the Wi-Fi; nil until a new line has said how many it has.
        var sent: Int?
    }
    var wantsFilm: Bool { isWatched && here?.film != nil }
    private var filmInCloud = false

    /// The video you opened on the phone, piece after piece between the pages, or whole through iCloud.
    private func film() {
        guard wantsFilm, let id = here?.film else {
            if filming != nil { filming?.work?.cancel(); filming = nil }
            // It takes room in your iCloud.
            if filmInCloud, !sendingToCloud, let cloud, let empty = page(Parcel.film, Film(video: "")) {
                filmInCloud = false
                Task { try? await cloud.send(empty) }
            }
            return
        }
        guard filming == nil else { return }
        filming = Filming(id: id, sent: here?.filmHas ?? 0)
        filming?.work = Task { [weak self] in
            let ready: Film?, data: Data
            do { data = try await PhonePlaces.shared.film(id).value; ready = nil } catch {
                if Task.isCancelled { return }
                PhonePlaces.shared.forgetFilms() // asked again, it's tried again
                (data, ready) = (Data(), Film(video: id, problem: (error as? PhonePlaces.FilmTrouble ?? .unreadable).words))
            }
            let pieces = ready.map { [$0] } ?? Film.pieces(of: data, id: id)
            var gaveCloud = false
            while !Task.isCancelled, let self, filming?.id == id {
                if let line {
                    if let sent = filming?.sent, sent < pieces.count, !line.isBusy, let parcel = await seal(Parcel.film, pieces[sent]) {
                        guard !Task.isCancelled, filming?.sent == sent, self.line === line else { continue }
                        line.send(parcel)
                        filming?.sent = sent + 1
                    }
                    // One at a time, so what the chats say goes between two.
                    try? await Task.sleep(for: .milliseconds(30))
                    continue
                } else if let cloud, !gaveCloud, Date() > cloudWaits, let parcel = await seal(Parcel.film, ready ?? Film(video: id, piece: 0, pieces: 1, data: data)) {
                    if Task.isCancelled { return }
                    filmInCloud = true
                    do { try await cloud.send(parcel); gaveCloud = true } catch { if !Task.isCancelled { trouble(error) } }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    // MARK: Pages as the Mac sees them

    /// The page you opened on the phone, what it was told of it by each road, and how many of its pictures went.
    private struct Seen {
        let wanted: Sight.Wanted
        var page: AwayPage?
        /// It's a video, which the phone plays itself.
        var film: Places.Video?
        var hand = Sight.Hand()
        var spot: Sight.Spot?
        var toldNear: Sight.State?, toldCloud: Sight.State?
        var viewNear = 0, viewCloud = 0
    }
    private var sight: Seen?
    private var showing = false
    private var viewInCloud = false

    private func lookOut() {
        guard isWatched, let wanted = here?.sight else {
            if sight != nil { sight?.page?.close(); sight = nil }
            // It takes room in your iCloud.
            if viewInCloud, !showing, let cloud, let empty = page(Parcel.view, Sight.View.none) {
                viewInCloud = false
                Task { try? await cloud.send(empty) }
            }
            return
        }
        // Turned on its side, or as on a computer: it's opened again, at that width.
        if sight?.wanted.id != wanted.id || sight?.wanted.width != wanted.width || sight?.wanted.isWide != wanted.isWide {
            let hand = sight?.wanted.id == wanted.id ? sight?.hand : nil
            var again = wanted
            if hand != nil, let now = sight?.page?.state.address, now.hasPrefix("http") { again.address = now }
            sight?.page?.close()
            sight = Seen(wanted: wanted, hand: hand ?? .init())
            Task { [weak self] in
                guard let self else { return }
                let (page, film) = await open(again)
                guard sight?.wanted.id == wanted.id, sight?.wanted.width == wanted.width, sight?.wanted.isWide == wanted.isWide, sight?.page == nil else { return page.close() }
                sight?.page = page; sight?.film = film
            }
        }
        guard let page = sight?.page else { return }
        page.isFar = !isNear
        if let touch = sight?.hand.next(of: wanted.touches, on: page.state.load) {
            sight?.spot = nil
            switch touch.what { case .tap(let x, let y): page.take(.tap(x: x, y: y)); case .back: page.take(.back); case .forward: page.take(.forward); case .reload: page.take(.reload) }
        }
        if let y = page.spot, sight?.spot == nil, let touch = sight?.hand.done, touch > 0 { sight?.spot = .init(touch: touch, y: y) }
        var state = Sight.State(id: wanted.id, load: page.state.load)
        (state.done, state.title, state.address) = (sight?.hand.done ?? 0, page.state.title, page.state.address)
        (state.isLoading, state.canGoBack, state.canGoForward) = (page.state.isLoading, page.state.canGoBack, page.state.canGoForward)
        (state.problem, state.isInField, state.place) = (page.state.problem, page.state.isInField, sight?.spot)
        state.film = sight?.film
        if let line {
            if state != sight?.toldNear, let told = self.page(Parcel.sight, state) { line.send(told); sight?.toldNear = state }
            if !showing, !line.isBusy, let picture = page.picture, page.pictures != sight?.viewNear { show(picture, page.pictures, of: wanted.id) }
        } else if cloud != nil, !showing, Date() > cloudWaits, state != sight?.toldCloud || (page.picture != nil && page.pictures != sight?.viewCloud) {
            show(page.pictures != sight?.viewCloud ? page.picture : nil, page.pictures, of: wanted.id, state)
        }
    }

    private func show(_ picture: AwayPage.Picture?, _ number: Int, of id: UUID, _ state: Sight.State? = nil) {
        showing = true
        let view = picture.map { Sight.View(id: id, load: $0.load, width: $0.width, pieces: $0.pieces.map { .init(height: $0.height, data: $0.data) }) }
        Task { [weak self] in
            var parcel: Parcel?
            if let view { parcel = await self?.seal(Parcel.view, view) }
            guard let self else { return }
            defer { showing = false }
            if let line {
                guard let parcel else { return }
                line.send(parcel)
                if sight?.wanted.id == id { sight?.viewNear = number }
                return
            }
            guard let cloud else { return }
            do {
                if let state, let told = page(Parcel.sight, state) { try await cloud.send(told); if sight?.wanted.id == id { sight?.toldCloud = state } }
                if let parcel { viewInCloud = true; try await cloud.send(parcel); if sight?.wanted.id == id { sight?.viewCloud = number } }
            } catch { trouble(error) }
            // The next ones are written over these.
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Whose sign-ins a page is opened with: its chat's, or, from the Library, the project's it was made in.
    private func profile(for address: String, from chat: UUID?) -> String? {
        if let place = chat.flatMap({ model.layout.location(ofPane: $0) }) {
            return place.tab.browserProfile ?? model.project(ofTab: place.tab)?.browserProfile ?? model.atlast(place.windowID).homeProfileID
        }
        guard let folder = ClaudeLibrary.shared.things.first(where: { $0.url.absoluteString == address })?.folder else { return nil }
        return Project.holding(folder: folder, in: model.projects)?.browserProfile
    }

    // MARK: Signed in on the phone too

    /// The last ones asked for that went, and whether iCloud still holds them.
    private var gave: UUID?
    private var giving = false
    private var signInsInCloud = false

    /// The sign-ins of the site you go to on the phone: that site's alone, once each time they're asked for.
    private func giveSignIns() {
        guard isWatched, PhoneDesk.shared.givesSignIns, let wanted = here?.signIns else {
            // They have arrived, or nobody waits for them.
            if signInsInCloud, !giving, let cloud, Date() > cloudWaits, let empty = page(Parcel.signIns, SignedIn.none) {
                giving = true
                Task { [weak self] in
                    do { try await cloud.send(empty); self?.signInsInCloud = false } catch { self?.trouble(error) }
                    self?.giving = false
                }
            }
            return
        }
        guard gave != wanted.id, !giving, line != nil || Date() > cloudWaits else { return }
        giving = true
        Task { [weak self] in
            guard let self else { return }
            defer { giving = false }
            var new = SignedIn(id: wanted.id, profile: nil, site: "", cookies: [])
            let place = wanted.chat.flatMap { self.model.layout.location(ofPane: $0) }
            // Nothing of a private window goes to the phone.
            if place.map({ self.model.atlast($0.windowID).isPrivate }) != true, let url = URL(string: wanted.address), let host = url.host(), !Sight.isOnMac(wanted.address) {
                let site = SignedIn.site(of: host)
                let its = await AwayPage.signIns(for: url, profile: wanted.profile ?? profile(for: wanted.address, from: wanted.chat)) { SignedIn.goes($0.name, $0.domain, to: site) }
                new = SignedIn(id: wanted.id, profile: its.profile, site: site, cookies: its.cookies.map { SignedIn.Cookie($0) })
                DebugLog.write("phone: \(new.cookies.count) cookies for a site it opened")
            }
            guard let parcel = await seal(Parcel.signIns, new), here?.signIns?.id == wanted.id else { return }
            if let line { line.send(parcel); gave = wanted.id } else if let cloud {
                signInsInCloud = true
                do { try await cloud.send(parcel); gave = wanted.id } catch { trouble(error) }
            }
        }
    }

    private func open(_ wanted: Sight.Wanted) async -> (AwayPage, film: Places.Video?) {
        let size = CGSize(width: wanted.size.width, height: wanted.size.height)
        let place = wanted.chat.flatMap { model.layout.location(ofPane: $0) }
        // Nothing of a private window goes to the phone.
        if let place, model.atlast(place.windowID).isPrivate { return (.none("This page can’t be shown on your phone."), nil) }
        let project = place.flatMap { model.project(ofTab: $0.tab) }
        if let url = URL(string: wanted.address), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            return (await .open(url, profile: profile(for: wanted.address, from: wanted.chat), size: size), nil)
        }
        guard let place, let chat = wanted.chat else { return (.none("The chat this file is from was closed on your Mac."), nil) }
        let agent = model.agents[chat], folders = [agent?.cwd ?? place.tab.pane(chat)?.cwd, project?.folder].compactMap { $0 }
        // As on the Mac: named from where it works by now, else from where it started.
        let from = [agent?.workFolder].compactMap { $0 } + folders, said = agent?.transcriptPath
        // Phones before build 9 send "my%20file" as it was in the link.
        let references = [wanted.address, wanted.address.removingPercentEncoding].compactMap { $0 }
        let found = await Task.detached { () -> (path: String, isNamed: Bool)? in
            guard let (reference, path) = references.lazy.flatMap({ name in from.lazy.compactMap { folder in AppModel.resolveFile(name, in: folder).map { (name, $0.0) } } }).first else { return nil }
            // Outside its folders, only a file the AI told you of.
            return (path, !AwayPage.isIn(folders, path) && said.map { NamedFile.isNamed(reference, inChat: $0) } ?? false)
        }.value
        guard let found else { return (.none("That file isn’t on your Mac anymore."), nil) }
        if NamedFile.isVideo(found.path), found.isNamed || AwayPage.isIn(folders, found.path), let film = PhonePlaces.shared.name(found.path, in: chat, model) {
            // What an older app on the phone says of it.
            return (.none("Update Shannon on your iPhone to play this video here, or watch it on your Mac."), film)
        }
        return (.open(file: found.path, folders: folders, isNamed: found.isNamed, size: size), nil)
    }

    // MARK: The chat it's on

    private func talk(of chat: UUID, in list: ChatList) -> Talk? {
        guard let entry = list.chats.first(where: { $0.id == chat }), let place = model.layout.location(ofPane: chat) else { return nil }
        var talk = Talk(chat: chat)
        let agent = model.agents[chat]
        talk.state = entry.state
        talk.question = question(of: chat)
        talk.unsent = model.unsent[chat] ?? []
        talk.waiting = model.notTaken(chat).filter { !talk.unsent.contains($0) }
        let prefix = AppModel.runKey("", claudePane: chat)
        for (key, run) in model.commandRuns where key.hasPrefix(prefix) {
            talk.runs[String(key.dropFirst(prefix.count))] = switch run.state { case .running, .stillRunning: .running; case .succeeded, .opened: .worked; case .failed: .failed }
        }

        follow(chat, agent?.transcriptPath)
        let works = agent?.status == .busy
        guard let feed, feed.chat == chat, feed.feed.loaded else {
            talk.isLoading = agent?.transcriptPath != nil || agent?.readingBack == true || (agent == nil && model.recovery(chat) != nil)
            if works { talk.doing = "Thinking" }
            _ = place
            return talk
        }
        let last = feed.feed.rows.last?.turn
        let all = PhoneTalk.parts(feed.feed.rows, latest: feed.feed.conversation.turns.last?.id, working: works, asks: talk.question != nil)
        let kept = PhoneTalk.fitting(all)
        talk.parts = kept.parts
        talk.hasEarlier = feed.feed.hasEarlier && !kept.cut
        if works {
            talk.doing = last?.doingNow ?? "Thinking"
            talk.since = last?.startedAt
        } else {
            PhonePlaces.shared.look(at: .library, model)
            let made = PhonePlaces.shared.made(by: chat, model)
            if !made.things.isEmpty { talk.things = made.things }
            if !made.videos.isEmpty { talk.videos = made.videos }
        }
        return talk
    }

    /// Reads the conversation it's on: its end, then what's added, and more of it when it's asked for.
    private func follow(_ chat: UUID, _ path: String?) {
        guard let path else { feed = nil; return }
        if feed?.chat != chat || feed?.path != path { feed = (chat, path, ConversationFeed(path: path), 0) }
        guard !feeding, let now = feed else { return }
        feeding = true
        let wanted = min(here?.earlier ?? 0, 12)
        Task { [weak self] in
            if !now.feed.loaded { await now.feed.open() }
            else if wanted > now.earlier, now.feed.hasEarlier {
                await now.feed.loadEarlier(trim: false)
                if self?.feed?.path == now.path { self?.feed?.earlier = now.earlier + 1 }
            } else { await now.feed.poll(trim: now.earlier == 0) }
            self?.feeding = false
        }
    }

    // MARK: What it's asked

    private struct Asked {
        enum Source { case page(BrowserQuestion), screen(ClaudeAsk?), stuck(CommandWatch.Stuck), terms(AntigravityStart.Terms) }
        let id: UUID
        var source: Source
        var shown: Talk.Question
        /// Its screen can be without it for a moment, while it's drawn again.
        var seenAt = Date()
        var answeredAt: Date?
        /// Until its answer has had time to land: a question that's still there after that wants another one.
        var isAnswered: Bool { answeredAt.map { Date().timeIntervalSince($0) < 4 } == true }

        func isSame(as other: Asked) -> Bool {
            switch (source, other.source) {
            case (.page(let a), .page(let b)): a.id == b.id
            case (.screen(let a?), .screen(let b?)): a.isSame(as: b)
            case (.stuck(let a), .stuck(let b)): a.id == b.id
            case (.terms(let a), .terms(let b)): a.isSame(as: b)
            case (.screen(nil), .screen(nil)): shown.code == other.shown.code
            default: false
            }
        }
    }

    private func question(of chat: UUID) -> Talk.Question? {
        let old = questions[chat]
        guard var now = asked(in: chat) else {
            if let old, Date().timeIntervalSince(old.seenAt) > 1.5 { questions[chat] = nil }
            return nil
        }
        if let old, old.isSame(as: now) {
            if old.isAnswered { questions[chat]?.seenAt = Date(); return nil }
            if old.answeredAt == nil {
                now = Asked(id: old.id, source: now.source, shown: now.shown)
                now.shown.id = old.id
            }
        }
        questions[chat] = now
        return now.shown
    }

    private func asked(in chat: UUID) -> Asked? {
        if let page = AtlastHost.questions.first(where: { $0.chat == chat }) {
            let more = [page.words.rest, page.words.steps.isEmpty ? nil : page.words.steps.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n"), page.detail]
            let shown = Talk.Question(id: page.id, title: page.words.title, more: more.compactMap { $0 }.joined(separator: "\n\n").nilIfEmpty,
                                      options: page.choices.map { .init(id: $0.id, label: $0.title, isMain: $0 == page.yes) }, takesWords: !page.permission)
            return Asked(id: page.id, source: .page(page), shown: shown)
        }
        let id = UUID()
        guard let agent = model.agents[chat] else {
            guard model.claudeAsking.contains(chat) else { return nil }
            return Asked(id: id, source: .screen(nil), shown: .init(id: id, title: "It asks something before the chat starts", onMac: true))
        }
        if agent.status == .idle, let stuck = CommandWatch.shared.stuck[chat] {
            return Asked(id: id, source: .stuck(stuck), shown: .init(id: id, title: CommandWatch.Stuck.question, more: stuck.why,
                                                                      options: [.init(id: 0, label: "Stop it", isMain: true), .init(id: 1, label: "Keep waiting")]))
        }
        guard let session = model.screen(of: chat), let open = session.openDialog(waiting: agent.status == .waiting), !open.isUpdating else { return nil }
        // A panel someone opened on the Mac isn't a question for the phone.
        if open.isPanel, agent.status != .waiting { return nil }
        if let terms = open.terms {
            return Asked(id: id, source: .terms(terms), shown: .init(id: id, title: terms.question, more: terms.about, options: terms.choices.map { .init(id: $0.sharing ? 1 : 0, label: $0.label) }))
        }
        guard let ask = open.ask else {
            let text = open.text.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return Asked(id: id, source: .screen(nil), shown: .init(id: id, title: "\(open.ai.name) is asking something", code: String(text.prefix(4000)), onMac: true))
        }
        if ask.title == AntigravityTrust.asks, let yes = ask.options.first(where: { $0.label.hasPrefix("Yes") }) {
            return Asked(id: id, source: .screen(ask), shown: .init(id: id, title: ask.title, more: ask.note, options: [.init(id: yes.number, label: AntigravityTrust.yesWords), .init(id: -1, label: AntigravityTrust.noWords)]))
        }
        // Several fit: from here you write them.
        if ask.picksSeveral {
            let list = ask.options.filter(\.submits).map { "• " + $0.label }.joined(separator: "\n")
            return Asked(id: id, source: .screen(ask), shown: .init(id: id, title: ask.question, more: [ask.about, "Write all that fit:\n" + list].compactMap { $0 }.joined(separator: "\n\n"), takesWords: true))
        }
        // Everything its box says when it's more than a question: the change it wants to make, a list to tick.
        let box = open.simpleAsk != nil ? nil : open.text.prefix { line in !ask.options.contains { line.contains("\($0.number). \($0.label.prefix(20))") } }.joined(separator: "\n")
        let options = ask.options.filter(\.submits).map { option in
            Talk.Option(id: option.number, label: option.label, detail: ask.details[option.number], isMain: option.number == ask.allow?.number)
        }
        return Asked(id: id, source: .screen(ask), shown: .init(id: id, title: ask.question, more: ask.about,
                                                                 code: (box.map { String($0.prefix(8000)) } ?? ask.subject)?.nilIfEmpty, options: options, takesWords: ask.takesWords))
    }
}

private extension String {
    var nilIfEmpty: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}
