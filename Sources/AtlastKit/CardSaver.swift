import SwiftUI
import WebKit

/// A card as a payment page holds it. Its fields can be anywhere on the page, each in a frame of its own.
struct TypedCard: Equatable {
    var number = "", name = ""
    /// "08 / 29", or the month and the year apart, as typed or picked.
    var ends = "", month = "", year = ""
    /// Whether there's a code from the back, never which; nil when the page asks for none.
    var coded: Bool?

    /// What a frame says of its fields. An empty one says nothing: another frame has it.
    mutating func take(_ fields: [String: Any]) {
        func text(_ key: String) -> String? { (fields[key] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
        // Once you've left the field, some pages show "•••• 4242" in it: that's still the same card.
        if let new = text("number")?.filter(\.isNumber), !(new.count < 12 && number.hasSuffix(new)) { number = new }
        if let new = text("exp") { ends = new }
        if let new = text("exp-month") { month = new }
        if let new = text("exp-year") { year = new }
        if let new = text("name") ?? text("given-name").map({ [$0, text("family-name") ?? ""].joined(separator: " ").trimmingCharacters(in: .whitespaces) }) { name = new }
        if let new = fields["coded"] as? Bool { coded = new || coded == true } // another box, still empty, doesn't undo it
    }

    /// It's being sent: the number is right, and so is the rest the page asks for.
    var isWhole: Bool { CardEntry.valid(number) && coded != false }

    /// When it ends, if that can be told and is still to come.
    func date(now: Date = Date()) -> (month: Int, year: Int)? {
        let found = ends.isEmpty ? (Self.month(month), Self.year(year)) : Self.split(ends)
        guard let m = found.0, let y = found.1 else { return nil }
        return CardEntry.month(String(format: "%02d/%02d", m, y % 100), now: now)
    }

    /// "08/29", "8 / 2029", "0829", "2029-08".
    private static func split(_ text: String) -> (Int?, Int?) {
        let parts = text.split { !$0.isNumber }.map(String.init)
        if parts.count == 2 { return parts[0].count == 4 ? (month(parts[1]), year(parts[0])) : (month(parts[0]), year(parts[1])) }
        guard parts.count == 1, let all = parts.first, [4, 6].contains(all.count) else { return (nil, nil) }
        return (month(String(all.prefix(2))), year(String(all.dropFirst(2))))
    }

    private static let months = ["jan", "feb fév fev", "mar mär", "apr avr abr", "may mai", "jun juin", "jul juil", "aug aoû ago", "sep set", "oct okt out", "nov", "dec déc dez dic"]

    /// "08", "8", "08 - August", "Août".
    private static func month(_ text: String) -> Int? {
        if let first = text.split(whereSeparator: { !$0.isNumber }).first { return Int(first).flatMap { (1...12).contains($0) ? $0 : nil } }
        let word = text.lowercased().trimmingCharacters(in: .whitespaces)
        // Four letters first: "juin" isn't "juillet".
        return months.firstIndex { names in names.split(separator: " ").contains { $0.count == 4 && word.hasPrefix($0) } }.map { $0 + 1 }
            ?? months.firstIndex { names in names.split(separator: " ").contains { $0.count == 3 && word.hasPrefix($0) } }.map { $0 + 1 }
    }

    private static func year(_ text: String) -> Int? {
        guard let digits = text.split(whereSeparator: { !$0.isNumber }).first, let n = Int(digits) else { return nil }
        return digits.count == 2 ? 2000 + n : digits.count == 4 ? n : nil
    }
}

/// Offers to keep a card you pay with, or its new date, as Safari and Chrome do.
///
/// The page script (Autofill's, in its own content world) says what's in the card fields as you leave them, and when
/// something is sent. The code on the back is never read, only whether it's there. What's typed stays in memory, for that
/// page, until the offer is answered; it goes to the profile's keychain item, and only with a click. Never in Claude's
/// tabs or in private ones.
@MainActor @Observable
final class CardSaver {
    static let shared = CardSaver()

    @Observable
    final class Offer: Identifiable {
        let id = UUID()
        @ObservationIgnored weak var browser: Browser?
        let profile: String
        let profileName: String
        let host: String
        let number: String
        /// The page's date can't always be told: then you're asked for it.
        let ends: (month: Int, year: Int)?
        var typedEnds = ""
        var name: String
        let asksName: Bool
        /// The same card, saved with another date.
        let known: SavedCard?

        init(browser: Browser?, profile: String, profileName: String, host: String, card: TypedCard, known: SavedCard?) {
            self.browser = browser
            self.profile = profile
            self.profileName = profileName
            self.host = host
            number = card.number
            ends = card.date()
            let name = card.name.isEmpty ? known?.name ?? "" : card.name
            self.name = name
            asksName = name.isEmpty
            self.known = known
        }

        var title: String { "\(CardSummary.network(of: number)) •••• \(number.suffix(4))" }

        /// Nil until it has a date.
        var card: SavedCard? {
            guard let ends = ends ?? CardEntry.month(typedEnds) else { return nil }
            return SavedCard(id: known?.id ?? UUID().uuidString, name: name.trimmingCharacters(in: .whitespaces), number: number,
                             month: ends.month, year: ends.year, nickname: known?.nickname ?? "", lastUsed: Date())
        }
    }

    private(set) var offers: [Offer] = []
    /// Goes up with every card kept, for a list that's open.
    private(set) var changes = 0
    @ObservationIgnored private var typed: [ObjectIdentifier: TypedCard] = [:]
    /// Offered on this page already, or on its way.
    @ObservationIgnored private var asked: [ObjectIdentifier: String] = [:]

    func offers(in browser: Browser) -> [Offer] { offers.filter { $0.browser === browser } }

    // MARK: From the page

    func typed(_ fields: [String: Any], in webView: WKWebView) {
        typed[ObjectIdentifier(webView), default: TypedCard()].take(fields)
    }

    /// Something was sent: a form, a button, Return.
    func sent(_ webView: WKWebView, profile: String) {
        let page = ObjectIdentifier(webView)
        guard typed[page] != nil, let host = webView.url?.host() else { return }
        Task {
            // The last field says what's in it as you leave it, which can be after the click.
            let before = typed[page]
            try? await Task.sleep(for: .milliseconds(700))
            guard let card = [typed[page], before].compactMap({ $0 }).first(where: \.isWhole), asked[page] != card.number else { return }
            asked[page] = card.number
            await offer(card, on: host, in: webView, profile: profile)
        }
    }

    /// Another page, or none.
    func left(_ webView: WKWebView) {
        typed[ObjectIdentifier(webView)] = nil
        asked[ObjectIdentifier(webView)] = nil
    }

    private func offer(_ card: TypedCard, on host: String, in webView: WKWebView, profile: String) async {
        let site = PasswordVault.site(of: host)
        guard !Self.never(profile: profile).contains(site) else { return }
        let browser = PasswordSaver.browser(showing: webView)
        var known: SavedCard?
        // Only looked up in the keychain when it could be one of yours.
        if CardVault.summaries(profile: profile).contains(where: { $0.last4 == card.number.suffix(4) }) {
            let number = card.number
            known = await Task.detached { CardVault.load(profile: profile).first { $0.number.filter(\.isNumber) == number } }.value
            if let known {
                guard let ends = card.date(), ends != (known.month, known.year) else { return }
            }
        }
        offers.removeAll { $0.browser === browser || $0.profile == profile && $0.number == card.number }
        offers.append(Offer(browser: browser, profile: profile, profileName: AppState.shared.profiles.first { $0.id == profile }?.name ?? "",
                            host: host, card: card, known: known))
    }

    // MARK: Choices

    func keep(_ offer: Offer) {
        guard let card = offer.card else { return }
        dismiss(offer)
        let profile = offer.profile
        Task {
            do {
                try await Task.detached { try CardVault.add([card], profile: profile) }.value
                changes += 1
            } catch {
                PasswordVault.report(error, "Cards")
            }
        }
    }

    func dismiss(_ offer: Offer) { offers.removeAll { $0.id == offer.id } }

    func never(_ offer: Offer) {
        dismiss(offer)
        Self.setNever(Self.never(profile: offer.profile) + [PasswordVault.site(of: offer.host)], profile: offer.profile)
        changes += 1
    }

    static func never(profile: String) -> [String] { Atlast.defaults.stringArray(forKey: "cards.never.\(profile)") ?? [] }
    static func setNever(_ sites: [String], profile: String) { Atlast.defaults.set(Array(Set(sites)).sorted(), forKey: "cards.never.\(profile)") }
}

/// The offer to keep a card, where the one for a password is.
struct KeepCardQuestion: View {
    @Bindable var offer: CardSaver.Offer
    private var saver: CardSaver { .shared }

    var body: some View {
        PageQuestion(symbol: "creditcard", title: offer.known == nil ? "Keep this card?" : "Update this card?",
                     detail: "It goes in your Mac’s keychain\(offer.profileName.isEmpty ? "" : ", with \(offer.profileName)"). Not the code on the back. Claude never sees it.",
                     close: ("Not now", { saver.dismiss(offer) })) {
            VStack(spacing: 8) {
                QuestionLine(name: "Card", value: offer.title)
                if let ends = offer.ends { QuestionLine(name: "Ends", value: String(format: "%02d/%02d", ends.month, ends.year % 100)) }
                else {
                    LookField("Ends, like 08/29", text: $offer.typedEnds, height: 32, submit: { saver.keep(offer) })
                        .onChange(of: offer.typedEnds) { old, new in offer.typedEnds = CardEntry.date(new, was: old) }
                }
                if offer.asksName { LookField("Name on the card", text: $offer.name, height: 32, submit: { saver.keep(offer) }) }
                else { QuestionLine(name: "Name", value: offer.name) }
            }
        } buttons: {
            if offer.known == nil { Button("Never here") { saver.never(offer) }.buttonStyle(.look(.quiet)).help("Never ask on \(offer.host)") }
            Button(offer.known == nil ? "Keep it" : "Update") { saver.keep(offer) }.buttonStyle(.look(.main)).disabled(offer.card == nil)
        }
    }
}
