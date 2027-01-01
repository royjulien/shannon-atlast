import SwiftUI

/// Made-up chats: the example on the first screen, and every screen at hand for tests and pictures of the app
/// (`SHANNON_DEMO=asks`, debug builds only).
@MainActor
enum Demo {
    /// What everyone in the example answers.
    static let answer = "This is an example, so nothing runs. With your own Mac connected, the work happens there and the answer shows here."

    static let ids: [String: UUID] = ["asks": id(1), "done": id(2), "working": id(3), "orders": id(4), "receipts": id(5), "tables": id(6), "flights": id(7), "letter": id(8), "choice": id(9), "long": id(10), "run": id(11), "day": id(12), "prices": id(13), "shipping": id(14)]
    private static func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-0000000000" + String(format: "%02d", n))! }
    private static let shop = id(21), cafe = id(22), home = id(23)
    private static let pictures: [String: String] = ["example-gift": "gift", "example-sale": "sale", "example-sheet": "sheet", "example-menu": "menu", "example-doc": "doc", "example-trip": "trip",
                                                     "video-example-snow": "snow", "video-example-cup": "cup", "video-example-tote": "tote"]

    static func picture(_ key: String) -> UIImage? {
        pictures[key].flatMap { Bundle.main.url(forResource: "example-" + $0, withExtension: "jpg") }.flatMap { UIImage(contentsOfFile: $0.path) }
    }

    static func film(_ video: String) -> URL? { video.hasPrefix("example-") ? Bundle.main.url(forResource: video, withExtension: "mp4") : nil }

    static func made() -> (pair: Pair, list: ChatList, talks: [UUID: Talk], places: Places) {
        let pair = try! Reception(mac: "Ana’s MacBook Air").invite.accept(phone: "iPhone").pair
        var list = ChatList()
        list.mac = pair.name
        list.profiles = [.init(id: "work", name: "Work", color: 0x6B4E9B), .init(id: "personal", name: "Personal", color: 0x8C3F63)]
        list.projects = [.init(id: shop, name: "Shop", dark: 0xD9743F, light: 0xD9743F, profiles: ["work"]), .init(id: cafe, name: "Harbor Café", dark: 0x3F86C9, light: 0x3F86C9, profiles: ["work"]),
                         .init(id: home, name: "Home", dark: 0x5E9C62, light: 0x5E9C62, profiles: ["personal"])]
        list.ais = [.init(id: "claude", name: "Claude"), .init(id: "openai", name: "Codex"), .init(id: "grok", name: "Grok"), .init(id: "antigravity", name: "Antigravity")]
        let live = Talk.Question(id: UUID(), title: "Put the winter sale live now?", code: "npm run publish", options: [.init(id: 1, label: "Yes", isMain: true), .init(id: 2, label: "No")], takesWords: true)
        func chat(_ n: String, _ title: String, _ project: UUID?, _ state: ChatState, ai: String = "claude", asks: String? = nil, scheduled: Bool = false) -> ChatList.Chat {
            .init(id: ids[n]!, title: title, ai: ai, profile: project == home ? "personal" : "work", project: project, state: state, asks: asks, scheduled: scheduled)
        }
        list.chats = [
            chat("asks", "Publish the winter sale", shop, .needsYou, asks: live.title),
            chat("done", "A page for gift cards", shop, .done), chat("working", "Compare three suppliers", shop, .working), chat("orders", "Save the shop’s orders", shop, .quiet),
            chat("prices", "Check the prices", shop, .working, ai: "openai"), chat("shipping", "Shipping costs", shop, .quiet, ai: "grok"),
            chat("receipts", "November receipts", cafe, .background, ai: "openai"), chat("tables", "Saturday’s tables", cafe, .quiet),
            chat("flights", "Flights to Lisbon", home, .quiet, ai: "antigravity"), chat("letter", "Letter to the landlord", home, .quiet),
        ]
        list.chats[0].question = live
        for i in list.chats.indices where [ids["prices"], ids["shipping"]].contains(list.chats[i].id) { list.chats[i].helps = ids["working"] }
        let day = Talk.Question(id: UUID(), title: "Which day should the new menu start?", options: [.init(id: 1, label: "Friday"), .init(id: 2, label: "Saturday"), .init(id: 3, label: "Monday")], takesWords: true)
        list.chats.insert(chat("day", "A new menu for the café", cafe, .needsYou, asks: day.title), at: 4)
        list.chats[4].question = day
        var run = chat("run", "Morning orders", shop, .done, scheduled: true)
        run.isUnlisted = true
        list.chats.append(run)

        var places = Places()
        places.person = "Ana"
        places.account = "Claude account"
        let calendar = Calendar.current, now = Date()
        func at(_ hour: Int, _ days: Int = 0) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: days, to: now)!)! }
        places.limits = [.init(ai: "Claude", title: "Weekly limit", percent: 38, resetsAt: at(9, 3))]
        func thing(_ key: String, _ kind: Places.Thing.Kind, _ title: String, _ chat: String, _ open: String) -> Places.Thing {
            .init(id: key, kind: kind, title: title, url: URL(string: "https://claude.ai")!, chat: chat, open: ids[open], from: "Shop, today", picture: "example-" + key)
        }
        places.things = [thing("gift", .page, "Gift cards page", "A page for gift cards", "done"), thing("sale", .design, "Winter sale poster", "Publish the winter sale", "asks"),
                         thing("sheet", .page, "Suppliers side by side", "Compare three suppliers", "working"), thing("menu", .design, "January menu", "Saturday’s tables", "tables"),
                         thing("doc", .doc, "Letter", "Letter to the landlord", "letter"), thing("trip", .page, "Lisbon, four days", "Flights to Lisbon", "flights")]
        places.videos = [.init(id: "example-snow", name: "Winter sale, for Instagram", chat: "Publish the winter sale", open: ids["asks"], from: "Shop, today", seconds: 8),
                         .init(id: "example-cup", name: "Saturdays at Harbor Café", chat: "Saturday’s tables", open: ids["tables"], from: "Harbor Café, yesterday", seconds: 6),
                         .init(id: "example-tote", name: "The new tote bag", chat: "Compare three suppliers", open: ids["working"], from: "Shop, yesterday", seconds: 7)]
        func schedule(_ n: Int, _ name: String, _ prompt: String, _ when: Places.When, _ project: UUID, next: Date?, state: ChatState = .quiet, paused: Bool = false, hidden: Bool = false, runs: [Places.Schedule.Run] = []) -> Places.Schedule {
            .init(id: id(n), name: name, prompt: prompt, words: when.words, when: when, project: project, ai: "claude", next: next, lastRun: runs.first?.at, isPaused: paused, isHidden: hidden, state: state, runs: runs)
        }
        places.schedules = [
            schedule(31, "Morning orders", "Read the orders from yesterday and tell me what sold, what ran out, and who’s still waiting.", .init(.daily, hour: 8, minute: 0, weekday: 2), shop, next: at(8, 1), state: .done,
                     runs: [.init(id: "a", at: min(at(8), now), open: ids["run"], state: .done), .init(id: "b", at: at(8, -1), open: nil, state: .quiet), .init(id: "c", at: at(8, -2), open: nil, state: .quiet)]),
            schedule(32, "Prices of other shops", "Look at the prices of the three shops nearby and tell me what changed.", .init(.daily, hour: 12, minute: 0, weekday: 2), shop, next: at(12, 1), state: .working),
            schedule(33, "Receipts to the accountant", "Put last week’s receipts in one file and send it to the accountant.", .init(.weekly, hour: 9, minute: 0, weekday: 2), cafe,
                     next: calendar.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0, weekday: 2), matchingPolicy: .nextTime)),
            schedule(34, "Photo backup", "Copy this week’s photos to the backup drive.", .init(.weekly, hour: 18, minute: 0, weekday: 1), home, next: nil, paused: true),
            schedule(35, "Stock check", "Tell me when something is about to run out.", .init(.hourly, hour: 0, minute: 0, weekday: 2), shop, next: calendar.nextDate(after: now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime), hidden: true),
        ]
        places.plugins = [.init(id: "shop", name: "Shop tools", what: "Reads orders and changes prices", isOn: true), .init(id: "slides", name: "Slides", what: "Makes presentations", isOn: true),
                          .init(id: "receipts", name: "Receipts", what: "Finds the totals in photos of receipts", isOn: false)]

        func talk(_ n: String, _ state: ChatState, _ parts: [Talk.Kind], _ change: (inout Talk) -> Void = { _ in }) -> Talk {
            var talk = Talk(chat: ids[n]!)
            (talk.state, talk.parts) = (state, parts.enumerated().map { .init(id: "\($0.offset)", $0.element) })
            change(&talk)
            return talk
        }
        func you(_ text: String) -> Talk.Kind { .you(text, pictures: 0, at: nil) }
        func said(_ text: String) -> Talk.Kind { .said(text, commands: []) }
        let command = Talk.Command(code: "npm run dev", command: "npm run dev", asks: false)
        let all = [
            talk("asks", .needsYou, [you("Which things sold least in December?"), said("Wool socks, the blue scarf and the two candle sets. Together they made up **3% of your orders**."),
                                     you("Get the winter sale ready, and ask me before it goes live."),
                                     .work("Changed 3 files, ran 2 commands", steps: [.init("Read the price list"), .init("Changed 12 prices"), .init("Made the banner for the home page")]),
                                     said("It’s ready: 12 products at 20% off until January 15. The new prices are saved but hidden until you say so.")]) { $0.question = live },
            talk("working", .working, [you("What did we pay for the last tote bags?"), said("$4.10 each for 300, in March, from Northfield. Delivery was another $85."),
                                       you("Were there any problems with them?"), said("One. 12 bags came with a torn seam, and Northfield sent new ones a week later."),
                                       you("Compare these three suppliers for tote bags. I need 500 by February."),
                                       .work("Opened 4 pages, read 2 files", steps: [.init("Read last year’s order"), .init("Opened Northfield’s price list"), .init("Opened Benton Mills’ delivery page")]),
                                       said("Two of them can deliver by January 28. The third takes six weeks, so I’m checking if they have a faster way. Then I’ll put price, delivery and returns side by side.")]) { ($0.doing, $0.since) = ("Reading a delivery page", now.addingTimeInterval(-74)) },
            talk("done", .done, [you("Make a page for gift cards, in the style of the shop."), .work("Worked for 4 minutes", steps: [.init("Looked at the shop’s pages"), .init("Made the page"), .init("Tried it at phone size")]),
                                 .said("The page is ready. People pick an amount, write a note and choose the day it’s sent.\n\nTo see it on your Mac:\n\n```bash\nnpm run dev\n```", commands: [command]),
                                 .files([.init(name: "gift-cards.tsx", added: 121, removed: 0), .init(name: "menu.tsx", added: 19, removed: 8), .init(name: "prices.ts", added: 8, removed: 4)]), .end("Took 4 min 10 s")]) { $0.things = [places.things[0]] },
            talk("day", .needsYou, [you("Make a new menu for January. Four soups, and the cakes we have."), said("The menu is ready to print. It has the four soups and six cakes, with the new prices.")]) { $0.question = day },
            talk("prices", .working, [you("Claude: Are these the usual prices for 300 tote bags? $4.10, $3.85 and $4.40 each."), .work("Opened 2 pages", steps: [.init("Opened the first shop’s prices"), .init("Opened the second shop’s prices")])]) { $0.doing = "Reading the third shop’s prices"; $0.since = now },
            talk("shipping", .quiet, [you("Claude: What does it cost to send 300 tote bags from Porto?"), said("About **$180** by road, in 5 days. By air it’s $420, in 2.")]),
            talk("orders", .quiet, [you("Save every order in a file at the end of the day."), said("Done. Each evening at 8 the day’s orders go into **Orders**, one file a month.")]),
            talk("receipts", .background, [you("Add up the receipts of November."), said("They come to **$2,318.40**, over 41 receipts. I’m still reading three photos that came out dark.")]),
            talk("tables", .quiet, [you("Who’s coming on Saturday?"), said("Nine tables, 31 people. The window table is for the Ortega family at 7:30.")]),
            talk("flights", .quiet, [you("Find flights to Lisbon in March, four days, not too early."), said("The best is **Thursday, March 11 at 10:40**, back on Monday at 6:15 in the evening, for $212.")]),
            talk("letter", .quiet, [you("Write to the landlord about the heating."), said("Here’s a short and friendly one. It asks for a visit this week and mentions the two cold days.")]) { $0.things = [places.things[4]] },
            talk("run", .done, [you("Read the orders from yesterday and tell me what sold, what ran out, and who’s still waiting."), said("**17 orders**, $1,204 in all. The blue scarf ran out. Two people are still waiting for their candles.")]),
        ]
        var talks = Dictionary(uniqueKeysWithValues: all.map { ($0.chat, $0) })
        // As the Mac would say them.
        let since: [String: TimeInterval] = ["asks": 40, "day": 26 * 60, "done": 3 * 3600, "working": 74, "prices": 60, "shipping": 20 * 60, "receipts": 5 * 3600, "orders": 2 * 86400, "tables": 2 * 86400, "flights": 3 * 86400, "letter": 4 * 86400]
        for (name, ago) in since {
            guard let i = list.chats.firstIndex(where: { $0.id == ids[name] }), let talk = talks[ids[name]!] else { continue }
            list.chats[i].at = now.addingTimeInterval(-ago)
            list.chats[i].doing = talk.doing
            list.chats[i].said = talk.parts.lazy.reversed().compactMap { if case .said(let text, _) = $0.kind { AnswerWords.plain([text])?.shortened(to: 320) } else { nil } }.first
            list.chats[i].picture = places.things.first { $0.open == ids[name] }?.picture
        }
        #if DEBUG
        if screen == "choice" {
            list.chats.append(chat("choice", "Pick a map for the Lisbon page", home, .needsYou, ai: "openai", asks: "Which map style do you prefer?"))
            talks[ids["choice"]!] = talk("choice", .needsYou, [you("Add a map to the Lisbon page")]) {
                $0.question = .init(id: UUID(), title: "Which map style do you prefer?", options: [.init(id: 1, label: "Drawn", detail: "Soft colors, only the streets you name"), .init(id: 2, label: "Satellite", detail: "Real photos from above"), .init(id: 3, label: "Plain", detail: "Gray, so your photos stand out")], takesWords: true)
            }
        }
        if screen == "long" {
            list.chats.append(chat("long", "Notes on the new camera", home, .working, ai: "openai"))
            var long = Talk(chat: ids["long"]!); long.hasEarlier = true; for n in 0..<120 { grow(&long, n) }; talks[long.chat] = long
        }
        #endif
        return (pair, list, talks, places)
    }

    #if DEBUG
    private static let screen = ProcessInfo.processInfo.environment["SHANNON_DEMO"]
    static var isWanted: Bool { screen != nil }

    /// To the screen named: a place, a chat, or what opens over them.
    static func go(_ way: Way, _ link: MacLink) {
        guard link.isDemo, let screen else { return }
        if let place = Place(rawValue: screen), Place.bar.contains(place) { way.place = place }
        if let chat = ids[screen] { way.path = [chat] }
        switch screen {
        case "new": way.sheet = .new(project: nil)
        case "account": way.sheet = .account
        case "routine": way.sheet = (link.places?.schedules.first?.id).map { .schedule($0) }
        case "all": way.showsAll = true
        case "search": way.searches = true
        case "viewer": way.shown = (link.places?.things.first).map { .thing($0) }
        case "film": way.shown = (link.places?.videos.first).map { .video($0) }
        default: break
        }
    }

    /// A long chat, and one more part of it at a time, as an AI that works adds them.
    static func grow(_ talk: inout Talk, _ n: Int) {
        let words = String(repeating: "The camera is lighter than the old one, and the pictures at night are clearer. ", count: 1 + abs(n) * 7 % 11)
        let kind: Talk.Kind = switch abs(n) % 6 {
        case 0: .you("Question \(n). " + words.prefix(160), pictures: n % 4 == 0 ? 1 : 0, at: nil)
        case 1, 4: .work("Ran \(n) commands", steps: [.init("Read notes.md"), .init("Ran the tests")])
        case 5: .end("Took \(n) s")
        default: .said("**Answer \(n).** " + words + "\n\n1. " + words + "\n2. Second\n3. Third\n\n" + (n % 4 == 0 ? "```\nnpm run dev\n```\n\n| Page | Photos |\n|---|---|\n| Kyoto | 12 |\n| Lisbon | 7 |" : words), commands: [])
        }
        talk.parts.append(.init(id: "\(n)", kind))
        (talk.state, talk.doing) = (.working, "Running a command")
        if talk.since == nil { talk.since = Date() }
    }
    static var growing: UUID? { screen == "long" ? ids["long"] : nil }
    #endif
}
