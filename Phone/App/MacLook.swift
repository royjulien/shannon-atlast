import SwiftUI

/// Light, dark, as the iPhone is, or as Shannon is on your Mac.
enum Look: String, CaseIterable {
    case mac, automatic, light, dark
    var name: String { switch self { case .mac: "My Mac"; case .automatic: "iPhone"; case .light: "Light"; case .dark: "Dark" } }
    /// A Mac that doesn't say (an older Shannon) leaves it to the iPhone.
    func scheme(_ mac: ChatList.Look?) -> ColorScheme? {
        switch self { case .mac: mac.map { $0.isLight ? .light : .dark }; case .automatic: nil; case .light: .light; case .dark: .dark }
    }
}

/// How big the sidebar's rows are here: as on the Mac, on top of the text size you chose on the iPhone.
struct RowSize: Equatable {
    var scale = 1.0, isCompact = false

    /// A row's name, and its height: never too small for a thumb.
    var text: CGFloat { 17 * scale }
    var small: CGFloat { 15 * scale }
    var circle: CGFloat { 16 * scale }
    var row: CGFloat { max(34, (isCompact ? 36 : 44) * scale) }
    var above: CGFloat { isCompact ? 8 : 16 }

    /// `unit`: how much bigger the iPhone's own text size makes things.
    init(_ look: ChatList.Look?, follows: Bool, unit: CGFloat) {
        if follows, let look { (scale, isCompact) = (min(max(look.scale, 0.7), 1.6), look.isCompact) }
        scale *= unit
    }
}

/// A chat's words, as big as on the Mac: the iPhone's own text size, some steps up or down.
private struct ChatSized: ViewModifier {
    let look: ChatList.Look?
    @AppStorage(MacSize.key) private var follows = true
    @Environment(\.dynamicTypeSize) private var size

    func body(content: Content) -> some View { content.dynamicTypeSize(follows ? MacSize.step(size, by: look?.chatScale ?? 1) : size) }
}

enum MacSize {
    static let key = "sizedAsMac"
    /// What each step makes of the usual 17 points.
    private static let points: [(DynamicTypeSize, Double)] = [(.xSmall, 14), (.small, 15), (.medium, 16), (.large, 17), (.xLarge, 19), (.xxLarge, 21), (.xxxLarge, 23),
                                                             (.accessibility1, 28), (.accessibility2, 33), (.accessibility3, 40), (.accessibility4, 47), (.accessibility5, 53)]

    static func step(_ size: DynamicTypeSize, by scale: Double) -> DynamicTypeSize {
        guard scale != 1, let now = points.first(where: { $0.0 == size })?.1 else { return size }
        return points.min { abs($0.1 - now * scale) < abs($1.1 - now * scale) }?.0 ?? size
    }
}

extension View {
    func sizedAsOnMac(_ look: ChatList.Look?) -> some View { modifier(ChatSized(look: look)) }
}

/// What you folded, kept over a restart.
@MainActor @Observable
final class FoldShelf {
    private(set) var all: Folds = UserDefaults.standard.data(forKey: "folds").flatMap { try? JSONDecoder().decode(Folds.self, from: $0) } ?? Folds()

    func toggle(_ key: String, onMac mac: Bool) { all.toggle(key, onMac: mac); keep() }
    func hear(_ list: ChatList) {
        var new = all
        new.hear(list.folds)
        if new != all { all = new; keep() }
    }
    func clear() { all = Folds(); UserDefaults.standard.removeObject(forKey: "folds") }
    private func keep() { UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: "folds") }
}
