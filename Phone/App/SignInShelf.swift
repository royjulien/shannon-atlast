import CryptoKit
import Foundation
import WebKit

/// The sign-ins your Mac gives a page you open here. Each browser profile of the Mac has a place of its own on the phone,
/// so two accounts never mix.
@MainActor
final class SignInShelf {
    /// What to ask the Mac for.
    private(set) var wanted: SignedIn.Wanted?
    var say: () -> Void = {}
    private var waiting: CheckedContinuation<SignedIn?, Never>?

    /// Nil when it doesn't come in time: the page opens without.
    func ask(_ address: String, chat: UUID?, profile: String?, patience: Duration) async -> SignedIn? {
        leave()
        let asked = SignedIn.Wanted(address: address, chat: chat, profile: profile)
        wanted = asked
        say()
        let late = Task { try? await Task.sleep(for: patience); if !Task.isCancelled, wanted?.id == asked.id { leave() } }
        defer { late.cancel() }
        return await withCheckedContinuation { waiting = $0 }
    }

    func take(_ new: SignedIn) {
        guard new.id == wanted?.id else { return }
        answer(new)
    }

    func leave() { if wanted != nil || waiting != nil { answer(nil) } }

    private func answer(_ new: SignedIn?) {
        let who = waiting
        (wanted, waiting) = (nil, nil)
        who?.resume(returning: new)
        // The Mac needn't keep it ready, nor iCloud hold it.
        say()
    }

    // MARK: Their places

    private static let placesKey = "signInPlaces", givenKey = "signInsGiven."

    static func place(of profile: String, pair: UUID) -> UUID {
        let b = Array(SHA256.hash(data: Data((pair.uuidString + "\n" + profile).utf8)).prefix(16))
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    static func store(_ place: UUID) -> WKWebsiteDataStore {
        var all = UserDefaults.standard.stringArray(forKey: placesKey) ?? []
        if !all.contains(place.uuidString) { all.append(place.uuidString); UserDefaults.standard.set(all, forKey: placesKey) }
        return WKWebsiteDataStore(forIdentifier: place)
    }

    /// True when something in it changed.
    @discardableResult
    static func put(_ new: SignedIn, in place: UUID, anew: Bool) async -> Bool {
        let store = store(place), cookies = store.httpCookieStore, key = givenKey + place.uuidString
        var given = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(SignedIn.Given.self, from: $0) } ?? SignedIn.Given()
        // A place nothing has opened yet says it holds no cookies, until its records are read.
        _ = await store.dataRecords(ofTypes: [WKWebsiteDataTypeCookies])
        let here = await cookies.allCookies(), (set, remove) = given.take(new, over: here.map { SignedIn.Cookie($0) }, anew: anew)
        let gone = Set(remove.map(\.place))
        for cookie in here where gone.contains(SignedIn.Cookie(cookie).place) { await cookies.deleteCookie(cookie) }
        for cookie in set.compactMap(\.cookie) { await cookies.setCookie(cookie) }
        UserDefaults.standard.set(try? JSONEncoder().encode(given), forKey: key)
        return withExtendedLifetime(store) { !set.isEmpty || !remove.isEmpty }
    }

    /// The Mac was disconnected: all of them go. A page still closing holds its place for a moment, so it's tried again,
    /// also when the app next opens.
    static func forgetAll() {
        for place in UserDefaults.standard.stringArray(forKey: placesKey) ?? [] { UserDefaults.standard.removeObject(forKey: givenKey + place) }
        UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: leavingKey) ?? []) + (UserDefaults.standard.stringArray(forKey: placesKey) ?? []), forKey: leavingKey)
        UserDefaults.standard.removeObject(forKey: placesKey)
        finishForgetting()
    }
    private static let leavingKey = "signInPlacesLeaving"

    static func finishForgetting() {
        guard let leaving = UserDefaults.standard.stringArray(forKey: leavingKey), !leaving.isEmpty else { return }
        Task {
            for place in leaving.compactMap(UUID.init(uuidString:)) {
                // What's in it first: that works even while something holds it.
                await WKWebsiteDataStore(forIdentifier: place).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
                for _ in 0..<10 {
                    do { try await WKWebsiteDataStore.remove(forIdentifier: place) } catch { try? await Task.sleep(for: .seconds(1)); continue }
                    UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: leavingKey) ?? []).filter { $0 != place.uuidString }, forKey: leavingKey)
                    break
                }
            }
        }
    }
}

/// Where a page you open gets its sign-ins from.
@MainActor
struct SignInSource {
    let shelf: SignInShelf, pair: UUID, chat: UUID?
    /// The chat's profile, for when the Mac doesn't answer in time.
    let guess: String?
    let patience: Duration

    func ask(_ url: URL, profile: String?) async -> SignedIn? { await shelf.ask(url.absoluteString, chat: chat, profile: profile, patience: patience) }
    func place(of profile: String) -> UUID { SignInShelf.place(of: profile, pair: pair) }
}
