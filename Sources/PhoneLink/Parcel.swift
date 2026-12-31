import Foundation

/// A sealed page or order on its way, by either road. What's outside the seal says only what kind it is.
public struct Parcel: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case page, order, join }
    public var pair: UUID
    public var kind: Kind
    /// The page's name, or the order's id.
    public var name: String
    public var number: Int64
    public var body: Data

    public init(pair: UUID, kind: Kind, name: String, number: Int64, body: Data) {
        self.pair = pair; self.kind = kind; self.name = name; self.number = number; self.body = body
    }

    /// The pages there are.
    public static let list = "list", talk = "talk", here = "here", places = "places", pictures = "pictures", film = "film", sight = "sight", view = "view", signIns = "signins"
    /// One for each notification, with an id after it.
    public static let note = "note-"
    /// The Mac's own: iCloud shows it these again.
    public static let fromMac: Set<String> = [list, talk, places, pictures, film, sight, view, signIns]
}

public extension Pair {
    func page(_ name: String, _ value: some Encodable, from end: End, number: Int64) throws -> Parcel {
        Parcel(pair: id, kind: .page, name: name, number: number, body: try seal(value, from: end, page: name, number: number))
    }

    func order(_ order: Order) throws -> Parcel {
        let name = order.id.uuidString, number = Int64(order.number)
        return Parcel(pair: id, kind: .order, name: name, number: number, body: try seal(order, from: .phone, page: "order " + name, number: number))
    }

    func open<T: Decodable>(_ type: T.Type, _ parcel: Parcel, from end: End) throws -> T {
        guard parcel.pair == id, parcel.kind == .page else { throw Trouble.unreadable }
        return try open(type, parcel.body, from: end, page: parcel.name, number: parcel.number)
    }

    func order(_ parcel: Parcel) throws -> Order {
        guard parcel.pair == id, parcel.kind == .order else { throw Trouble.unreadable }
        let order: Order
        do { order = try open(Order.self, parcel.body, from: .phone, page: "order " + parcel.name, number: parcel.number) }
        catch is DecodingError { throw Trouble.tooNew } // its seal is right: it's the phone's
        guard order.id.uuidString == parcel.name else { throw Trouble.unreadable }
        return order
    }
}

/// Parcels in a stream of bytes: each after its length.
struct Unpacker {
    /// Photos are the most there is in one.
    static let most = 40_000_000
    private var bytes = Data()

    static func pack(_ parcel: Parcel) throws -> Data {
        let coder = PropertyListEncoder()
        coder.outputFormat = .binary
        let body = try coder.encode(parcel)
        return withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body
    }

    /// Nil when it isn't one of ours.
    mutating func take(_ data: Data) -> [Parcel]? {
        bytes.append(data)
        var parcels: [Parcel] = []
        while bytes.count >= 4 {
            let length = bytes.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            guard length > 0, length <= Self.most else { return nil }
            guard bytes.count >= 4 + length else { break }
            guard let parcel = try? PropertyListDecoder().decode(Parcel.self, from: Data(bytes.dropFirst(4).prefix(length))) else { return nil }
            parcels.append(parcel)
            bytes = Data(bytes.dropFirst(4 + length))
        }
        return parcels
    }
}
