import AppKit
import ShannonCore

/// The sound when a chat is done or needs you: turned on under the circle at the top of the Mac or in Settings, where
/// you pick which one.
@MainActor
enum NewsSound {
    static let key = "newsSound", pickedKey = "newsSoundPicked"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
    static var picked: BellSound { BellSound(saved: UserDefaults.standard.string(forKey: pickedKey)) }
    /// The one that plays, kept until the next: it stops when it's let go.
    private static var playing: NSSound?
    private static var last = Date.distantPast

    /// Several chats done together ring once. `trying`: you just turned it on, or picked it.
    static func play(trying: Bool = false) {
        guard isOn, trying || Date().timeIntervalSince(last) > 2 else { return }
        last = Date()
        let file = picked.file
        let sound = Bundle.main.url(forResource: file, withExtension: nil).flatMap { NSSound(contentsOf: $0, byReference: false) }
        DebugLog.write("news sound \(file)\(sound == nil ? " missing" : "")")
        #if DEBUG
        if BackgroundCopy.on { return } // it's tested while you do something else
        #endif
        playing?.stop()
        playing = sound
        sound?.play()
    }
}
