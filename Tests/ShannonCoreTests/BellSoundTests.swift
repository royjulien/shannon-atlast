import Foundation
import Testing
@testable import ShannonCore

@Suite struct BellSoundTests {
    @Test func whatIsSaved() {
        #expect(BellSound(saved: nil) == .twoNotes)
        #expect(BellSound(saved: "") == .twoNotes)
        #expect(BellSound(saved: "gong") == .twoNotes)
        for sound in BellSound.allCases { #expect(BellSound(saved: sound.rawValue) == sound) }
    }

    /// Each has its file, and each file made for them is one of them. macOS plays its own sound for one over 30 seconds.
    @Test func everySoundHasItsFile() throws {
        let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")
        for sound in BellSound.allCases {
            let file = resources.appending(path: sound == .standard ? sound.file : "Sounds/\(sound.file)")
            let data = try Data(contentsOf: file)
            #expect(data.prefix(4) == Data("RIFF".utf8), "\(sound.file)")
            #expect(data.count > 20_000 && data.count < 30 * 88_200, "\(sound.file)")
        }
        let made = try FileManager.default.contentsOfDirectory(atPath: resources.appending(path: "Sounds").path).filter { $0.hasSuffix(".wav") }
        #expect(Set(made) == Set(BellSound.allCases.filter { $0 != .standard }.map(\.file)))
        #expect(Set(BellSound.allCases.map(\.title)).count == BellSound.allCases.count)
    }
}
