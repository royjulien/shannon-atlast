import SwiftUI
import WebKit

// Sound, Chrome's way: a speaker in the tab while it plays sound (click it to mute the tab), and a player in
// the toolbar for whatever plays in any tab, so a video in a tab you've left can still be paused from
// anywhere. WebKit says when a page starts or stops making sound (`_isPlayingAudio`) and can mute a page
// (`_setPageMuted:`); each is used only if this WebKit has it.

/// Where a tab's media is: only for a page that has made sound (a muted background video on a landing page
/// isn't something you play).
enum TabMedia: Equatable { case none, playing, paused }

/// Watches one tab's web view for sound.
@MainActor
final class SoundWatch: NSObject {
    private weak var tab: BrowserTab?
    private let webView: WKWebView
    private static let playing = "_isPlayingAudio"
    private static let setMuted = NSSelectorFromString("_setPageMuted:")
    private static let playMedia = NSSelectorFromString("_playPredominantOrNowPlayingMediaSession:")

    init?(_ tab: BrowserTab) {
        guard tab.webView.responds(to: NSSelectorFromString(Self.playing)) else { return nil }
        self.tab = tab
        webView = tab.webView
        super.init()
        webView.addObserver(self, forKeyPath: Self.playing, options: [.new], context: nil)
    }

    isolated deinit { webView.removeObserver(self, forKeyPath: Self.playing) }

    override nonisolated func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                           change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        // WebKit reports it on the main thread.
        MainActor.assumeIsolated { soundChanged() }
    }

    private func soundChanged() {
        guard let tab else { return }
        let playing = (webView.value(forKey: Self.playing) as? Bool) ?? false
        if tab.playingSound != playing { tab.playingSound = playing }
        if playing { tab.media = .playing }
        refresh()
    }

    /// Asks the page where its media is: paused, still playing (silent or muted), or gone (a new page).
    func refresh() {
        webView.requestMediaPlaybackState { [weak self] state in
            MainActor.assumeIsolated {
                guard let tab = self?.tab, tab.media != .none || tab.playingSound else { return }
                let media: TabMedia = switch state {
                case .playing: .playing
                case .paused, .suspended: .paused
                default: .none
                }
                if tab.media != media { tab.media = media }
            }
        }
    }

    var canMute: Bool { webView.responds(to: Self.setMuted) }

    func mute(_ on: Bool) {
        guard let tab, canMute else { return }
        // Keeps whatever else is muted (a camera or microphone the page uses): only the sound changes.
        let current = (webView.value(forKey: "_mediaMutedState") as? UInt) ?? 0
        typealias Setter = @convention(c) (AnyObject, Selector, UInt) -> Void
        unsafeBitCast(webView.method(for: Self.setMuted), to: Setter.self)(webView, Self.setMuted, on ? current | 1 : current & ~1)
        tab.muted = on
    }

    func pause() {
        webView.pauseAllMediaPlayback { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
    }

    /// Plays again what was paused: what WebKit takes for the page's main media, else the page's own media
    /// that had started.
    func play() {
        if webView.responds(to: Self.playMedia) {
            typealias Player = @convention(c) (AnyObject, Selector, @escaping @convention(block) (Bool) -> Void) -> Void
            unsafeBitCast(webView.method(for: Self.playMedia), to: Player.self)(webView, Self.playMedia) { [weak self] played in
                MainActor.assumeIsolated { played ? self?.refresh() : self?.playByScript() }
            }
        } else {
            playByScript()
        }
    }

    private func playByScript() {
        webView.callAsyncJavaScript("""
            for (const m of document.querySelectorAll('video, audio')) {
              if (m.paused && m.currentTime > 0 && !m.ended) { await m.play(); return; }
            }
            """, arguments: [:], in: nil, in: .defaultClient) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }
}

extension Atlast {
    /// A video keeps answering the Mac's play/pause key, and stays in Control Center's Now Playing, after you
    /// switch to another tab, as in Chrome. WebKit lets go of a video once its page is out of sight, which
    /// left a show playing in a tab you'd left with no key or control that could stop it.
    static func mediaLikeChrome(_ preferences: WKPreferences) {
        if preferences.responds(to: NSSelectorFromString("_setRequiresPageVisibilityForVideoToBeNowPlayingForTesting:")) {
            preferences.setValue(false, forKey: "requiresPageVisibilityForVideoToBeNowPlayingForTesting")
        }
    }
}

extension BrowserTab {
    /// The speaker shows while it plays sound, and stays crossed out while it's muted.
    var showsSound: Bool { playingSound || muted }

    func toggleMuted() { soundWatch?.mute(!muted) }
    func pauseMedia() { soundWatch?.pause() }
    func playMedia() { soundWatch?.play() }
}

extension Browser {
    /// Every tab with something you could play or pause, yours (every profile) and Claude's.
    var mediaTabs: [BrowserTab] {
        (tabLists.flatMap(\.tabs) + sessions.flatMap(\.tabs)).filter { $0.media != .none }
    }

    /// Goes to a tab wherever it is: one of yours, in its profile's window, or one of Claude's.
    func goTo(_ tab: BrowserTab) {
        if sessions.contains(where: { $0.tabs.contains { $0.id == tab.id } }) {
            focusClaudeTab(tab)
        } else {
            reveal(tab)
        }
    }
}

// MARK: - In the tab

/// The tab's speaker: there while it plays sound; click to mute or unmute the tab.
struct TabSoundButton: View {
    let tab: BrowserTab
    var size: CGFloat = 11

    var body: some View {
        Button { tab.toggleMuted() } label: {
            Image(systemName: tab.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: size))
                .frame(width: size + 9, height: size + 9)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(tab.muted ? "Unmute this tab" : "Mute this tab")
        .accessibilityLabel(tab.muted ? "Unmute tab" : "Mute tab")
        .transition(.opacity)
    }
}

// MARK: - In the toolbar

/// Shown while any tab has something playing or paused: what's playing, with play or pause, mute, and the
/// way back to its tab.
struct MediaButton: View {
    @Environment(Browser.self) private var browser
    @State private var open = false

    var body: some View {
        let tabs = browser.mediaTabs
        if !tabs.isEmpty {
            let playing = tabs.contains { $0.media == .playing }
            LookIcon(playing ? "play.square.stack.fill" : "play.square.stack", playing ? "What's playing" : "Paused media",
                     tint: playing ? Look.done : nil) { open.toggle() }
                .popover(isPresented: $open, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(tabs) { tab in
                            MediaRow(tab: tab) { open = false; browser.goTo(tab) }
                        }
                    }
                    .padding(8)
                    .frame(width: 320)
                    .environment(browser)
                }
        }
    }
}

private struct MediaRow: View {
    let tab: BrowserTab
    let show: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Favicon(url: tab.address, title: tab.displayTitle).frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.displayTitle).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(tab.address?.host() ?? "").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            LookIcon(tab.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", tab.muted ? "Unmute" : "Mute", size: 12) {
                tab.toggleMuted()
            }
            LookIcon(tab.media == .playing ? "pause.fill" : "play.fill", tab.media == .playing ? "Pause" : "Play", size: 13) {
                tab.media == .playing ? tab.pauseMedia() : tab.playMedia()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(hovering ? 0.06 : 0)))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture(perform: show)
        .help("Go to this tab")
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Go to tab", show)
    }
}
