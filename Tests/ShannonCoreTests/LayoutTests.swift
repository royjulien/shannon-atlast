import Foundation
import Testing
@testable import ShannonCore

@Suite("A window's chats and groups") struct WindowTests {
    /// What's moved, where to, and the window before and after.
    @Test("a chat or a group goes where it's put", arguments: [
        ("a G(b c) d", "a", "after b", "G(b a c) d"), // between two of a group: in it
        ("a G(b c) d", "c", "before d", "a G(b) c d"), // beside one that's in none: out of it
        ("a G(b c) d", "d", "in G", "a G(b c d)"),
        ("G(a b) H(c) d", "d", "before H", "G(a b) d H(c)"), // between two groups: in neither
        ("G(a b) H(c) d", "d", "after G", "G(a b) d H(c)"),
        ("a G(b)", "b", "before a", "b a"), // a group's last one gone, so is the group
        ("a G(b)", "b", "in G", "a G(b)"),
        ("a G(b c)", "b", "before b", "a G(b c)"),
        ("a G(b c)", "a", "end", "G(b c) a"),
        ("a b G(c d) e", "G", "before a", "G(c d) a b e"),
        ("H(a b c) G(d)", "G", "after a", "G(d) H(a b c)"), // never inside another group
        ("H(a b c) G(d)", "H", "after d", "G(d) H(a b c)"),
        ("G(a b) c", "G", "end", "c G(a b)"),
        ("a G(b c) d", "G", "after b", "a G(b c) d"),
    ])
    func moves(before: String, what: String, spot: String, after: String) {
        let start = Drawing(before)
        var app = AppLayout(windows: [start.window])
        #expect(start.window.drawing == before)
        app.move(start.thing(what), toWindow: start.window.id, at: start.spot(spot))
        #expect(app.windows[0].drawing == after)
        #expect(app.windows[0].faults == [])
    }

    @Test("a new chat comes after the one you're on, with it in its group; or last, in none") func adding() {
        var d = Drawing("a G(b c) d")
        d.window.select(d["b"])
        d.window.add(TerminalTab(autoTitle: "x"))
        #expect(d.window.drawing == "a G(b x c) d" && d.window.front == "x")
        d.window.add(TerminalTab(autoTitle: "y"), besideActive: false, select: false)
        #expect(d.window.drawing == "a G(b x c) d y" && d.window.front == "x")
    }

    @Test("a group made of a chat of another group comes after that one, in a color of its own") func newGroups() throws {
        var d = Drawing("G(a b c) d")
        let created = d.window.createGroup(with: d["b"], name: "H"), made = try #require(created)
        #expect(d.window.drawing == "G(a c) H(b) d" && made.color != .blue)
        let next = d.window.createGroup(with: d["d"], name: "I")
        #expect(next?.color != made.color && next?.color != .blue && d.window.faults == [])
        #expect(d.window.createGroup(with: UUID()) == nil)
    }

    @Test("ungrouped, its chats stay where they are; taken out, one goes right after it") func leavingAGroup() {
        var d = Drawing("G(a b c) d")
        d.window.removeFromGroup(tab: d["a"])
        #expect(d.window.drawing == "G(b c) a d")
        d.window.ungroup(d["G"])
        #expect(d.window.drawing == "b c a d" && d.window.groups.isEmpty)
    }

    @Test("closing the one you're on takes you to the next, or the one before") func closing() {
        var d = Drawing("a b c")
        d.window.select(d["b"])
        let seen = ["b", "c", "a"].map { name in
            d.window.removeTab(d[name])
            return d.window.front
        }
        #expect(seen == ["c", "a", nil] && d.window.isEmpty && d.window.faults == [])
    }

    @Test("a group taken out whole leaves you on a chat that's left") func takingAGroupOut() {
        var d = Drawing("a G(b c) d")
        d.window.select(d["b"])
        #expect(d.window.takeOut(group: d["G"])?.tabs.map(\.displayTitle) == ["b", "c"])
        #expect(d.window.drawing == "a d" && d.window.activeTab != nil)
    }

    @Test("folding a group moves you out of it, and going to a chat in it unfolds it") func folding() {
        var d = Drawing("a G(b c) d")
        d.window.select(d["b"])
        d.window.toggleCollapsed(d["G"])
        #expect(d.window.drawing == "a G-(b c) d" && d.window.front == "d")
        let drawn = d.window.items.map { item in
            switch item {
            case .header(let group, let count): "\(group.name) \(count)"
            case .tab(let tab): tab.displayTitle
            }
        }
        #expect(drawn == ["a", "G 2", "d"])
        d.window.select(d["c"])
        #expect(d.window.drawing == "a G(b c) d" && d.window.front == "c")
    }

    @Test("⌘ and a digit count what shows, and 9 is the last") func digits() {
        var d = Drawing("a G-(b c) d e")
        let gone = [2, 9, 1, 7].map { digit in
            d.window.select(digit: digit)
            return d.window.front
        }
        #expect(gone == ["d", "e", "a", "a"]) // there's no seventh
    }

    @Test("a name of yours, and none to have the automatic one back") func naming() {
        var d = Drawing("a")
        for (typed, shown) in [("  api logs ", "api logs"), ("   ", "a"), ("x", "x"), (nil, "a")] {
            d.window.rename(tab: d["a"], to: typed)
            #expect(d.window.front == shown)
        }
        #expect(d.window.tabs[0].customTitle == nil)
    }

    @Test("what a chat says of itself can't put it in a group") func updating() {
        var d = Drawing("a G(b)")
        let group = d["G"]
        d.window.updateTab(d["a"]) { $0.groupID = group; $0.projectID = UUID(); $0.autoTitle = "z" }
        #expect(d.window.drawing == "z G(b)" && d.window.tabs[0].projectID == nil)
    }

    /// The steps by which a chat is moved with the keys, and whether each could be made.
    @Test("with the keys, a chat moves among those it's with", arguments: [
        ("a G(b c d) e", "c", [-1], [true], "a G(c b d) e"),
        ("a G(b c d) e", "c", [-1, 1, 1], [true, true, true], "a G(b d c) e"),
        ("a G(b c) d", "b", [-1], [false], "a G(b c) d"),
        ("a G(b c) d", "c", [1], [false], "a G(b c) d"),
        ("a b G(c) d", "a", [1, 1], [true, false], "b a G(c) d"),
        ("a b G(c) d", "d", [-1, 1], [false, false], "a b G(c) d"),
    ])
    func nudging(before: String, what: String, steps: [Int], could: [Bool], after: String) {
        var d = Drawing(before)
        #expect(steps.map { d.window.nudge(tab: d[what], by: $0) } == could)
        #expect(d.window.drawing == after)
    }

    @Test("a project's tile goes back to the chat you were on there, after a restart too") func lastUsed() throws {
        var d = Drawing("a b c d")
        let work = ["a", "b"], home = ["c", "d"]
        func last(_ names: [String]) -> String? { d.window.lastUsed(of: names.compactMap { d.window.tab(d[$0]) })?.displayTitle }
        func go(_ names: String...) { names.forEach { d.window.select(d[$0]) } }
        #expect(last(home) == "c" && last([]) == nil) // on neither yet: the first
        go("c")
        #expect(last(work.reversed()) == "a") // where you were until now
        go("b", "d", "c", "a", "b")
        #expect(last(home) == "c")
        go("d", "a")
        d.window = try JSONDecoder().decode(WindowLayout.self, from: JSONEncoder().encode(d.window))
        #expect(last(home) == "d" && last(work) == "a")
        d.window.removeTab(d["d"])
        #expect(last(["c"]) == "c")
    }
}

@Suite("Windows, and what goes between them") struct WindowsTests {
    @Test("a chat goes to another window, into the group it's dropped in, and you're on it") func chatAcross() {
        let one = Drawing("a b"), two = Drawing("G(x y)")
        var app = AppLayout(windows: [one.window, two.window])
        let emptied = app.move(one.thing("a"), toWindow: two.window.id, at: two.spot("after x"))
        #expect(emptied == nil && app.windows.map(\.drawing) == ["b", "G(x a y)"] && app.windows[1].front == "a")
        // Its last one: that window has nothing left to show.
        #expect(app.move(one.thing("b"), toWindow: two.window.id, at: .atEnd) == one.window.id)
    }

    @Test("a group goes whole, and stays the group it was") func groupAcross() {
        let one = Drawing("a G(b c)"), two = Drawing("x")
        var app = AppLayout(windows: [one.window, two.window])
        app.move(one.thing("G"), toWindow: two.window.id, at: two.spot("before x"))
        #expect(app.windows.map(\.drawing) == ["a", "G(b c) x"])
        #expect(app.window(with: one.thing("G"))?.id == two.window.id)
    }

    @Test("out in a window of its own; not a window's only chat") func detaching() throws {
        let d = Drawing("a G(b c) d")
        var app = AppLayout(windows: [d.window])
        for (name, left, out) in [("a", "G(b c) d", "a"), ("G", "d", "G(b c)")] {
            let detached = app.detach(d.thing(name)), new = try #require(detached)
            #expect(new.emptied == nil && app.windows[0].drawing == left && app.window(new.window)?.drawing == out)
        }
        #expect(app.windows.count == 3 && app.detach(d.thing("d")) == nil)
    }

    @Test("closed windows open again, the last one first, and only so many are kept") func reopening() {
        let (one, two) = (Drawing("a b").window, Drawing("c").window)
        var app = AppLayout(windows: [one, two])
        [one, two].forEach { app.removeWindow($0.id, keep: true) }
        #expect(app.windows.isEmpty)
        #expect((1...3).map { _ in app.reopenClosedWindow() } == [two.id, one.id, nil])
        #expect(app.windows == [two, one])
        app.removeWindow(one.id)
        #expect(app.closedWindows.isEmpty)
        for _ in 0...AppLayout.closedWindowsKept + 2 {
            let window = Drawing("a").window
            app.windows.append(window)
            app.removeWindow(window.id, keep: true)
        }
        #expect(app.closedWindows.count == AppLayout.closedWindowsKept)
    }
}

@Suite("Projects in the layout") struct ProjectLayoutTests {
    @Test("a project goes before or after the one it's dropped on") func order() {
        var app = AppLayout()
        app.projects = "abcd".map { Project(name: String($0), folder: "/\($0)") }
        let ids = Dictionary(uniqueKeysWithValues: app.projects!.map { ($0.name, $0.id) })
        for (moved, other, after, order) in [("a", "c", true, "bcad"), ("d", "b", false, "dbca"), ("b", "b", true, "dbca"), ("c", "a", true, "dbac")] {
            app.moveProject(ids[moved]!, nextTo: ids[other]!, after: after)
            #expect(app.projects!.map(\.name).joined() == order)
        }
    }

    @Test("chats join the project they're put in, a group with all of its own") func joining() {
        let shop = UUID(), garden = UUID()
        var d = Drawing("a b")
        let first = d["a"]
        d.window.assignProjects { $0.id == first ? shop : garden }
        d.window.select(first)
        let new = d.window.add(TerminalTab(autoTitle: "x"))
        #expect(new.projectID == shop) // beside one of its chats
        d.window.move(tab: new.id, to: .inProject(garden))
        #expect(d.window.drawing == "a b x" && d.window.tabs.map(\.projectID) == [shop, garden, garden])
        let group = d.window.createGroup(with: new.id, name: "G")!
        d.window.moveGroup(group.id, to: .inProject(shop))
        #expect(d.window.project(ofGroup: group.id) == shop && d.window.tabs(inProject: shop).count == 2)
        #expect(d.window.items(inProject: shop).count == 3) // a, the group's name, x
        d.window.removeProject(shop)
        #expect(d.window.tabs(inProject: nil).count == 2 && d.window.faults == [])
    }

    @Test("a group goes to the project most of its chats are in") func majority() {
        let shop = UUID(), garden = UUID()
        var d = Drawing("G(a b c)")
        let odd = d["a"]
        d.window.assignProjects { $0.id == odd ? garden : shop }
        #expect(d.window.tabs.allSatisfy { $0.projectID == shop })
    }
}

@Suite("The layout's file") struct LayoutFileTests {
    private let store = LayoutStore(url: .temporaryDirectory.appending(path: UUID().uuidString).appending(path: "layout.json"))
    private func again<T: Codable>(_ value: T) throws -> T { try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value)) }

    @Test("what's written is read back as it was") func wholeWindow() throws {
        var d = Drawing("a G-(b c) d")
        d.window.rename(tab: d["a"], to: "mine")
        d.window.frame = WindowFrame(x: 1, y: 2, width: 800, height: 600)
        d.window.browserProfile = "me"
        d.window.browserTabs = "me~1a2b3c4d" // a set of web tabs of its own
        d.window.view = "web"
        #expect(try again(AppLayout(windows: [d.window])).windows == [d.window])
        // One with web tabs alone, pulled out of another.
        var pages = WindowLayout()
        pages.browserTabs = "me~5e6f"
        #expect(try again(pages) == pages)
    }

    @Test("files from before some of it was there still open") func olderFiles() throws {
        func read(_ json: String) throws -> AppLayout { try JSONDecoder().decode(AppLayout.self, from: Data(json.utf8)) }
        #expect(try read(#"{"version":1,"windows":[]}"#).closedWindows.isEmpty)
        let window = UUID(), chat = UUID()
        let old = try read(#"{"version":1,"windows":[{"id":"\#(window)","groups":[],"browserProfile":"me","tabs":[{"id":"\#(chat)","autoTitle":"zsh"}]}]}"#)
        #expect(old.projects == nil && old.windows[0].tabs[0].projectID == nil && old.windows[0].activeTabID == chat)
        #expect(old.windows[0].browserProfile == "me" && old.windows[0].browserTabs == nil)
    }

    @Test("a window without chats is kept; a file that makes no sense is put aside") func files() throws {
        #expect(store.load() == nil)
        let windows = [Drawing("a G(b)").window, WindowLayout()]
        try store.save(AppLayout(windows: windows))
        #expect(store.load()?.windows == windows)
        try Data("nope".utf8).write(to: store.url)
        #expect(store.load() == nil && store.load() == nil)
        #expect(try String(contentsOf: store.unreadable, encoding: .utf8) == "nope")
    }

    @Test("with every window closed they can still be opened again, and the file from before is there") func allClosed() throws {
        let window = Drawing("a").window
        var app = AppLayout(windows: [window])
        try store.save(app)
        app.removeWindow(window.id, keep: true)
        try store.save(app)
        #expect(store.load()?.closedWindows == [window])
        #expect(LayoutStore(url: store.beforeLosingWindows).load()?.windows == [window])
    }
}

/// Anything, in any order, a few thousand times: windows stay sound, and no chat is lost or made up.
@Suite("Random use") struct RandomUseTests {
    /// The same for the same seed, to run a failure again (SplitMix64).
    struct Dice: RandomNumberGenerator {
        var seed: UInt64
        mutating func next() -> UInt64 {
            seed &+= 0x9E37_79B9_7F4A_7C15
            let a = (seed ^ (seed >> 30)) &* 0xBF58_476D_1CE4_E5B9, b = (a ^ (a >> 27)) &* 0x94D0_49BB_1331_11EB
            return b ^ (b >> 31)
        }
    }

    private static let projects = [UUID(), UUID(), nil]

    private func spot(in window: WindowLayout, _ dice: inout Dice) -> DropSpot {
        let side: DropSpot.Side = Bool.random(using: &dice) ? .before : .after
        var spots: [DropSpot] = [.atEnd, .inProject(Self.projects.randomElement(using: &dice)!)]
        if let tab = window.tabs.randomElement(using: &dice) { spots += [.beside(tab.id, side), .beside(tab.id, side)] }
        if let group = window.groups.randomElement(using: &dice) { spots += [.inGroup(group.id), .besideGroup(group.id, side)] }
        return spots.randomElement(using: &dice)!
    }

    @Test(arguments: 1...20) func staysSound(seed: Int) {
        var dice = Dice(seed: UInt64(seed)), chats = 10
        var app = AppLayout(windows: [Drawing("a b c d e").window, Drawing("f g h i j").window])
        for step in 1...400 {
            if app.windows.count < 2 { app.windows.append(Drawing("n").window); chats += 1 }
            let from = app.windows.randomElement(using: &dice)!, to = app.windows.randomElement(using: &dice)!
            let tab = from.tabs.randomElement(using: &dice)!.id, group = from.groups.randomElement(using: &dice)?.id
            let what = Int.random(in: 0...11, using: &dice), digit = Int.random(in: 1...9, using: &dice)
            let near = spot(in: from, &dice), far = spot(in: to, &dice)
            var emptied: UUID?
            app.update(from.id) { window in
                switch what {
                case 0: window.add(); chats += 1
                case 1: if window.tabs.count > 1 { window.removeTab(tab); chats -= 1 }
                case 2: window.move(tab: tab, to: near)
                case 3: window.createGroup(with: tab)
                case 4: window.removeFromGroup(tab: tab)
                case 5: window.select(tab)
                case 6: window.select(digit: digit)
                case 7: group.map { window.toggleCollapsed($0) }
                case 8: group.map { window.ungroup($0) }
                case 9: group.map { window.moveGroup($0, to: near) }
                default: break
                }
            }
            if what == 10 { emptied = app.move(.tab(tab), toWindow: to.id, at: far) }
            if what == 11, let group { emptied = app.move(.group(group), toWindow: to.id, at: far) }
            emptied.map { app.removeWindow($0) }

            let faults = app.windows.flatMap { window in window.faults.map { "\($0): \(window.drawing)" } }
            #expect(faults == [] && app.windows.reduce(0) { $0 + $1.tabs.count } == chats, "seed \(seed), step \(step), did \(what)")
            if !faults.isEmpty { return }
        }
    }
}

@Suite("Terminal titles") struct ShellTitleTests {
    @Test("this Mac's own prompt says nothing, another computer's says which, and the rest is a program's words", arguments: [
        ("alex@Alexs-MacBook-Pro:~", .thisMac), ("me@localhost:/tmp", .thisMac), ("alex@alexs-macbook-pro.lan:~", .thisMac),
        ("root@buildbox: ~/servers", .elsewhere(host: "buildbox", folder: "~/servers")),
        ("deploy@web1.example.com:", .elsewhere(host: "web1", folder: "~")),
        ("vim README.md", .words("vim README.md")), ("mail me@x.com: hi", .words("mail me@x.com: hi")), ("  ", nil),
    ] as [(String, ShellTitle?)])
    func reads(title: String, as expected: ShellTitle?) {
        #expect(ShellTitle(title, thisMac: ["Alexs-MacBook-Pro.local", "Alex’s MacBook Pro"]) == expected)
    }
}

@Suite("Words for a shell") struct ShellWordTests {
    @Test("in quotes only when it needs them") func quoting() {
        #expect(ShellWord.line(["claude", "--add-dir", "/tmp/a b", "it's", ""]) == #"claude --add-dir '/tmp/a b' 'it'\''s' ''"#)
    }

    @Test("or with a backslash before what isn't plain") func escaping() {
        #expect(ShellWord.escaped("/tmp/été/a b (1)$x.txt") == #"/tmp/été/a\ b\ \(1\)\$x.txt"#)
    }

    @Test("a file from the folder you're in, when it's in it") func relative() {
        for (file, folder, shown) in [("/p/shop/src/a.js", "/p/shop", "src/a.js"), ("/p/shop/a.js", "/p/shop/", "a.js"), ("/p/shopping/a.js", "/p/shop", "/p/shopping/a.js"),
                                      ("/p/shop", "/p/shop", "/p/shop"), ("/a", "/", "/a"), ("/a", nil, "/a")] {
            #expect(ShellWord.path(file, from: folder) == shown)
        }
    }
}
