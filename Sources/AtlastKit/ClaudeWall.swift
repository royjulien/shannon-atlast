import SwiftUI
import WebKit

// A chat's tabs all at once, and what sits on a page that's Claude's.

/// Every tab of a chat, side by side in the page's place, each as it is now. A click watches one.
struct ClaudeWall: View {
    let session: Session
    @Environment(Browser.self) private var browser
    @State private var pictures = ClaudePictures()
    @State private var width: CGFloat = 800

    var body: some View {
        let tabs = browser.claudeTabs(of: session), done = session.isDone
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 10) { heading(tabs.count, done).fixedSize(); Spacer(minLength: 20); actions(done) }
                    VStack(alignment: .leading, spacing: 12) { heading(tabs.count, done); HStack(spacing: 8) { actions(done) } }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: width >= 1000 ? 240 : 200), spacing: 18, alignment: .top)], alignment: .leading, spacing: 24) {
                    ForEach(tabs) { ClaudeTile(tab: $0, session: session, picture: pictures.images[$0.id]) }
                }
            }
            .padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 140) // the message field's
        }
        .scrollIndicators(.automatic)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: session.id) { await pictures.follow { browser.claudeTabs(of: session) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(session.who)’s tabs, \(session.title)")
    }

    private func heading(_ count: Int, _ done: Bool) -> some View {
        let these = count == 1 ? "1 tab" : "\(count) tabs"
        let title = session.paused ? "You paused \(session.who) in \(these)" : done ? "\(session.who) is done with \(count == 1 ? "this tab" : "these \(these)")" : "\(session.who) is using \(these)"
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                AIMarkView(ai: session.ai, size: 20)
                Text(title).title().foregroundStyle(.look(Look.text)).lineLimit(1)
            }
            Text("For “\(session.title)”. Click one to \(done ? "open" : "watch") it.").font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1)
        }
    }

    @ViewBuilder private func actions(_ done: Bool) -> some View {
        // Paused stays paused, whatever it does next: the way out is always here.
        if session.paused || !done { Button(session.paused ? "Go on" : "Pause all") { session.paused.toggle() }.buttonStyle(.look) }
        if done {
            Button("Keep them") { browser.keepTabs(of: session) }.buttonStyle(.look)
            Button("Close them") { browser.closeClaudeTabs(of: session) }.buttonStyle(.look)
        }
        Button("Back to your page") { browser.seen = nil }.buttonStyle(.look)
    }
}

private struct ClaudeTile: View {
    let tab: BrowserTab
    let session: Session
    let picture: NSImage?
    @Environment(Browser.self) private var browser
    @State private var hovering = false

    var body: some View {
        let doing = session.doing(in: tab)
        let line = session.isDone ? "Done" : doing ?? tab.site
        Button { browser.focusClaudeTab(tab) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Color.look(Look.raised)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .overlay(alignment: .top) {
                        if let picture { Image(nsImage: picture).resizable().interpolation(.high).aspectRatio(contentMode: .fill) }
                        else { Favicon(url: tab.address, title: tab.displayTitle).scaleEffect(1.6).frame(maxHeight: .infinity) }
                    }
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(.look(hovering ? Look.text : Look.hairline), lineWidth: hovering ? 2 : 1)
                    }
                HStack(alignment: .top, spacing: 9) {
                    Favicon(url: tab.address, title: tab.displayTitle)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tab.displayTitle).font(Look.bodyStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
                        HStack(spacing: 8) {
                            if doing != nil { VoiceRing(mode: session.ring).frame(width: 14, height: 14) }
                            else if session.isDone { Image(systemName: "checkmark").font(.system(size: 12, weight: .medium)).foregroundStyle(.look(Look.muted)) }
                            Text(line).font(Look.body).foregroundStyle(.look(Look.muted)).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu { ClaudeTabMenu(tab: tab) }
        .accessibilityLabel("\(tab.displayTitle). \(line)")
    }
}

/// Pictures of a chat's pages while they're all on show, one page after another, over and over. The pages keep
/// running where they are (Offscreen): nothing about them changes.
@MainActor @Observable
final class ClaudePictures {
    private(set) var images: [BrowserTab.ID: NSImage] = [:]

    func follow(_ tabs: @escaping () -> [BrowserTab]) async {
        while !Task.isCancelled {
            for tab in tabs() where !Task.isCancelled && tab.address != nil {
                // A resting page stays as it is.
                if tab.webView.superview == nil, images[tab.id] != nil { continue }
                if let image = await Self.picture(of: tab) { images[tab.id] = image }
                try? await Task.sleep(for: .milliseconds(120))
            }
            try? await Task.sleep(for: .milliseconds(700))
        }
    }

    private static func picture(of tab: BrowserTab) async -> NSImage? {
        // A resting page (its chat is idle) isn't in a window, and has nothing to draw: in for the picture, then out.
        let rested = tab.webView.superview == nil
        if rested { Offscreen.park(tab.webView); try? await Task.sleep(for: .milliseconds(250)) }
        defer { if rested, Offscreen.isResting(tab.webView), Offscreen.isParked(tab.webView) { tab.webView.removeFromSuperview() } }
        let setup = WKSnapshotConfiguration()
        setup.snapshotWidth = 520
        setup.afterScreenUpdates = false
        return try? await tab.webView.takeSnapshot(configuration: setup)
    }
}

/// In a chat whose Claude uses the browser: how many tabs, and all of them at once. Your page stays where it is.
struct ClaudeTabsCard: View {
    @Environment(Browser.self) private var browser
    let chat: UUID
    let scale: CGFloat
    @State private var hovering = false

    var body: some View {
        if let session = browser.claudeGroup(ofChat: chat) {
            let tabs = browser.claudeTabs(of: session)
            let shown = browser.seen == session.id
            Button { if shown { browser.seen = nil } else { browser.see(session) } } label: {
                HStack(spacing: 10) {
                    HStack(spacing: 3) { ForEach(tabs.prefix(3)) { Favicon(url: $0.address, title: $0.displayTitle) } }.environment(\.interfaceScale, scale)
                    Text((session.isDone ? "Used " : "Using ") + (tabs.count == 1 ? "1 tab" : "\(tabs.count) tabs"))
                        .font(.system(size: 13 * scale, weight: .semibold)).foregroundStyle(.look(Look.text))
                    Spacer(minLength: 8)
                    Text(shown ? "Go back" : tabs.count == 1 ? "See it" : "See them all").font(.system(size: 13 * scale)).foregroundStyle(.look(Look.muted))
                    Image(systemName: "chevron.right").font(.system(size: 11 * scale, weight: .semibold)).foregroundStyle(.look(Look.text))
                }
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 44 * scale)
                .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.look(hovering ? Look.on : Look.raised)))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .onHover { hovering = $0 }
        }
    }
}

// MARK: - On the page

/// What sits on the page over the message field: which of Claude's tabs you watch, with taking it over and going back
/// to all of them; or on a page a chat opened for you, which chat, and the way back to what you were doing.
struct PagePill: View {
    @Environment(Browser.self) private var browser

    /// Whether there's one now.
    static func shows(in browser: Browser) -> Bool {
        browser.seen == nil && (browser.focusedClaudeTab != nil || browser.currentProfile.selectedTab?.opener != nil)
    }

    var body: some View {
        if browser.seen == nil {
            if let tab = browser.focusedClaudeTab, let session = browser.session(owning: tab) {
                let count = browser.claudeTabs(of: session).count
                SayPill {
                    AIRing(session: session).padding(.leading, session.ai == nil ? 0 : -8).padding(.trailing, session.ai == nil ? 0 : -4)
                    Text(session.isDone ? "\(session.who) is done here" : session.doing(in: tab) ?? "\(session.who) is in another tab").lineLimit(1).truncationMode(.tail)
                } buttons: {
                    Button("Take over") { browser.takeOver(tab) }.buttonStyle(.look(.plain, height: Look.target)).help("Make it your own tab. \(session.who) can’t use it any more.")
                    Button(count > 1 ? "See all \(count)" : "Back to your page") { if count > 1 { browser.see(session) } else { browser.focusedClaudeTabID = nil } }
                        .buttonStyle(.look(.quiet, height: Look.target))
                }
            } else if browser.focusedClaudeTab == nil, let tab = browser.currentProfile.selectedTab, let opener = tab.opener {
                SayPill {
                    LookDot(Look.needsYou)
                    Text("Opened by “\(opener.title)”").lineLimit(1).truncationMode(.middle)
                } buttons: {
                    Button("Open chat") { opener.showChat() }.buttonStyle(.look(.plain, height: Look.target))
                        .help("Go to “\(opener.title)”" + (opener.project.map { " in \($0)" } ?? ""))
                    if opener.goBack != nil {
                        Button("Go back") { browser.leave(openedPage: tab) }.buttonStyle(.look(.quiet, height: Look.target))
                            .help("Back to what you were doing; this page stays open in its tab")
                    }
                }
            }
        }
    }
}

/// Words and buttons in a pill that floats on the page.
public struct SayPill<Words: View, Buttons: View>: View {
    @ViewBuilder let words: Words
    @ViewBuilder let buttons: Buttons
    public init(@ViewBuilder words: () -> Words, @ViewBuilder buttons: () -> Buttons) { self.words = words(); self.buttons = buttons() }

    public var body: some View {
        HStack(spacing: 10) {
            words.font(Look.body).foregroundStyle(.look(Look.text))
            HStack(spacing: 2) { buttons }.fixedSize()
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(height: 36)
        .background(Capsule().fill(.look(Look.card)).shadow(color: .black.opacity(0.35), radius: 25, y: 12))
        .overlay(Capsule().strokeBorder(.look(Look.fieldEdge)))
        .accessibilityElement(children: .contain)
    }
}
