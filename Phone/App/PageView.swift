import UserNotifications
import SwiftUI

/// Something you opened in the app: a link from a chat, a page or design it made, a file it wrote.
struct Opened: Identifiable, Hashable {
    let id = UUID()
    /// A web address, or a file on the Mac as the chat named it.
    let address: String
    var title: String?
    /// The chat it's from, if it's still there.
    var chat: UUID?, from: String?
    var picture: String?, symbol = "globe"

    init(_ address: String, title: String? = nil, chat: UUID?) { self.address = address; self.title = title; self.chat = chat }
    init(_ thing: Places.Thing) {
        (address, title, chat, from) = (thing.url.absoluteString, thing.title, thing.open, thing.chat)
        (picture, symbol) = (thing.picture, thing.kind.symbol)
    }

    /// A file on the Mac, in a link the app understands.
    static let onMac = "mac-file"
    static func file(_ path: String) -> URL? {
        path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).flatMap { URL(string: onMac + ":" + $0) }
    }
    /// What a pressed link opens here; nil for what's another app's (mail, a phone number).
    init?(link: URL, chat: UUID?) {
        switch link.scheme?.lowercased() {
        case "http", "https": self.init(link.absoluteString, chat: chat)
        case Self.onMac:
            let path = String(link.absoluteString.dropFirst(Self.onMac.count + 1)), plain = path.removingPercentEncoding ?? path
            self.init(plain, title: plain.split(separator: "/").last.map(String.init), chat: chat)
        default: return nil
        }
    }
}

/// Shows it without leaving the app: opened on the phone, or as your Mac sees it, where you're signed in.
struct PageView: View {
    let link: MacLink
    let opened: Opened
    @Environment(Way.self) private var way
    @Environment(\.dismiss) private var dismiss
    @State private var web = WebPage()
    @State private var side: Side?
    @State private var isWide = false
    @State private var size = CGSize.zero
    /// The sign-in was waved away: you'd rather sign in here.
    @State private var signsInHere = false
    /// The Mac's sign-ins were put in place once more; and you pressed iPhone.
    @State private var triedAgain = false
    @State private var choseHere = false
    /// It went to the Mac by itself: back again if you aren't signed in there either.
    @State private var wentByItself = false
    /// What you opened is a video on the Mac: it plays here.
    @State private var film: Places.Video?

    enum Side: String { case phone, mac, example }

    private var sight: MacSight { link.sight }
    private var isOnMac: Bool { Sight.isOnMac(opened.address) }
    private var canUseMac: Bool { !link.isDemo && (link.list?.version ?? 0) >= 2 }

    var body: some View {
        if let film { ViewerView(link: link, video: film) } else { page }
    }

    private var page: some View {
        VStack(spacing: 0) {
            top
            ZStack {
                switch side {
                case .phone: onPhone
                case .mac: onMac
                case .example: MadePicture(link: link, key: opened.picture, symbol: opened.symbol).clipShape(.rect(cornerRadius: 20, style: .continuous)).padding(20).frame(maxWidth: 720)
                case nil: Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { new in
                size = new
                if side == nil { start() } else if side == .mac, sight.fit(new, isWide: isWide) { link.sayHereSoon() }
            }
            .clipped()
            if side != .example { bottom }
        }
        .background(Ink.page.ignoresSafeArea())
        #if DEBUG
        .onChange(of: Tried.shared.said) { _, said in
            let words = said.split(separator: " ").dropFirst().map(String.init)
            switch words.first {
            case "tap": if words.count == 3, let x = Double(words[1]), let y = Double(words[2]) { touch(.tap(x: x, y: y)) }
            case "back": side == .mac ? touch(.back) : web.back()
            case "forward": side == .mac ? touch(.forward) : web.forward()
            case "reload": side == .mac ? touch(.reload) : web.reload()
            case "mac": choose(.mac)
            case "phone": choose(.phone)
            case "wide": isWide.toggle(); if side == .mac { if sight.fit(size, isWide: isWide) { link.sayHereSoon() } } else { web.see(isWide: isWide) }
            case "close": dismiss()
            default: break
            }
        }
        #endif
        .onDisappear { web.close() }
        .onChange(of: sight.state) {
            if let film = sight.state?.film { sight.close(); self.film = film } else { meetMacsSignIn() }
        }
        .task(id: side == .phone && web.asksSignIn && !web.isLoading) { await meetSignIn() }
    }

    /// Your Mac is signed in there and the phone isn't: it's put right once, and else the Mac shows it. Not when you chose
    /// the phone yourself, to sign in on it.
    private func meetSignIn() async {
        // On the way through a sign-in page, most often.
        guard side == .phone, web.asksSignIn, !web.isLoading, (try? await Task.sleep(for: .seconds(1.2))) != nil, canUseMac, !signsInHere, web.macHasSignIns else { return }
        if !triedAgain {
            triedAgain = true
            if await web.signInAgain() { return }
        }
        if side == .phone, !choseHere { wentByItself = true; show(.mac) }
    }

    private func meetMacsSignIn() {
        guard wentByItself, side == .mac, let state = sight.state, !state.isLoading, let now = URL(string: state.address), let first = URL(string: opened.address) else { return }
        wentByItself = false
        if Sight.isSignIn(now, title: state.title, from: first) { choseHere = true; show(.phone) }
    }

    // MARK: Which of the two

    private var host: String? { URL(string: opened.address)?.host()?.lowercased() }
    private static let chosenKey = "pagesFrom"

    private func start() {
        guard size.width > 0 else { return }
        if link.isDemo, opened.picture != nil { side = .example; return }
        let chosen = (UserDefaults.standard.dictionary(forKey: Self.chosenKey) as? [String: String])?[host ?? ""].flatMap(Side.init(rawValue:))
        choseHere = chosen == .phone
        show(isOnMac ? .mac : canUseMac ? chosen ?? (link.signInSource(for: opened.chat) == nil && Sight.isBetterOnMac(opened.address) ? .mac : .phone) : .phone)
    }

    private func show(_ new: Side) {
        side = new
        switch new {
        case .phone:
            let now = sight.state?.address
            sight.close()
            link.sayHereSoon()
            guard web.webView == nil, let url = URL(string: now.flatMap { Sight.isOnMac($0) ? nil : $0 } ?? opened.address) else { return }
            web.open(url, isWide: isWide, signIns: link.signInSource(for: opened.chat))
        case .mac:
            // Where you were on the phone, unless that's the sign-in you came up against.
            let now = web.asksSignIn ? nil : web.url?.absoluteString
            web.close()
            sight.open(now ?? opened.address, chat: opened.chat, size: size, isWide: isWide)
            link.sayHereSoon()
        case .example: break
        }
    }

    /// You chose: the same next time for this site.
    private func choose(_ new: Side) {
        guard new != side else { return }
        choseHere = new == .phone
        if let host {
            var all = UserDefaults.standard.dictionary(forKey: Self.chosenKey) as? [String: String] ?? [:]
            all[host] = new.rawValue
            UserDefaults.standard.set(all, forKey: Self.chosenKey)
        }
        show(new)
    }

    static func forgetChoices() { UserDefaults.standard.removeObject(forKey: chosenKey) }

    // MARK: The bars

    private var title: String {
        let now = side == .mac ? sight.state?.title : web.title
        return now.flatMap { $0.isEmpty ? nil : $0 } ?? opened.title ?? shownHost ?? "Page"
    }
    private var address: String { (side == .mac ? sight.state.flatMap { $0.address.isEmpty ? nil : $0.address } : web.url?.absoluteString) ?? opened.address }
    private var shownHost: String? {
        guard let url = URL(string: address), let host = url.host(), !host.isEmpty else { return isOnMac ? "On your Mac" : nil }
        let short = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return url.port.map { "\(short):\($0)" } ?? short
    }

    private var top: some View {
        HStack(spacing: 8) {
            CircleButton("Close", "xmark") { dismiss() }
            VStack(spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                if let shownHost, shownHost != title { Text(shownHost).font(.caption).foregroundStyle(Ink.muted).lineLimit(1) }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            menu
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .overlay(alignment: .bottom) { Rectangle().fill(Ink.line).frame(height: 1) }
    }

    private var menu: some View {
        Menu {
            if let url = URL(string: address), !Sight.isOnMac(address) {
                ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                Button("Copy Link", systemImage: "link") { UIPasteboard.general.url = url }
                Button("Open in Safari", systemImage: "safari") { openInSafari(url) }
            }
            if side != .example {
                Toggle("Desktop Size", systemImage: "desktopcomputer", isOn: Binding(get: { isWide }, set: { new in
                    isWide = new
                    if side == .mac { if sight.fit(size, isWide: new) { link.sayHereSoon() } } else { web.see(isWide: new) }
                }))
            }
            if let chat = opened.chat, way.path.last != chat, let name = link.list?.chats.first(where: { $0.id == chat })?.title {
                Button("Go to “\(name)”", systemImage: "bubble.left") { way.go(to: chat) }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).background(Circle().fill(Ink.raised)).contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel("More")
    }

    /// Safari itself: a plain address would open the site's own app, signed in as whoever that is.
    private func openInSafari(_ url: URL) {
        guard let safari = URL(string: "x-safari-" + url.absoluteString) else { return }
        UIApplication.shared.open(safari) { if !$0 { UIApplication.shared.open(url) } }
    }

    private var bottom: some View {
        HStack(spacing: 4) {
            let state = sight.state, onMac = side == .mac
            button("Back", "chevron.backward", isOn: onMac ? state?.canGoBack == true : web.canGoBack) { onMac ? touch(.back) : web.back() }
            button("Forward", "chevron.forward", isOn: onMac ? state?.canGoForward == true : web.canGoForward) { onMac ? touch(.forward) : web.forward() }
            if onMac ? sight.isBusy : web.isLoading { VoiceRing(mode: .working).frame(width: 20, height: 20).frame(width: 48, height: 44).accessibilityLabel("Loading") }
            else { button("Reload", "arrow.clockwise", isOn: true) { onMac ? touch(.reload) : web.reload() } }
            Spacer(minLength: 12)
            if isOnMac { Text("From your Mac").font(.footnote).foregroundStyle(Ink.muted) } else if canUseMac {
                Picker("Shown by", selection: Binding(get: { side ?? .phone }, set: { choose($0) })) { Text("iPhone").tag(Side.phone); Text("Mac").tag(Side.mac) }
                    .pickerStyle(.segmented).frame(width: 150).accessibilityHint("Your Mac shows it as you see it there, with your sign-ins")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
    }

    private func button(_ name: String, _ symbol: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 48, height: 44).contentShape(.rect) }
            .buttonStyle(.plain).foregroundStyle(isOn ? Ink.text : Ink.faint.opacity(0.6)).disabled(!isOn).accessibilityLabel(name)
    }

    private func touch(_ what: Sight.Touch.What) { if sight.touch(what) { link.sayHere() } }

    // MARK: On the phone

    @ViewBuilder private var onPhone: some View {
        WebPageView(view: web.webView).opacity(web.problem == nil ? 1 : 0)
        if let problem = web.problem {
            Says("The page didn’t open", problem) {
                Button("Try Again") { web.reload() }.buttonStyle(WideButton(isMain: true))
                if canUseMac { Button("Show It from Your Mac") { choose(.mac) }.buttonStyle(WideButton()) }
            }
        } else if web.asksSignIn, canUseMac, !signsInHere, choseHere || !web.macHasSignIns {
            hint("Signed in on your Mac?", "Show It from Your Mac", { choose(.mac) }) { signsInHere = true }
        }
    }

    // MARK: From the Mac

    @ViewBuilder private var onMac: some View {
        let state = sight.state
        if isOnMac, !canUseMac {
            Says("Your Mac needs an update", "This page is on your Mac. Update Shannon there to see it here.") {}
        } else if let problem = state?.problem {
            Says("The page didn’t open", problem) {
                if Sight.isOnMac(opened.address) == false || opened.address.hasPrefix("http") { Button("Try Again") { again() }.buttonStyle(WideButton(isMain: true)) }
                if !isOnMac { Button("Show It on This iPhone") { choose(.phone) }.buttonStyle(WideButton()) }
            }
        } else if let drawn = sight.drawn {
            SightView(drawn: drawn, place: state?.place) { x, y in touch(.tap(x: x, y: y)) }
            if link.reach == .silent { notice("Your Mac isn’t answering") }
            else if state?.isInField == true { if isOnMac { notice("Typing works on your Mac only") } else { hint("Want to type?", "Show It on This iPhone", { choose(.phone) }) } }
            else if let state, let now = URL(string: state.address), let first = URL(string: opened.address), Sight.isSignIn(now, title: state.title, from: first) {
                notice("You’re not signed in here on your Mac. Sign in once in Shannon there, or switch to iPhone.")
            }
        } else {
            VStack(spacing: 18) {
                if opened.picture != nil {
                    MadePicture(link: link, key: opened.picture, symbol: opened.symbol).clipShape(.rect(cornerRadius: 20, style: .continuous)).opacity(0.6).frame(maxWidth: 560)
                }
                VoiceRing(mode: .working).frame(width: 44, height: 44)
                Text(link.reach == .silent ? "Your Mac isn’t answering" : "Your Mac is opening it").font(.subheadline.weight(.medium)).foregroundStyle(Ink.muted)
                if link.reach == .silent, !isOnMac { Button("Show It on This iPhone") { choose(.phone) }.buttonStyle(WideButton()).frame(maxWidth: 320) }
            }
            .padding(24)
        }
    }

    /// Opened anew: what stopped it may be over.
    private func again() {
        sight.open(opened.address, chat: opened.chat, size: size, isWide: isWide)
        link.sayHere()
    }

    private func notice(_ words: String) -> some View {
        Text(words).font(.subheadline).multilineTextAlignment(.leading).padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.sheet)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.edge))
            .padding(12).frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func hint(_ words: String, _ button: String, _ action: @escaping () -> Void, close: (() -> Void)? = nil) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(words).font(.subheadline).foregroundStyle(Ink.muted)
                Button(button, action: action).font(.subheadline.weight(.semibold)).frame(minHeight: 32)
            }
            Spacer(minLength: 0)
            if let close { Button("Not now", systemImage: "xmark", action: close).labelStyle(.iconOnly).foregroundStyle(Ink.muted).frame(width: 44, height: 44) }
        }
        .buttonStyle(.plain)
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.sheet)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.edge))
        .frame(maxWidth: 520).padding(12).frame(maxHeight: .infinity, alignment: .bottom)
    }
}

#if DEBUG
/// What a script does here in the Simulator, which has no finger: the lines of the file SHANNON_DO names, "1 page <address> [chat]",
/// "2 tap 40 80", each with another number before it.
@MainActor @Observable
final class Tried {
    static let shared = Tried()
    var said = ""

    static func follow(_ way: Way, _ link: MacLink) async {
        guard let path = ProcessInfo.processInfo.environment["SHANNON_DO"] else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
            guard let new = try? String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), new != shared.said else { continue }
            shared.said = new
            let words = new.split(separator: " ").map(String.init)
            guard words.count > 1 else { continue }
            if words[1] == "page", words.count > 2 { way.shown = .page(Opened(words[2], chat: words.count > 3 ? UUID(uuidString: words[3]) : way.path.last)) }
            if words[1] == "fold", words.count > 2 { link.folds.toggle(words[2], onMac: link.list?.folds[words[2]] ?? false) }
            if words[1] == "place", words.count > 2, let place = Place(rawValue: words[2]) { way.home(); way.place = place }
            if words[1] == "card", words.count > 2 { NotificationCenter.default.post(name: .init("tried.card"), object: UUID(uuidString: words[2])) }
            if words[1] == "asks", words.count > 2, let id = UUID(uuidString: words[2]) { link.pretend(id, asks: true) }
            if words[1] == "done", words.count > 2, let id = UUID(uuidString: words[2]) { link.pretend(id, asks: false) }
            if words[1] == "all" { way.home(); way.showsAll = true }
            if words[1] == "news", words.count > 2 { NotificationCenter.default.post(name: .init("tried.news"), object: words[2]) }
            if words[1] == "profile" { UserDefaults.standard.set(words.count > 2 ? words[2] : "", forKey: "profile") }
            if words[1] == "answer", words.count > 3, let id = UUID(uuidString: words[2]), let question = link.list?.chats.first(where: { $0.id == id })?.question, let option = question.options.first(where: { String($0.id) == words[3] }) {
                link.give(.pick(chat: id, question: question.id, option: option.id, label: option.label))
            }
            if words[1] == "start", words.count > 2 { link.give(.start(project: link.list?.projects.first?.id, profile: nil, ai: "claude", words.dropFirst(2).joined(separator: " "), photos: [])) }
            // What NewsService makes of iCloud's notification, which doesn't come in the Simulator: in three seconds, for when the app is away.
            if words[1] == "note", words.count > 3, let id = UUID(uuidString: words[3]), let list = link.list, let chat = list.chats.first(where: { $0.id == id }) {
                let content = UNMutableNotificationContent()
                content.categoryIdentifier = (words[2] == "done" ? CloudRoad.Kind.done : .needsYou).rawValue
                await News(words[2] == "done", chat, in: list).put(in: content, hides: words.count > 4)
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)))
            }
            if words[1] == "back" { way.home() }
            if words[1] == "disconnect" { link.disconnect() }
            if words[1] == "link", words.count > 2, let url = URL(string: words[2]) { _ = way.open(url) }
            if words[1] == "chat", words.count > 2, let id = UUID(uuidString: words[2]) { way.go(to: id) }
        }
    }
}
#endif
