import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// The message field's look, the same in the chat and floating on a page: one rounded box, a + for files
/// on the left, the microphone and the send button on the right, the text centered on their line.
enum Composer {
    /// The buttons' height, which a one-line message sits in the middle of.
    static let row: CGFloat = 30
    static let radius: CGFloat = Look.large
    static let fill = Look.field
    static let edge = Look.fieldEdge
    /// While Claude wants to do something.
    static let instead = "Or say what to do instead…"
    static let placeholder = "Ask Claude a question or start a task…"

    /// What to put above and below the text so that one line is as tall as the buttons.
    static func inset(_ font: NSFont) -> CGFloat {
        max(0, (row - NSLayoutManager().defaultLineHeight(for: font)) / 2)
    }
}

/// A plain icon in the message field.
struct ComposerIcon: View {
    let symbol: String
    let help: String
    var size: CGFloat = 15
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(Color(enabled ? Theme.text : Theme.textFaint))
                .frame(width: Composer.row, height: Composer.row)
                .background(Circle().fill(Color.primary.opacity(hovering && enabled ? 0.08 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.pointer)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Speak instead of typing: the Mac's own dictation, into the field.
struct DictationButton: View {
    let focus: () -> Void

    var body: some View {
        ComposerIcon(symbol: "mic", help: "Dictate") {
            focus()
            // Once the field has the keyboard: dictation types where the cursor is.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil) }
        }
    }
}

struct SendButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(nsColor: .textBackgroundColor))
                .frame(width: Composer.row, height: Composer.row)
                .background(Circle().fill(Color(Theme.text)))
        }
        .buttonStyle(.pointer)
        .help("Send (⏎)")
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

/// While Claude works: the square that stops it, drawn in moving lines as the O beside the chat's name is.
struct StopButton: View {
    let doing: String
    let stop: () -> Void

    var body: some View {
        Button(action: stop) {
            VoiceSquare()
                .frame(width: 16, height: 16)
                .frame(width: Composer.row, height: Composer.row)
                .contentShape(Circle())
        }
        .buttonStyle(.pointer)
        .help("\(doing)\nClick to stop Claude (esc)")
        .accessibilityLabel("Claude is working. Stop")
    }
}

/// The field's box, the same everywhere; over a page it casts a shadow.
struct ComposerBox: ViewModifier {
    var floats = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Composer.radius, style: .continuous)
        content.background(shape.fill(Color(Composer.fill)).shadow(color: .black.opacity(floats ? 0.28 : 0), radius: 16, y: 8))
            .overlay(shape.strokeBorder(Color(Composer.edge)))
    }
}
