import AppKit
import SwiftUI

/// How everything in the window looks, the browser's parts and the chat's alike: one set of colors with
/// one meaning each, six text sizes, three corners, three buttons, and nothing smaller than 28 pt to click.
public enum Look {
    // MARK: Surfaces

    /// The window itself, behind the toolbar.
    public static let chrome = pair(dark: 0x1C1C1F, light: 0xEDEDF2)
    public static let sidebar = pair(dark: 0x141416, light: 0xF7F7FA)
    /// What the chat, the terminal and the Library sit on.
    public static let card = pair(dark: 0x1E1E20, light: 0xFFFFFF)
    public static let raised = pair(dark: 0x2C2C2F, light: 0xF0F0F3)
    /// A line above the message field, a question, a dialog's inner box.
    public static let line = pair(dark: 0x242427, light: 0xF6F6F8)
    public static let field = pair(dark: 0x2E2E30, light: 0xFFFFFF)
    public static let fieldEdge = pair(dark: 0x454548, light: 0xD3D3D9)
    public static let hairline = pair(dark: 0x38383B, light: 0xE0E0E5)
    /// The round shapes in the toolbar.
    public static let pill = overlay(dark: 0.07, light: 0.055)
    public static let pillOn = pair(dark: 0x48484C, light: 0xFFFFFF)
    public static let hover = overlay(dark: 0.07, light: 0.05)
    /// The row you're on.
    public static let selected = overlay(dark: 0.13, light: 0.09)

    // MARK: Text

    public static let text = pair(dark: 0xF5F5F7, light: 0x1D1D1F)
    public static let muted = pair(dark: 0xA8A8AD, light: 0x5F5F66)
    public static let faint = pair(dark: 0x929297, light: 0x707077)

    // MARK: One color, one meaning

    /// Claude, and nothing else: working, its tabs, its stop button.
    public static let claude = pair(dark: 0xE08A6A, light: 0xB5502E)
    /// Claude asks you something.
    public static let needsYou = pair(dark: 0xF2B84B, light: 0x9A6400)
    /// Done while you were away, and what's selected.
    public static let done = pair(dark: 0x4DA3FF, light: 0x0A6AD6)
    /// Runs on its own beside a chat that's free: agents, shells, a workflow Claude started.
    public static let running = pair(dark: 0x4FD1A5, light: 0x0F7D62)
    /// Can't be undone.
    public static let danger = pair(dark: 0xFF8A80, light: 0xB3261E)
    public static let dangerFill = NSColor(srgbRed: 0xB3 / 255, green: 0x36 / 255, blue: 0x2B / 255, alpha: 1)
    public static let quiet = pair(dark: 0x5E5E63, light: 0xB4B4BA)

    // MARK: Text sizes

    public static let page = Font.system(size: 20, weight: .bold)
    public static let dialog = Font.system(size: 17, weight: .semibold)
    public static let reading = Font.system(size: 14)
    public static let body = Font.system(size: 13)
    public static let bodyOn = Font.system(size: 13, weight: .medium)
    public static let bodyStrong = Font.system(size: 13, weight: .semibold)
    public static let label = Font.system(size: 12)
    public static let labelStrong = Font.system(size: 12, weight: .semibold)
    public static let code = Font.system(size: 13, design: .monospaced)

    // MARK: Corners

    /// Buttons and rows; cards and fields; dialogs and the chat.
    public static let small: CGFloat = 8
    public static let medium: CGFloat = 12
    public static let large: CGFloat = 16

    /// The smallest thing to click.
    public static let target: CGFloat = 28
    public static let toolbarHeight: CGFloat = 34

    public static func pair(dark: UInt32, light: UInt32) -> NSColor {
        func color(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        let dark = color(dark), light = color(light)
        return NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

    static func overlay(dark: CGFloat, light: CGFloat) -> NSColor {
        NSColor(name: nil) {
            $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light)
        }
    }
}

extension ShapeStyle where Self == Color {
    /// `.look(Look.muted)`: one of the colors above, for a fill or for text.
    public static func look(_ color: NSColor) -> Color { Color(nsColor: color) }
}

// MARK: - Buttons

/// The three buttons: the one that matters in a place, everything else, and what can't be undone.
public struct LookButtonStyle: ButtonStyle {
    public enum Kind { case main, plain, danger, quietDanger }
    let kind: Kind
    let height: CGFloat
    @Environment(\.isEnabled) private var enabled

    public init(_ kind: Kind = .plain, height: CGFloat = 30) { self.kind = kind; self.height = height }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Look.bodyOn)
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: Look.small, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .pointerStyle(.link)
    }

    private var foreground: Color {
        switch kind {
        case .main: Color(nsColor: Look.pair(dark: 0x141416, light: 0xFFFFFF))
        case .plain: .look(Look.text)
        case .danger: .white
        case .quietDanger: .look(Look.danger)
        }
    }

    private var fill: Color {
        switch kind {
        case .main: Color(nsColor: Look.pair(dark: 0xF5F5F7, light: 0x1D1D1F))
        case .plain: .look(Look.raised)
        case .danger: .look(Look.dangerFill)
        case .quietDanger: .look(Look.danger).opacity(0.10)
        }
    }
}

extension ButtonStyle where Self == LookButtonStyle {
    public static var look: LookButtonStyle { LookButtonStyle() }
    public static func look(_ kind: LookButtonStyle.Kind, height: CGFloat = 30) -> LookButtonStyle { LookButtonStyle(kind, height: height) }
}

/// An icon to click: at least 28 pt, named for what it does.
public extension EnvironmentValues {
    /// How big the sidebar and the tab strips are drawn: ⌘+ and ⌘− with the pointer over them (1 = as designed).
    @Entry var interfaceScale: CGFloat = 1
}

public struct LookIcon: View {
    let symbol: String
    let name: String
    let keys: String?
    let size: CGFloat
    let box: CGFloat
    let tint: NSColor?
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    public init(_ symbol: String, _ name: String, keys: String? = nil, size: CGFloat = 14, box: CGFloat = Look.target,
                tint: NSColor? = nil, action: @escaping () -> Void) {
        self.symbol = symbol; self.name = name; self.keys = keys; self.size = size; self.box = box; self.tint = tint; self.action = action
    }

    public var body: some View {
        Button(action: action) {
            LookIconLabel(symbol: symbol, size: size, box: box, tint: tint, hovering: hovering && enabled)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .opacity(enabled ? 1 : 0.35)
        .onHover { hovering = $0 }
        .help(keys.map { "\(name) (\($0))" } ?? name)
        .accessibilityLabel(name)
    }
}

/// The same, without the button: for a menu's label.
public struct LookIconLabel: View {
    let symbol: String
    var size: CGFloat
    var box: CGFloat
    var tint: NSColor?
    var hovering: Bool

    public init(symbol: String, size: CGFloat = 14, box: CGFloat = Look.target, tint: NSColor? = nil, hovering: Bool = false) {
        self.symbol = symbol; self.size = size; self.box = box; self.tint = tint; self.hovering = hovering
    }

    @Environment(\.interfaceScale) private var scale

    public var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * scale, weight: .medium))
            .foregroundStyle(.look(tint ?? (hovering ? Look.text : Look.muted)))
            .frame(width: box * scale, height: box * scale)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.hover)).opacity(hovering ? 1 : 0))
            .contentShape(.rect)
    }
}

/// A few choices side by side, one of them on: the views, Chat or Terminal, the Library's lists.
public struct LookSwitch<Choice: Hashable>: View {
    public struct Item {
        let id: Choice, title: String, symbol: String?, help: String
        public init(_ id: Choice, _ title: String, symbol: String? = nil, help: String? = nil) {
            self.id = id; self.title = title; self.symbol = symbol; self.help = help ?? title
        }
    }
    let items: [Item]
    let on: Choice
    let height: CGFloat
    /// Only the icons, where there's no room for the words.
    let iconsOnly: Bool
    let pick: (Choice) -> Void

    public init(_ items: [Item], on: Choice, height: CGFloat = Look.toolbarHeight, iconsOnly: Bool = false, pick: @escaping (Choice) -> Void) {
        self.items = items; self.on = on; self.height = height; self.iconsOnly = iconsOnly; self.pick = pick
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.id) { item in
                let selected = item.id == on
                Button { pick(item.id) } label: {
                    HStack(spacing: 6) {
                        if let symbol = item.symbol { Image(systemName: symbol).font(.system(size: 12, weight: .medium)) }
                        if !iconsOnly || item.symbol == nil { Text(item.title).font(.system(size: 13, weight: selected ? .semibold : .medium)) }
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.look(selected ? Look.text : Look.muted))
                    .padding(.horizontal, iconsOnly ? 10 : 12)
                    .frame(height: height - 6)
                    .background(Capsule().fill(.look(Look.pillOn)).opacity(selected ? 1 : 0)
                        .shadow(color: .black.opacity(selected ? 0.10 : 0), radius: 1, y: 0.5))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help(item.help)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(Capsule().fill(.look(Look.pill)))
    }
}

/// A shortcut, as a key.
public struct LookKey: View {
    let keys: String
    @Environment(\.interfaceScale) private var scale
    public init(_ keys: String) { self.keys = keys }
    public var body: some View {
        Text(keys).font(.system(size: 12 * scale)).foregroundStyle(.look(Look.muted))
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.look(Look.pill)))
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// What something is doing, as a dot.
public struct LookDot: View {
    let color: NSColor
    let size: CGFloat
    public init(_ color: NSColor, size: CGFloat = 8) { self.color = color; self.size = size }
    public var body: some View { Circle().fill(.look(color)).frame(width: size, height: size).accessibilityHidden(true) }
}

/// A field to search or type in, with its icon.
public struct LookField: View {
    let prompt: String
    let symbol: String?
    @Binding var text: String
    let focus: FocusState<Bool>.Binding?
    let submit: () -> Void

    public init(_ prompt: String, text: Binding<String>, symbol: String? = nil, focus: FocusState<Bool>.Binding? = nil, submit: @escaping () -> Void = {}) {
        self.prompt = prompt; _text = text; self.symbol = symbol; self.focus = focus; self.submit = submit
    }

    public var body: some View {
        HStack(spacing: 9) {
            if let symbol { Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.look(Look.muted)) }
            if let focus { input.focused(focus) } else { input }
        }
        .padding(.horizontal, 11)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.field)))
        .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
    }

    private var input: some View {
        TextField(prompt, text: $text).textFieldStyle(.plain).font(Look.reading).onSubmit(submit).accessibilityLabel(prompt)
    }
}

extension View {
    /// A card that floats on a page: solid, so it reads over any site.
    func pageCard() -> some View {
        background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.card)))
            .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.hairline)))
            .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
    }
}
