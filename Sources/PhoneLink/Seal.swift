import CryptoKit
import Foundation

/// What a Mac and a phone share, once one has scanned the other's code. Everything between them is sealed with it,
/// so neither iCloud nor the Wi-Fi can read or change a word.
public struct Pair: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    /// The other end's name.
    public var name: String
    public var added: Date
    private let secret: Data

    init(id: UUID, name: String, added: Date = Date(), secret: Data) { self.id = id; self.name = name; self.added = added; self.secret = secret }

    public enum End: String, Sendable { case mac, phone }
    public enum Trouble: Error {
        case unreadable
        /// The phone's, but this version doesn't know what it asks.
        case tooNew
    }

    /// A key for each direction: what the Mac wrote can't be handed back to it as the phone's.
    private func key(from end: End) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), info: Data("shannon phone v1 from \(end.rawValue)".utf8), outputByteCount: 32)
    }

    /// `page` and `number` are sealed in with it: one page can't be passed off as another, or as a newer one.
    public func seal(_ value: some Encodable, from end: End, page: String, number: Int64) throws -> Data {
        let plain = try JSONEncoder().encode(value) as NSData
        let small = try plain.compressed(using: .zlib) as Data
        return try ChaChaPoly.seal(small, using: key(from: end), authenticating: label(page, number)).combined
    }

    public func open<T: Decodable>(_ type: T.Type, _ data: Data, from end: End, page: String, number: Int64) throws -> T {
        let small = try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: data), using: key(from: end), authenticating: label(page, number))
        return try JSONDecoder().decode(type, from: (small as NSData).decompressed(using: .zlib) as Data)
    }

    private func label(_ page: String, _ number: Int64) -> Data { Data("\(id.uuidString)|\(page)|\(number)".utf8) }
}

/// The code the Mac shows, good for one phone and a few minutes. It has the Mac's public half of a key made for this,
/// and a secret only who sees the screen has.
public struct Invite: Equatable, Sendable {
    public static let lasts: TimeInterval = 10 * 60
    public static let scheme = "shannon-phone"

    public let pair: UUID
    public let mac: String
    let publicKey: Data
    let secret: Data

    /// What's in the square.
    public var link: String {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        parts.host = "connect"
        parts.queryItems = [.init(name: "v", value: "1"), .init(name: "p", value: pair.uuidString), .init(name: "k", value: Self.text(publicKey)),
                            .init(name: "s", value: Self.text(secret)), .init(name: "n", value: mac)]
        return parts.string ?? ""
    }

    init(pair: UUID, mac: String, publicKey: Data, secret: Data) { self.pair = pair; self.mac = mac; self.publicKey = publicKey; self.secret = secret }

    public init?(link: String) {
        guard let parts = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), parts.scheme?.lowercased() == Self.scheme, parts.host == "connect" else { return nil }
        func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        guard value("v") == "1", let pair = value("p").flatMap(UUID.init), let key = value("k").flatMap(Self.data), key.count == 32,
              let secret = value("s").flatMap(Self.data), secret.count == 32 else { return nil }
        self.init(pair: pair, mac: value("n").map { String($0.prefix(80)) } ?? "Your Mac", publicKey: key, secret: secret)
    }

    private static func text(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private static func data(_ text: String) -> Data? {
        let plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }

    /// The phone's half: its public key, with proof that it saw the code, and the pair it has from now on.
    public func accept(phone: String) throws -> (join: Data, pair: Pair) {
        let own = Curve25519.KeyAgreement.PrivateKey()
        let shared = try own.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: publicKey))
        let join = Join(key: own.publicKey.rawRepresentation, name: phone)
        let sealed = try ChaChaPoly.seal(JSONEncoder().encode(join), using: Self.joinKey(secret), authenticating: Data(pair.uuidString.utf8)).combined
        return (sealed, Pair(id: pair, name: mac, secret: Self.pairSecret(shared, secret, own.publicKey.rawRepresentation, publicKey)))
    }

    struct Join: Codable { let key: Data, name: String }

    static func joinKey(_ secret: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), info: Data("shannon phone v1 join".utf8), outputByteCount: 32)
    }

    static func pairSecret(_ shared: SharedSecret, _ secret: Data, _ phone: Data, _ mac: Data) -> Data {
        shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: secret, sharedInfo: Data("shannon phone v1 pair".utf8) + phone + mac, outputByteCount: 32)
            .withUnsafeBytes { Data($0) }
    }
}

/// The Mac's half of the code it shows.
public struct Reception: Sendable {
    public let invite: Invite
    public let made: Date
    private let own: Curve25519.KeyAgreement.PrivateKey

    public init(mac: String, now: Date = Date()) {
        own = Curve25519.KeyAgreement.PrivateKey()
        made = now
        let secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        invite = Invite(pair: UUID(), mac: String(mac.prefix(80)), publicKey: own.publicKey.rawRepresentation, secret: secret)
    }

    public func isOver(now: Date = Date()) -> Bool { now.timeIntervalSince(made) > Invite.lasts }

    /// Nil when it's from someone who didn't see the code.
    public func welcome(_ join: Data, now: Date = Date()) -> Pair? {
        guard !isOver(now: now),
              let plain = try? ChaChaPoly.open(ChaChaPoly.SealedBox(combined: join), using: Invite.joinKey(invite.secret), authenticating: Data(invite.pair.uuidString.utf8)),
              let said = try? JSONDecoder().decode(Invite.Join.self, from: plain),
              let phone = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: said.key),
              let shared = try? own.sharedSecretFromKeyAgreement(with: phone) else { return nil }
        let name = said.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Pair(id: invite.pair, name: name.isEmpty ? "iPhone" : String(name.prefix(80)), added: now,
                    secret: Invite.pairSecret(shared, invite.secret, said.key, own.publicKey.rawRepresentation))
    }
}
