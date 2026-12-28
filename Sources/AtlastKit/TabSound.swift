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
        if playing { tab.media = .playing } else { GameSounds.shared.refresh(webView) }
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

    /// Goes up at each press: only the last one counts.
    private var asked = 0

    /// The site's own player first (PlayerAnswers), so it knows; then whatever still plays.
    func pause() {
        asked += 1
        Task { [weak self, webView, asked] in
            if await PlayerAnswers.tell(webView, play: false) == .told { try? await Task.sleep(for: .milliseconds(PlayerAnswers.toldWait)) }
            guard self?.asked == asked else { return }
            await webView.pauseAllMediaPlayback()
            self?.refresh()
        }
    }

    /// Plays again what was paused: what WebKit takes for the page's main media, else the page's own media
    /// that had started.
    func play() {
        asked += 1
        Task { [weak self, webView, asked] in
            switch await PlayerAnswers.tell(webView, play: true) {
            case .restarted: self?.refresh(); return
            case .noWay: break
            case .told:
                try? await Task.sleep(for: .milliseconds(PlayerAnswers.toldWait))
                if await webView.requestMediaPlaybackState() == .playing { self?.refresh(); return }
            }
            guard self?.asked == asked else { return }
            self?.playAnyway()
        }
    }

    private func playAnyway() {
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
        preferences.setPrivate("requiresPageVisibilityForVideoToBeNowPlayingForTesting", false)
    }
}

extension BrowserTab {
    /// The speaker shows while it plays sound, and stays crossed out while it's muted.
    var showsSound: Bool { playingSound || muted }

    /// It runs, but its site turned its sound off, or it has none: nothing is heard, and not because of you.
    var isSoundless: Bool { media == .playing && !playingSound && !muted }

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
    var body: some View {
        LookIcon(tab.muted ? "speaker.slash" : "speaker.wave.2", tab.muted ? "Unmute this tab" : "Mute this tab", size: 12) { tab.toggleMuted() }
    }
}

// MARK: - By the address

/// Shown while any tab has something playing or paused: what's playing, with play or pause, mute, and the
/// way back to its tab.
struct MediaButton: View {
    @Environment(Browser.self) private var browser
    @State private var open = false

    var body: some View {
        let tabs = browser.mediaTabs
        if !tabs.isEmpty {
            // Green only for what you hear: a film can run without its sound.
            let heard = tabs.contains { $0.media == .playing && $0.playingSound }, playing = heard || tabs.contains { $0.media == .playing }
            LookIcon(playing ? "play.square.stack.fill" : "play.square.stack", heard ? "What’s playing" : playing ? "Playing without sound" : "Paused",
                     size: 15, tint: heard ? Look.done : nil, lit: open) { open.toggle() }
                .pops($open, width: 300, align: .trailing) { MediaList { open = false } }
        }
    }
}

private struct MediaList: View {
    let close: () -> Void
    @Environment(Browser.self) private var browser

    var body: some View {
        ForEach(browser.mediaTabs) { tab in MediaRow(tab: tab) { close(); browser.goTo(tab) } }
        // The last one stopped, or its tab closed: nothing left to show.
        if browser.mediaTabs.isEmpty { Text("Nothing is playing").font(Look.body).foregroundStyle(.look(Look.muted)).padding(12).onAppear(perform: close) }
    }
}

private struct MediaRow: View {
    let tab: BrowserTab
    let show: () -> Void

    var body: some View {
        let playing = tab.media == .playing
        HStack(spacing: 2) {
            LookMenuRow(tab.displayTitle, detail: tab.media == .paused ? "Paused" : tab.isSoundless ? "Playing without sound" : tab.site, height: 48) {
                Favicon(url: tab.address, title: tab.displayTitle).scaleEffect(26.0 / 16).frame(width: 26, height: 26)
            } action: { show() }
                .help("Go to this tab")
            LookIcon(tab.muted ? "speaker.slash" : tab.isSoundless ? "speaker" : "speaker.wave.2", tab.muted ? "Unmute" : "Mute", size: 13) { tab.toggleMuted() }
            LookIcon(playing ? "pause.fill" : "play.fill", playing ? "Pause" : "Play", size: 13) { playing ? tab.pauseMedia() : tab.playMedia() }
                .padding(.trailing, 6)
        }
    }
}
