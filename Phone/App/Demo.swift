import Foundation

/// Made-up chats, to look at every screen without a Mac: `SHANNON_DEMO=1` (debug builds only).
@MainActor
enum Demo {
    static let isOn: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["SHANNON_DEMO"] != nil
        #else
        false
        #endif
    }()

    #if DEBUG
    static func shows(_ screen: String) -> Bool { ProcessInfo.processInfo.environment["SHANNON_DEMO"] == screen }
    private static func id(_ n: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-00000000000\(n)")! }
    static var opens: UUID? {
        ["working": id(1), "asks": id(2), "choice": id(3), "done": id(4), "long": id(6)][ProcessInfo.processInfo.environment["SHANNON_DEMO"] ?? ""]
    }

    static var wanted: (Pair, ChatList, [UUID: Talk])? {
        guard isOn, let pair = try? Reception(mac: "Studio Mac").invite.accept(phone: "iPhone").pair else { return nil }
        var list = ChatList()
        list.mac = "Studio Mac"
        list.profiles = [.init(id: "home", name: "Home"), .init(id: "shop", name: "Shop")]
        list.projects = [.init(id: id(7), name: "Storefront", dark: 0xFCAD70, light: 0xFA903E, profiles: ["shop"]), .init(id: id(8), name: "Travel blog", dark: 0x81C995, light: 0x1E8E3E, profiles: ["home"])]
        list.ais = [.init(id: "claude", name: "Claude"), .init(id: "openai", name: "ChatGPT")]
        list.chats = [
            .init(id: id(1), title: "Faster checkout page", ai: "claude", profile: "shop", project: id(7), state: .working),
            .init(id: id(2), title: "Winter sale banner", ai: "claude", profile: "shop", project: id(7), state: .needsYou, asks: "Put the winter sale live?"),
            .init(id: id(3), title: "Pick a map for the Lisbon post", ai: "openai", profile: "home", project: id(8), state: .needsYou, asks: "Which map style do you prefer?"),
            .init(id: id(4), title: "Fix the photo order on the Kyoto page", ai: "claude", profile: "home", project: id(8), state: .done),
            .init(id: id(5), title: "Weekly numbers", ai: "claude", profile: "shop", project: id(7), state: .quiet, scheduled: true),
            .init(id: id(6), title: "Notes on the new camera", ai: "openai", profile: "home", project: nil, state: .background),
        ]
        func talk(_ n: Int, _ change: (inout Talk) -> Void) -> Talk { var talk = Talk(chat: id(n)); change(&talk); return talk }
        let talks = [
            talk(1) {
                $0.state = .working; $0.doing = "Running the tests"; $0.since = Date().addingTimeInterval(-74); $0.hasEarlier = true
                $0.parts = [.init(id: "1", .you("The checkout page takes four seconds to load. Can you find out why and fix it?", pictures: 1, at: nil)),
                            .init(id: "2", .work("Read 6 files, changed 2 files", steps: [.init("Read checkout.tsx"), .init("Ran the build", failed: true), .init("Changed cart.ts")])),
                            .init(id: "3", .files([.init(name: "checkout.tsx", added: 24, removed: 61), .init(name: "cart.ts", added: 8, removed: 3)]))]
            },
            talk(2) {
                $0.state = .needsYou
                $0.parts = [.init(id: "1", .you("Make a banner for the winter sale and put it live", pictures: 0, at: nil)), .init(id: "2", .said("The banner is ready. It shows from January 2 to January 15 on every page, and says **20% off everything warm**.", commands: []))]
                $0.question = .init(id: UUID(), title: "Put the winter sale live?", code: "npm run deploy -- --theme winter-sale", options: [.init(id: 1, label: "Yes", isMain: true), .init(id: 2, label: "Yes, and don’t ask again for npm run deploy"), .init(id: 3, label: "No")], takesWords: true)
            },
            talk(3) {
                $0.state = .needsYou
                $0.parts = [.init(id: "1", .you("Add a map to the Lisbon post", pictures: 0, at: nil))]
                $0.question = .init(id: UUID(), title: "Which map style do you prefer?", options: [.init(id: 1, label: "Drawn", detail: "Soft colors, only the streets you name"), .init(id: 2, label: "Satellite", detail: "Real photos from above"), .init(id: 3, label: "Plain", detail: "Gray, so your photos stand out")], takesWords: true)
            },
            talk(4) {
                $0.state = .done
                $0.runs = ["npm run dev": .worked]
                let command = Talk.Command(code: "npm run dev", command: "npm run dev", asks: false), other = Talk.Command(code: "npm run publish-site", command: "npm run publish-site", asks: false)
                $0.parts = [.init(id: "1", .you("The photos on the Kyoto page are in the wrong order", pictures: 0, at: nil)),
                            .init(id: "2", .said("Fixed. They were sorted by file name, so **photo 10** came before **photo 2**. Now they follow the date in each picture.\n\n- `gallery.ts` reads the date\n- Photos without one go last\n\n| Page | Photos | Moved |\n| --- | --- | --- |\n| Kyoto | 24 | 11 |\n| Osaka | 18 | 0 |\n\nSee it on your Mac:\n\n```bash\nnpm run dev\n```\n\nThen put it online:\n\n```bash\nnpm run publish-site\n```", commands: [command, other])),
                            .init(id: "3", .work("Read 3 files, ran the tests", steps: [.init("Read gallery.ts"), .init("Ran the tests")])), .init(id: "4", .end("Took 2 min 10 s"))]
            },
        ]
        var all = Dictionary(uniqueKeysWithValues: talks.map { ($0.chat, $0) })
        if shows("long") { var long = Talk(chat: id(6)); long.hasEarlier = true; for n in 0..<120 { grow(&long, n) }; all[id(6)] = long }
        return (pair, list, all)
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
    static var growing: UUID? { shows("long") ? opens : nil }
    #endif
}
