/// The sound when a chat is done or needs you, as picked in Settings. Saved by its name here, so these never change.
public enum BellSound: String, CaseIterable, Identifiable, Sendable {
    case twoNotes, bell, bowl, marimba, thumbPiano, drop, glass, hum, piano, knock, harp
    case musicBox, bird, pop, vibraphone, windChimes, bikeBell, synth, whistle, steelDrum, handDrum

    /// The one it is until you pick another, and for a saved name this version doesn't know.
    public static let standard = twoNotes
    public init(saved: String?) { self = saved.flatMap(Self.init(rawValue:)) ?? Self.standard }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .twoNotes: "Two notes"
        case .bell: "Bell"
        case .bowl: "Bowl"
        case .marimba: "Marimba"
        case .thumbPiano: "Thumb piano"
        case .drop: "Drop"
        case .glass: "Glass"
        case .hum: "Hum"
        case .piano: "Piano"
        case .knock: "Knock"
        case .harp: "Harp"
        case .musicBox: "Music box"
        case .bird: "Bird"
        case .pop: "Pop"
        case .vibraphone: "Vibraphone"
        case .windChimes: "Wind chimes"
        case .bikeBell: "Bike bell"
        case .synth: "Synth"
        case .whistle: "Whistle"
        case .steelDrum: "Steel drum"
        case .handDrum: "Hand drum"
        }
    }

    /// In the app's Resources, side by side: macOS looks for a notification's sound nowhere deeper.
    public var file: String { self == .twoNotes ? "Done.wav" : rawValue.prefix(1).uppercased() + rawValue.dropFirst() + ".wav" }
}
