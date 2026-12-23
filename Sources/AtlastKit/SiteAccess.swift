import SwiftUI
import WebKit

/// A page asking for your microphone, camera or location (a call, a voice note, dictation in the page, a map): a card on the
/// page asks you, as Chrome's bubble does. Left to WebKit, a page on your Mac (a file) was turned down without
/// a word, and dictation in a page never even asked. "Allow" is kept for the site, in its profile; "Don't
/// Allow" until Shannon quits, so a no isn't forever with no place to undo it.
@MainActor @Observable
final class SiteAccess {
    static let shared = SiteAccess()

    enum Kind: String {
        case microphone, camera, both, location

        init(_ type: WKMediaCaptureType) {
            switch type {
            case .camera: self = .camera
            case .microphone: self = .microphone
            default: self = .both
            }
        }

        var words: String {
            switch self {
            case .microphone: "your microphone"
            case .camera: "your camera"
            case .both: "your camera and microphone"
            case .location: "your location"
            }
        }

        var symbol: String {
            switch self {
            case .microphone: "mic.fill"
            case .location: "location.fill"
            default: "video.fill"
            }
        }
        /// What an answer covers: a yes to both is a yes to each.
        var parts: [Kind] { self == .both ? [.camera, .microphone] : [self] }
    }

    struct Ask {
        let site: String
        let label: String
        let kind: Kind
        let profile: String
        let answer: (Bool) -> Void
    }

    /// The question open on each page.
    private var asks: [ObjectIdentifier: Ask] = [:]
    private var refused: Set<String> = []
    /// What private browsing allowed: never written, and forgotten when it ends.
    private var privately: Set<String> = []

    func ask(on page: WKWebView) -> Ask? {
        guard let ask = asks[ObjectIdentifier(page)] else { return nil }
        return page.url.map(Self.site) == ask.site ? ask : nil
    }

    /// Where a request comes from: a site by its address; every file on this Mac as one; and every page served
    /// from this Mac (localhost, 127.0.0.1) as one, whatever its port. An app you're building picks a new port
    /// at each start, and the microphone was asked for again each time.
    static func site(_ url: URL) -> String {
        if url.isFileURL { return "file" }
        if isLocal(url.host() ?? "") { return local }
        return "\(url.scheme ?? "")://\(url.host() ?? "")" + (url.port.map { ":\($0)" } ?? "")
    }

    static func site(_ origin: WKSecurityOrigin) -> String {
        if origin.protocol == "file" { return "file" }
        if isLocal(origin.host) { return local }
        return "\(origin.protocol)://\(origin.host)" + (origin.port > 0 ? ":\(origin.port)" : "")
    }

    static let local = "local"

    static func isLocal(_ host: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let octets = h.split(separator: ".", omittingEmptySubsequences: false)
        let loopback = octets.count == 4 && octets.first == "127" && octets.allSatisfy { UInt8($0) != nil }
        return h == "localhost" || h.hasSuffix(".localhost") || h == "::1" || loopback
    }

    private static func key(_ profile: String) -> String { "siteAccess." + profile }

    /// An answer kept for a page on this Mac at one port (before they were one) counts for them all.
    static func kept(_ entry: String) -> String {
        guard let space = entry.lastIndex(of: " "), let url = URL(string: String(entry[..<space])),
              url.scheme?.hasPrefix("http") == true, isLocal(url.host() ?? "") else { return entry }
        return local + entry[space...]
    }

    func allowed(_ site: String, _ kind: Kind, profile: String) -> Bool {
        let kept = profile == Profile.privateID ? privately : Set((Atlast.defaults.stringArray(forKey: Self.key(profile)) ?? []).map(Self.kept))
        return kind.parts.allSatisfy { kept.contains("\(site) \($0.rawValue)") }
    }

    func keep(_ site: String, _ kind: Kind, profile: String) {
        if profile == Profile.privateID { return privately.formUnion(kind.parts.map { "\(site) \($0.rawValue)" }) }
        var kept = Atlast.defaults.stringArray(forKey: Self.key(profile)) ?? []
        for part in kind.parts where !kept.contains("\(site) \(part.rawValue)") { kept.append("\(site) \(part.rawValue)") }
        Atlast.defaults.set(kept, forKey: Self.key(profile))
    }

    /// Private browsing ended: its answers go with it.
    func endPrivate() {
        privately = []
        refused = refused.filter { !$0.hasPrefix(Profile.privateID + " ") }
    }

    func request(_ kind: Kind, site: String, on page: WKWebView, profile: String, decide: @escaping (Bool) -> Void) {
        if allowed(site, kind, profile: profile) { return decide(true) }
        if kind.parts.contains(where: { refused.contains("\(profile) \(site) \($0.rawValue)") }) { return decide(false) }
        // One question at a time on a page: an older one still open is a no.
        asks.removeValue(forKey: ObjectIdentifier(page))?.answer(false)
        let label = site == "file" || site == Self.local ? "This page on your Mac" : (page.url?.host() ?? site).replacingOccurrences(of: "www.", with: "")
        withAnimation(.spring(duration: 0.35)) {
            asks[ObjectIdentifier(page)] = Ask(site: site, label: label, kind: kind, profile: profile, answer: decide)
        }
    }

    func answer(_ yes: Bool, on page: WKWebView) {
        guard let ask = asks.removeValue(forKey: ObjectIdentifier(page)) else { return }
        if yes { keep(ask.site, ask.kind, profile: ask.profile) }
        else { for part in ask.kind.parts { refused.insert("\(ask.profile) \(ask.site) \(part.rawValue)") } }
        ask.answer(yes)
    }
}

struct SiteAccessCard: View {
    let page: WKWebView
    let ask: SiteAccess.Ask

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: ask.kind.symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(ask.label) wants to use \(ask.kind.words)").font(.system(size: 14, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(ask.profile == Profile.privateID ? "Your answer is forgotten when you close your private tabs." : ask.site == "file" || ask.site == SiteAccess.local ? "Shannon remembers your answer for pages on your Mac." : "Shannon remembers if you allow it for this site.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Spacer()
                Button("Don’t Allow") { SiteAccess.shared.answer(false, on: page) }.buttonStyle(.look(.plain, height: 28))
                Button("Allow") { SiteAccess.shared.answer(true, on: page) }.buttonStyle(.look(.main, height: 28))
            }
        }
        .padding(14)
        .frame(width: 320)
        .pageCard()
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
