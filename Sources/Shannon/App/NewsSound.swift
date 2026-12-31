import AppKit

/// The soft sound when a chat is done, turned on with the bell in the list of news.
@MainActor
enum NewsSound {
    static let key = "newsSound", file = "Done.wav"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
    private static let sound = Bundle.main.url(forResource: file, withExtension: nil).flatMap { NSSound(contentsOf: $0, byReference: false) }
    private static var last = Date.distantPast

    /// Several chats done together ring once. `trying`: you just turned it on.
    static func play(trying: Bool = false) {
        guard isOn, trying || Date().timeIntervalSince(last) > 2 else { return }
        last = Date()
        DebugLog.write("news sound\(sound == nil ? " missing" : "")")
        #if DEBUG
        if BackgroundCopy.on { return } // it's tested while you do something else
        #endif
        sound?.stop()
        sound?.play()
    }
}
