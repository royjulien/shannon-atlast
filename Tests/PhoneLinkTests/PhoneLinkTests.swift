import Foundation
import Testing
@testable import PhoneLink

struct SealTests {
    private func pairs() throws -> (mac: Pair, phone: Pair) {
        let host = Reception(mac: "The Mac"), invite = try #require(Invite(link: host.invite.link))
        let (join, phone) = try invite.accept(phone: "A phone")
        return (try #require(host.welcome(join)), phone)
    }

    @Test func aScannedCodeGivesBothTheSameKey() throws {
        let (mac, phone) = try pairs()
        #expect(mac.id == phone.id && mac.name == "A phone" && phone.name == "The Mac")
        let sealed = try mac.page(Parcel.talk, Talk(chat: UUID()), from: .mac, number: 4)
        #expect(try phone.open(Talk.self, sealed, from: .mac).parts.isEmpty)
    }

    @Test func aCodeWithOddNameComesThrough() throws {
        let host = Reception(mac: "Zoë & Co’s Mac + #1?")
        #expect(Invite(link: host.invite.link) == host.invite)
        #expect(Invite(link: "https://example.com") == nil)
        #expect(Invite(link: Invite.scheme + "://connect?v=1&p=\(UUID())&k=AA&s=AA") == nil)
    }

    @Test func onlyWhoSawTheCodeGetsIn() throws {
        let host = Reception(mac: "M"), other = Reception(mac: "M")
        let stranger = Invite(pair: host.invite.pair, mac: "M", publicKey: host.invite.publicKey, secret: other.invite.secret)
        #expect(host.welcome(try stranger.accept(phone: "x").join) == nil)
        let late = try host.invite.accept(phone: "x").join
        #expect(host.welcome(late, now: Date().addingTimeInterval(Invite.lasts + 1)) == nil)
    }

    @Test func aPageCantPassForAnother() throws {
        let (mac, phone) = try pairs()
        let sealed = try mac.page(Parcel.list, ChatList(), from: .mac, number: 9)
        #expect(throws: (any Error).self) { try phone.open(ChatList.self, sealed, from: .phone) } // sent back as the phone's
        var newer = sealed; newer.number = 10
        #expect(throws: (any Error).self) { try phone.open(ChatList.self, newer, from: .mac) }
        var renamed = sealed; renamed.name = Parcel.talk
        #expect(throws: (any Error).self) { try phone.open(ChatList.self, renamed, from: .mac) }
        var changed = sealed; changed.body[20] ^= 1
        #expect(throws: (any Error).self) { try phone.open(ChatList.self, changed, from: .mac) }
        let (_, stranger) = try pairs()
        #expect(throws: (any Error).self) { try stranger.open(ChatList.self, sealed, from: .mac) }
    }

    @Test func anOrderComesThroughWhole() throws {
        let (mac, phone) = try pairs()
        let order = Order(number: 3, .say(chat: UUID(), "Fix it 🙂", photos: [Data(repeating: 7, count: 300_000)]))
        #expect(try mac.order(phone.order(order)) == order)
    }

    /// What's kept in the keychain opens what was sealed before.
    @Test func aPairIsTheSameOnceKept() throws {
        let (mac, phone) = try pairs()
        let kept = try JSONDecoder().decode(Pair.self, from: JSONEncoder().encode(phone))
        #expect(try kept.open(ChatList.self, mac.page(Parcel.list, ChatList(), from: .mac, number: 1), from: .mac) == ChatList())
    }
}

struct ParcelTests {
    @Test func parcelsComeOutOfAStreamHoweverItsCut() throws {
        let sent = (1...5).map { Parcel(pair: UUID(), kind: .page, name: "list", number: $0, body: Data(repeating: UInt8($0), count: Int($0) * 900)) }
        let bytes = try sent.reduce(Data()) { try $0 + Unpacker.pack($1) }
        for step in [1, 7, 1000, bytes.count] {
            var unpacker = Unpacker(), got: [Parcel] = []
            for start in stride(from: 0, to: bytes.count, by: step) {
                let some = unpacker.take(Data(bytes[start..<min(bytes.count, start + step)]))
                got += try #require(some)
            }
            #expect(got == sent)
        }
    }

    @Test func whatIsntOursEndsTheLine() {
        var unpacker = Unpacker()
        #expect(unpacker.take(Data("GET / HTTP/1.1\r\n\r\n".utf8)) == nil)
        var other = Unpacker()
        #expect(other.take(Data([0, 0, 0, 3, 1, 2, 3])) == nil)
    }
}

struct OrderTests {
    private let chat = UUID()

    @Test func anOrderIsDoneOnce() {
        var book = OrderBook()
        let order = Order(number: 1, .stop(chat: chat))
        #expect(book.verdict(order) == .new)
        book.note(Outcome(id: order.id))
        #expect(book.verdict(order) == .known)
        book.note(Outcome(id: order.id, problem: "x"))
        #expect(book.outcomes == [Outcome(id: order.id, problem: "x")])
    }

    /// iCloud shows one again that the phone let go of, after a later one was done.
    @Test func oneFromBeforeIsLeft() {
        var book = OrderBook(), queue = OrderQueue()
        let a = queue.add(.run(chat: chat, command: "a")), b = queue.add(.run(chat: chat, command: "b"))
        book.take(b, Outcome(id: b.id))
        #expect(book.verdict(a) == .known && book.outcomes.count == 1)
        // A phone that lost its count still goes up.
        var fresh = OrderQueue()
        #expect(book.verdict(fresh.add(.stop(chat: chat), at: Date().addingTimeInterval(1))) == .new)
    }

    @Test func aLateStopStopsNothing() {
        let now = Date(), book = OrderBook()
        #expect(book.verdict(Order(number: 1, at: now.addingTimeInterval(-90), .stop(chat: chat)), now: now) == .tooOld)
        #expect(book.verdict(Order(number: 1, at: now.addingTimeInterval(-7200), .say(chat: chat, "hi", photos: [])), now: now) == .new)
    }

    @Test func theBookKeepsTheLatest() {
        var book = OrderBook()
        let ids = (0..<300).map { _ in UUID() }
        ids.forEach { book.note(Outcome(id: $0)) }
        #expect(book.outcomes.count == OrderBook.most && book.outcomes.last?.id == ids.last && book.latest.count == 20)
    }

    @Test func ordersGoOneAtATime() {
        var queue = OrderQueue()
        let a = queue.add(.say(chat: chat, "a", photos: [])), b = queue.add(.say(chat: chat, "b", photos: []))
        #expect(queue.first == a && a.number < b.number)
        #expect(queue.heard([Outcome(id: UUID())]).isEmpty)
        #expect(queue.heard([Outcome(id: a.id)]).map(\.order) == [a])
        #expect(queue.first == b)
        #expect(queue.expire(now: Date().addingTimeInterval(25 * 3600)) == [b] && queue.first == nil)
    }

    @Test func anOlderPageIsLeft() {
        var newest = Newest()
        #expect(newest.takes("list", 5) && !newest.takes("list", 5) && !newest.takes("list", 4) && newest.takes("talk", 1) && newest.takes("list", 6))
        var numbers = Numbering()
        let now = Date(), first = numbers.next(now: now)
        #expect(numbers.next(now: now) == first + 1 && numbers.next(now: now.addingTimeInterval(-60)) == first + 2)
    }
}

/// The two ends are updated apart: a page or an order from another version mustn't stop the rest.
struct VersionTests {
    private func pair() throws -> (mac: Pair, phone: Pair) {
        let host = Reception(mac: "M"), (join, phone) = try host.invite.accept(phone: "P")
        return (try #require(host.welcome(join)), phone)
    }

    @Test func anOrderFromANewerPhoneIsRefusedAndTheNextOneGoes() throws {
        struct Newer: Codable { var id: UUID, number: Int, at: Date, what: [String: [String: String]] }
        let (mac, phone) = try pair(), id = UUID()
        let sealed = try phone.page("order " + id.uuidString, Newer(id: id, number: 7, at: Date(), what: ["dance": ["_0": "tango"]]), from: .phone, number: 7)
        let parcel = Parcel(pair: phone.id, kind: .order, name: id.uuidString, number: 7, body: sealed.body)
        #expect(throws: Pair.Trouble.tooNew) { try mac.order(parcel) }
        var book = OrderBook()
        book.refuse(id, number: 7, "Too old")
        book.refuse(id, number: 7, "Again")
        #expect(book.outcomes == [Outcome(id: id, problem: "Too old")])
        #expect(book.verdict(Order(number: 8, .leave)) == .new && book.verdict(Order(number: 6, .leave)) == .known)
        // Someone without the key gets nothing of the sort.
        var forged = parcel
        forged.body[20] ^= 1
        #expect(throws: (any Error).self) { try mac.order(forged) }
        #expect((try? mac.order(forged)) == nil)
    }

    @Test func aPageWithoutWhatCameLaterIsRead() throws {
        let old = #"{"mac":"M","profiles":[],"projects":[],"ais":[],"read":0,"outcomes":[],"chats":[{"id":"\(UUID().uuidString)","title":"T","ai":"claude","profile":"p","state":"quiet","scheduled":false}]}"#
        let list = try JSONDecoder().decode(ChatList.self, from: Data(old.replacingOccurrences(of: #"\(UUID().uuidString)"#, with: UUID().uuidString).utf8))
        #expect(list.version == nil && list.chats.first?.isUnlisted == nil)
        let here = try JSONDecoder().decode(Here.self, from: Data(#"{"isOpen":true,"earlier":0,"phone":"P","at":0,"place":"moon","version":9}"#.utf8))
        #expect(here.place.flatMap(Place.init) == nil && here.isOpen)
    }
}

struct FilmTests {
    @Test func aVideoComesInPieces() throws {
        let data = Data((0..<2_500_001).map { UInt8(truncatingIfNeeded: $0 * 7) }), pieces = Film.pieces(of: data, id: "a")
        #expect(pieces.count == 3 && pieces.allSatisfy { $0.pieces == 3 })
        var reel = Reel("a")
        #expect(reel.take(Film(video: "b", piece: 0, pieces: 1, data: Data([1]))) == nil) // another video's
        #expect(reel.take(pieces[1]) == nil && reel.has == 0) // from before it was opened again
        #expect(reel.take(pieces[0]) == nil && reel.take(pieces[0]) == nil && reel.has == 1)
        #expect(reel.take(pieces[1]) == nil && reel.share > 0.6)
        #expect(reel.take(pieces[2]) == data)
    }

    @Test func throughICloudItComesWhole() {
        var reel = Reel("a")
        _ = reel.take(Film(video: "a", piece: 0, pieces: 4, data: Data([9])))
        #expect(reel.take(Film(video: "a", piece: 0, pieces: 1, data: Data([1, 2]))) == Data([1, 2]))
        #expect(Film.pieces(of: Data(), id: "a").count == 1)
    }

    @Test func aTimeFromThePhoneIsLookedAt() {
        #expect(Places.When(.daily, hour: 8, minute: 0, weekday: 2).isSane)
        #expect(!Places.When(.daily, hour: 24, minute: 0, weekday: 2).isSane && !Places.When(.weekly, hour: 8, minute: 0, weekday: 0).isSane)
    }
}

/// Over a real connection, on this Mac only.
@MainActor
struct NearRoadTests {
    @Test func aPhoneFindsItsMac() async throws {
        let host = Reception(mac: "M"), (join, phone) = try host.invite.accept(phone: "P"), mac = try #require(host.welcome(join))
        let near = NearHost(announced: false)
        var lines: [NearLine] = [], orders: [Order] = []
        near.onLine = { line in
            lines.append(line)
            line.onParcel = { parcel in
                if let here = try? mac.open(Here.self, parcel, from: .phone) {
                    line.send(try! mac.page(Parcel.list, { var l = ChatList(); l.mac = here.phone; return l }(), from: .mac, number: 1))
                } else if let order = try? mac.order(parcel) { orders.append(order) }
            }
            line.start()
        }
        near.start()
        defer { near.stop() }
        for _ in 0..<100 where near.port == nil { try await Task.sleep(for: .milliseconds(20)) }
        let port = try #require(near.port)
        let finder = NearFinder(at: .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!),
                                hello: { try? phone.page(Parcel.here, Here(isOpen: true, phone: "P"), from: .phone, number: 1) },
                                accepts: { (try? phone.open(ChatList.self, $0, from: .mac)) != nil })
        let sent = Order(number: 1, .say(chat: UUID(), "over the wire", photos: [Data(repeating: 3, count: 2_000_000)]))
        finder.onUp = { line in line.send(try! phone.order(sent)) }
        finder.start()
        for _ in 0..<200 where orders.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(orders == [sent])
        finder.stop()
        lines.forEach { $0.end() }
    }
}
