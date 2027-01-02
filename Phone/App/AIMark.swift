import SwiftUI

/// An AI's own mark, in its color, or the text's for those that have none: as on the Mac.
struct AIMark: View {
    let ai: String
    let size: CGFloat

    private static let paths: [String: Path] = [
        "claude": SVGPath.parse(AIMarkPaths.claude), "openai": SVGPath.parse(AIMarkPaths.openai),
        "grok": SVGPath.parse(AIMarkPaths.grok), "antigravity": SVGPath.parse(AIMarkPaths.antigravity),
        "google": SVGPath.parse(AIMarkPaths.google),
    ]
    static func knows(_ ai: String) -> Bool { paths[ai] != nil }

    private var color: Color {
        switch ai { case "claude": Ink.pair(0xD97757, 0xD97757); case "antigravity", "google": Ink.pair(0x4285F4, 0x4285F4); default: Ink.text }
    }

    var body: some View {
        Shaped(path: Self.paths[ai] ?? Path()).fill(color, style: FillStyle(eoFill: true)).frame(width: size, height: size).accessibilityHidden(true)
    }

    /// Drawn on a square of 24.
    private struct Shaped: Shape {
        let path: Path
        func path(in rect: CGRect) -> Path {
            let scale = min(rect.width, rect.height) / 24
            return path.applying(CGAffineTransform(translationX: rect.midX - 12 * scale, y: rect.midY - 12 * scale).scaledBy(x: scale, y: scale))
        }
    }
}

/// A chat's circle, with its AI's mark in it when that's not the one new chats start with. It's bigger then, and takes
/// the same room, so the names stay in line.
struct ChatCircle: View {
    let state: ChatState
    var ai: String?
    var runsOn = false
    var size: CGFloat = 16

    init(_ chat: ChatList.Chat, in list: ChatList?, as now: ChatState? = nil, size: CGFloat = 16) {
        state = now ?? chat.state
        ai = chat.ai != list?.usualAI && AIMark.knows(chat.ai) ? chat.ai : nil
        runsOn = chat.runsOn == true
        self.size = size
    }
    init(_ state: ChatState, size: CGFloat = 16) { self.state = state; self.size = size }

    var body: some View {
        let side = ai == nil ? size : size * 26 / 14
        VoiceRing(state, turning: runsOn, hollow: ai != nil).frame(width: side, height: side)
            .background { if let ai { AIMark(ai: ai, size: size * 11 / 14) } }
            .frame(width: size, height: size)
    }
}
