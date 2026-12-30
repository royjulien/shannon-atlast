import AVFoundation
import SwiftUI

/// One thing your chats made, on the whole screen.
struct ViewerView: View {
    let link: MacLink
    let shown: Way.Shown
    @Environment(Way.self) private var way
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var player = FilmPlayer()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                CircleButton("Close", "xmark") { dismiss() }
                Text(title).fontWeight(.semibold).lineLimit(1).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
                share.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            Spacer(minLength: 0)
            switch shown {
            case .thing(let thing):
                MadePicture(link: link, key: thing.picture, symbol: thing.kind.symbol).clipShape(.rect(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Ink.line)).padding(.horizontal, 20).frame(maxWidth: 720)
                    .onTapGesture { openURL(thing.url) }
            case .video(let video): film(video)
            }
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                if case .thing(let thing) = shown { Button("Open on claude.ai") { openURL(thing.url) }.buttonStyle(WideButton(isMain: true)) }
                // Its room is there from the start, so the picture stays where it is when the film comes.
                if case .video = shown {
                    let isHere = if case .here = link.film.state { true } else { false }
                    FilmControls(player: player).padding(.bottom, 4).opacity(isHere ? 1 : 0).disabled(!isHere).accessibilityHidden(!isHere)
                }
                from
            }
            .padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: 520)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.page.ignoresSafeArea())
        .onAppear { if case .video(let video) = shown { ask(video) } }
        .onDisappear { player.stop(); link.film.stop(); link.sayHereSoon() }
        .onChange(of: link.film.state) { _, state in if case .here(let url) = state { player.open(url) } }
    }

    private func ask(_ video: Places.Video) {
        if link.film.open(video.id) { link.sayHereSoon() }
        if case .here(let url) = link.film.state { player.open(url) }
    }

    @ViewBuilder private func film(_ video: Places.Video) -> some View {
        ZStack {
            if case .here = link.film.state { FilmView(player: player.player).onTapGesture { player.toggle() }.accessibilityHidden(true) } else {
                MadePicture(link: link, key: video.picture, symbol: "film", shape: 16.0 / 9).overlay(.black.opacity(0.45))
                switch link.film.state {
                case .coming(let share):
                    VStack(spacing: 12) {
                        VoiceRing(mode: .working).frame(width: 44, height: 44).environment(\.colorScheme, .dark)
                        Text(link.reach == .silent ? "Your Mac isn’t answering" : share > 0 ? "Coming from your Mac, \(Int(share * 100))%" : "Your Mac is getting it ready").font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(.white)
                    }
                case .trouble(let words, let canRetry):
                    VStack(spacing: 14) {
                        Text(words).foregroundStyle(.white).multilineTextAlignment(.center)
                        if canRetry { Button("Try Again") { ask(video) }.fontWeight(.semibold).foregroundStyle(.black).padding(.horizontal, 20).frame(minHeight: 44).background(Capsule().fill(.white)).buttonStyle(.plain) }
                    }
                    .padding(24)
                default: EmptyView()
                }
            }
        }
        .aspectRatio(player.shape ?? 16.0 / 9, contentMode: .fit)
    }

    private var title: String { switch shown { case .thing(let thing): thing.title; case .video(let video): video.name } }

    @ViewBuilder private var share: some View {
        let label = Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).background(Circle().fill(Ink.raised))
        switch shown {
        case .thing(let thing): ShareLink(item: thing.url) { label }.buttonStyle(.plain).accessibilityLabel("Share")
        case .video: if case .here(let url) = link.film.state { ShareLink(item: url) { label }.buttonStyle(.plain).accessibilityLabel("Share") }
        }
    }

    /// The chat that made it: opens it, if it's still there.
    @ViewBuilder private var from: some View {
        let (chat, open): (String?, UUID?) = switch shown { case .thing(let thing): (thing.chat, thing.open); case .video(let video): (video.chat, video.open) }
        if let chat {
            let words = HStack(spacing: 6) { Text("From").foregroundStyle(Ink.muted); Text(chat).lineLimit(1) }
            if let open, link.list?.chats.contains(where: { $0.id == open }) == true { Button { way.go(to: open) } label: { words }.buttonStyle(WideButton()) } else { words.font(.subheadline).frame(minHeight: 44) }
        }
    }
}

/// Plays one video, and says where it is.
@MainActor @Observable
final class FilmPlayer {
    let player = AVPlayer()
    private(set) var isPlaying = false
    private(set) var length = 0.0
    private(set) var shape: CGFloat?
    var at = 0.0
    /// Your finger is on the slider.
    var isSeeking = false
    @ObservationIgnored private var watch: Any?
    @ObservationIgnored private var url: URL?

    func open(_ new: URL) {
        guard new != url else { return }
        url = new
        // You pressed play: it's heard with the ring switch off too.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        let asset = AVURLAsset(url: new)
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        Task {
            length = (try? await asset.load(.duration).seconds) ?? 0
            if let track = try? await asset.loadTracks(withMediaType: .video).first, let (size, turn) = try? await track.load(.naturalSize, .preferredTransform) {
                let real = size.applying(turn)
                if real.height != 0 { shape = min(max(abs(real.width / real.height), 0.5), 3) }
            }
        }
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.isSeeking { self.at = time.seconds }
                self.isPlaying = self.player.timeControlStatus != .paused
            }
        }
        play()
    }

    func toggle() { isPlaying ? pause() : play() }
    func play() {
        if length > 0, at >= length - 0.2 { seek(0) }
        player.play()
        isPlaying = true
    }
    func pause() { player.pause(); isPlaying = false }
    func seek(_ to: Double) { at = to; player.seek(to: CMTime(seconds: to, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }

    func stop() {
        pause()
        if let watch { player.removeTimeObserver(watch) }
        watch = nil
        player.replaceCurrentItem(with: nil)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

private struct FilmControls: View {
    @Bindable var player: FilmPlayer
    var body: some View {
        HStack(spacing: 14) {
            Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }.labelStyle(.iconOnly)
                .font(.system(size: 18)).foregroundStyle(Ink.mainInk).frame(width: 44, height: 44).background(Circle().fill(Ink.main)).buttonStyle(.plain)
            VStack(spacing: 2) {
                Slider(value: Binding(get: { min(player.at, max(player.length, 0.1)) }, set: { player.seek($0) }), in: 0...max(player.length, 0.1)) { player.isSeeking = $0 }
                    .tint(Ink.main).accessibilityLabel("Place in the video").accessibilityValue("\(player.at.clock) of \(player.length.clock)")
                HStack { Text(player.at.clock); Spacer(); Text(player.length.clock) }.font(.footnote.monospacedDigit()).foregroundStyle(Ink.muted).accessibilityHidden(true)
            }
        }
    }
}

private struct FilmView: UIViewRepresentable {
    let player: AVPlayer
    final class Screen: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self } }
    func makeUIView(context: Context) -> Screen { let view = Screen(); (view.layer as? AVPlayerLayer)?.player = player; return view }
    func updateUIView(_ view: Screen, context: Context) {}
}
