import Foundation
import ShannonCore

extension MissedMessage {
    /// Adds it to `messages.log`, beside the records of hangs. Kept short: it starts over at 200 KB.
    static func note(_ ai: AIProvider, returns: Int, pasted: Int, taken: Int?, screen: [String]) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let text = line(ai, version: version, returns: returns, pasted: pasted, taken: taken, screen: screen)
        DispatchQueue.global(qos: .utility).async {
            let file = HangRecorder.folder.appendingPathComponent("messages.log")
            try? FileManager.default.createDirectory(at: HangRecorder.folder, withIntermediateDirectories: true)
            var log = (try? Data(contentsOf: file)) ?? Data()
            if log.count > 200_000 { log = Data() }
            try? (log + Data(text.utf8)).write(to: file, options: .atomic)
        }
    }
}
