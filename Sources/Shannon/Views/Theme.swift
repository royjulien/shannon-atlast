import AppKit
import SwiftUI
import AtlastKit

/// The chat's side of the app's look: Look's colors under the names the terminal and the chat use, and
/// text that zooms with the terminal. Dark or light follows the Mac unless you pick one in Settings.
enum Theme {
    /// The window's backdrop, behind the sidebar and the card.
    static let chrome = Look.chrome
    /// The card the terminal and the chat sit on, and behind the terminal text.
    static let terminal = Look.card
    /// A row or box raised from what it sits on: the pane you're in, a message, a step.
    static let raised = Look.raised
    static let raisedHover = Look.on
    static let hairline = Look.hairline

    static let text = Look.text
    /// Secondary text: inactive names, details.
    static let textMuted = Look.muted
    /// Tertiary text: folders, times, hints.
    static let textFaint = Look.faint
    /// The dot of a session with nothing going on.
    static let dot = Look.quiet

    /// The cursor, switches and what's picked (Settings → Appearance). Plain, the text's own color, unless you
    /// pick another. Never a status.
    static var accent: NSColor { Appearance.shared.accent == Appearance.plain ? Look.main : .themed(Appearance.shared.accent) }
    /// What's written on it.
    static var accentInk: NSColor { Look.mainInk }
    /// Needs you: Claude asks something, or a bell rang.
    static let amber = Look.needsYou
    /// Claude finished while you weren't looking.
    static let blue = Look.done
    static let claudeOrange = Look.claude

    /// Rows, boxes and buttons; cards and fields; dialogs and the chat's own box.
    static let radius: CGFloat = Look.small
    static let card: CGFloat = Look.medium
    static let panel: CGFloat = Look.large

    /// The chat's text: the system font, zoomed with the terminal (⌘+ / ⌘−).
    @MainActor static func reader(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        ui(size * ReaderZoom.shared.scale, weight)
    }

    /// Code in the chat (commands, diffs, output): monospaced, zoomed with the terminal.
    @MainActor static func readerCode(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        mono(size * ReaderZoom.shared.scale, weight)
    }

    /// Names, labels and paths in the window: the system font.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension Color {
    init(_ ns: NSColor) { self.init(nsColor: ns) }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

extension NSColor {
    /// One color for each mode.
    static func mode(dark: UInt32, light: UInt32) -> NSColor {
        let dark = NSColor(hex: dark), light = NSColor(hex: light)
        return NSColor(name: nil) { $0.isDark ? dark : light }
    }

    /// A color picked to read on the dark palette, deepened in light mode (the terminal
    /// palette's pastels vanish on white): darker, a little more saturated, same hue.
    static func themed(_ hex: UInt32) -> NSColor {
        let dark = NSColor(hex: hex)
        let c = dark.usingColorSpace(.sRGB) ?? dark
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let light = NSColor(hue: h, saturation: s < 0.05 ? s : min(1, s * 1.3 + 0.15), brightness: min(b, 0.6), alpha: a)
        return NSColor(name: nil) { $0.isDark ? dark : light }
    }

    /// This color as it shows in one mode: a fixed color for what can't follow the mode
    /// itself (the terminal's palette).
    func resolved(dark: Bool) -> NSColor {
        var out = self
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            out = usingColorSpace(.sRGB) ?? self
        }
        return out
    }
}

/// Your accent color (Settings → Appearance), kept in UserDefaults. Observable, so
/// views drawing with `Theme.accent` redraw when you pick another.
@Observable
final class Appearance: @unchecked Sendable {
    static let shared = Appearance()

    /// The text's own color. Not orange: that's Claude's.
    static let plain: UInt32 = 0
    static let swatches: [(name: String, hex: UInt32)] = [
        ("Plain", plain), ("Blue", 0x5B9FE6), ("Green", 0x5BC48F), ("Teal", 0x4FC3CF), ("Purple", 0xA78BEB), ("Pink", 0xE77FB3), ("Yellow", 0xE6B94A),
    ]
    /// The colors to pick from before, and the closest of today's. The usual one then was blue: only someone who
    /// picked another gets a color.
    private static let before: [UInt32: UInt32] = [0x7EE787: 0x5BC48F, 0x76E3EA: 0x4FC3CF, 0xD2A8FF: 0xA78BEB, 0xF778BA: 0xE77FB3, 0xF2CC60: 0xE6B94A]

    var accent: UInt32 = {
        let saved = UInt32(max(0, UserDefaults.standard.integer(forKey: "accentColor")))
        return Appearance.swatches.first { $0.hex == saved }?.hex ?? before[saved] ?? plain
    }() {
        didSet { UserDefaults.standard.set(Int(accent), forKey: "accentColor") }
    }

    /// Light or dark, as the sun/moon by the gear set it; nil follows the Mac.
    var light: Bool? = UserDefaults.standard.object(forKey: "lightMode") as? Bool {
        didSet { UserDefaults.standard.set(light, forKey: "lightMode") }
    }

    /// Whether the app shows light right now (the Mac's choice when you made none).
    @MainActor var showsLight: Bool { light ?? !(NSApp.effectiveAppearance.isDark) }

    /// The whole app's appearance (menus, alerts and sheets too); windows inherit it.
    @MainActor func applyMode() {
        NSApp.appearance = light.map { NSAppearance(named: $0 ? .aqua : .darkAqua) } ?? nil
    }
}

/// The terminal's zoom as a factor of its default size, for Chat to follow.
/// Observable, so views that size text with it redraw when it changes.
@MainActor
@Observable
final class ReaderZoom {
    static let shared = ReaderZoom()
    var scale: CGFloat = 1
}

/// `.plain`, plus the pointing-hand cursor: what you can click shows it.
struct PointerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .handCursor()
    }
}

extension View {
    /// The pointing hand over something clickable. `pointerStyle` alone misses the first
    /// entry when the mouse comes from another view (the terminal, the message field, the
    /// other sidebar), so the cursor is also set on every move over it.
    func handCursor() -> some View {
        pointerStyle(.link)
            .onContinuousHover { phase in
                if case .active = phase { NSCursor.pointingHand.set() }
            }
    }
}

/// A text field in the app's frame.
struct FieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(Look.body)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.field)))
            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
    }
}

extension ButtonStyle where Self == PointerButtonStyle {
    static var pointer: PointerButtonStyle { PointerButtonStyle() }
}

extension TerminalProfile {
    /// The default look: dark grey and near-white text, or white and near-black, a block
    /// cursor in your accent, and an ANSI palette that keeps Claude Code's grey and dim
    /// text readable in either.
    static var smart: TerminalProfile {
        let dark: [UInt32] = [
            0x4A525E, 0xFF7B72, 0x7EE787, 0xE3B341, 0x79C0FF, 0xD2A8FF, 0x76E3EA, 0xC9D1D9, // normal
            0x9AA4B2, 0xFFA198, 0xA6F3B4, 0xF2CC60, 0xA5D6FF, 0xE2C5FF, 0xB3F0FF, 0xFFFFFF, // bright
        ]
        let light: [UInt32] = [
            0x24292F, 0xCF222E, 0x116329, 0x7D4E00, 0x0969DA, 0x8250DF, 0x1B7C83, 0x6E7781, // normal
            0x57606A, 0xA40E26, 0x1A7F37, 0x633C01, 0x218BFF, 0x6639BA, 0x3192AA, 0x8C959F, // bright
        ]
        return TerminalProfile(
            name: "Smart",
            font: NSFont(name: "SFMono-Regular", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular),
            background: Theme.terminal,
            text: Theme.text,
            boldText: .mode(dark: 0xFFFFFF, light: 0x000000),
            selection: .mode(dark: 0x45403B, light: 0xDDD0C2),
            cursor: Theme.accent,
            ansi: zip(dark, light).map { NSColor.mode(dark: $0, light: $1) },
            blur: false, optionAsMeta: false)
    }
}

/// A row to click: the one you're on is marked, the one you point at faintly.
struct LookRow: ViewModifier {
    let selected: Bool
    let hovering: Bool
    var hover = Look.on

    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: Look.small, style: .continuous)
                .fill(.look(selected ? Look.on : hover))
                .opacity(selected || hovering ? 1 : 0)
        }
    }
}

extension View {
    /// `onWindow`: on the window itself, as in the sidebar, where a row under the pointer is a shade less than one picked.
    func lookRow(selected: Bool, hovering: Bool, onWindow: Bool = false) -> some View {
        modifier(LookRow(selected: selected, hovering: hovering, hover: onWindow ? Look.raised : Look.on))
    }
}
