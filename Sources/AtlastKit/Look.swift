import AppKit
import SwiftUI

/// How everything in the window looks, the browser's parts and the chat's alike: one set of colors with
/// one meaning each, six text sizes, three corners, four buttons, and nothing smaller than 28 pt to click.
public enum Look {
    // MARK: Surfaces, from the back to the front

    /// The window itself, with the sidebar on it.
    public static let chrome = pair(dark: 0x000000, light: 0xEFECE9)
    /// The chat, the page's bar, the right panel, a menu, a dialog.
    public static let card = pair(dark: 0x100F0E, light: 0xFFFFFF)
    /// What sits on a card: your message, a box of rows, the track of a switch.
    public static let raised = pair(dark: 0x1C1A18, light: 0xF3F0ED)
    /// Picked: the row you're in, the tab you're on, a plain button.
    public static let on = pair(dark: 0x2C2926, light: 0xE3DED9)
    /// Between two rows.
    public static let hairline = pair(dark: 0x26231F, light: 0xE6E1DC)
    public static let field = pair(dark: 0x171513, light: 0xFFFFFF)
    /// Round a field, a menu, two halves kept together.
    public static let fieldEdge = pair(dark: 0x45403B, light: 0xC4BDB6)
    /// Chrome-like: the row the address is in, and what's sunk into it.
    public static let bar = pair(dark: 0x1F1C1A, light: 0xFFFFFF)
    public static let well = pair(dark: 0x0B0A09, light: 0xEFECE9)
    /// Stacked: what shows of the half underneath, and under the pointer.
    public static let edge = pair(dark: 0x2A2623, light: 0xDDD7D1)
    public static let edgeHover = pair(dark: 0x38332E, light: 0xD2CBC4)
    /// Over the window while a dialog is up.
    public static let dim = NSColor(name: nil) {
        $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0, alpha: 0.62) : NSColor(srgbRed: 40 / 255, green: 34 / 255, blue: 28 / 255, alpha: 0.35)
    }

    // MARK: Text

    public static let text = pair(dark: 0xF3F1EF, light: 0x1A1715)
    public static let muted = pair(dark: 0xADA69F, light: 0x5C554E)
    public static let faint = pair(dark: 0x968F88, light: 0x6B645D)
    /// The button that matters in a place, and its words.
    public static let main = pair(dark: 0xF3F1EF, light: 0x1A1715)
    public static let mainInk = pair(dark: 0x0B0A09, light: 0xFFFFFF)

    // MARK: One color, one meaning

    /// Claude works.
    public static let claude = pair(dark: 0xF08A5D, light: 0xB5502E)
    /// Claude waits for you, and the box its question is in.
    public static let needsYou = pair(dark: 0xF2C14E, light: 0x8A5A00)
    public static let needsBox = pair(dark: 0x231C0B, light: 0xFFF6DF)
    /// Done and not read yet; playing.
    public static let done = pair(dark: 0x5B9FE6, light: 0x0A5FC0)
    /// Runs on its own beside a chat that's free: agents, shells, a workflow Claude started.
    public static let running = pair(dark: 0x4FD1A5, light: 0x0F7D62)
    /// Failed, or can't be undone.
    public static let danger = pair(dark: 0xFF8F86, light: 0xB3261E)
    public static let dangerFill = color(0xB3362B)
    /// How hard an AI thinks, warmer the harder: quiet, lavender, violet, pink, and all of it at the most. None of
    /// them says how a chat is doing (the circles' colours).
    private static let lavender = pair(dark: 0xC3B1F7, light: 0x6B5BA8), violet = pair(dark: 0xA884FF, light: 0x6D28D9)
    private static let pink = pair(dark: 0xF07FD0, light: 0xB5179E), ember = pair(dark: 0xFF9A5C, light: 0xC2410C)
    public static func effort(_ level: String) -> AnyShapeStyle {
        switch level {
        case "none", "minimal", "low": AnyShapeStyle(.look(muted))
        case "medium": AnyShapeStyle(.look(lavender))
        case "high": AnyShapeStyle(.look(violet))
        case "xhigh": AnyShapeStyle(.look(pink))
        default: AnyShapeStyle(LinearGradient(colors: [.look(violet), .look(pink), .look(ember)], startPoint: .leading, endPoint: .trailing))
        }
    }
    public static let quiet = pair(dark: 0x6E675F, light: 0x8C857E)

    // MARK: Text sizes

    /// Titles, in Jost: the first thing on an empty page; a page's own; a dialog's or a card's.
    public static let hero = title(34)
    public static let page = title(22)
    public static let dialog = title(17)
    public static let reading = Font.system(size: 14)
    public static let readingStrong = Font.system(size: 14, weight: .semibold)
    public static let body = Font.system(size: 13)
    public static let bodyOn = Font.system(size: 13, weight: .medium)
    public static let bodyStrong = Font.system(size: 13, weight: .semibold)
    public static let label = Font.system(size: 12)
    public static let labelStrong = Font.system(size: 12, weight: .semibold)
    public static let code = Font.system(size: 12, design: .monospaced)

    /// The brand's own letters (Resources/Fonts), for titles only.
    public static func title(_ size: CGFloat) -> Font { .custom("JostRoman-SemiBold", fixedSize: size) }

    // MARK: Corners

    /// Buttons and rows; cards; messages, dialogs and the window.
    public static let small: CGFloat = 8
    public static let medium: CGFloat = 12
    public static let large: CGFloat = 16
    /// A menu that opens under a button.
    public static let menu: CGFloat = 14

    /// The smallest thing to click, and a button with a word on it.
    public static let target: CGFloat = 28
    public static let button: CGFloat = 32

    static func color(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    public static func pair(dark: UInt32, light: UInt32) -> NSColor {
        let dark = color(dark), light = color(light)
        return NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

}

extension ShapeStyle where Self == Color {
    /// `.look(Look.muted)`: one of the colors above, for a fill or for text.
    public static func look(_ color: NSColor) -> Color { Color(nsColor: color) }
}

extension Text {
    /// A title, its letters a little closer, as the brand sets them.
    public func title(_ font: Font = Look.page) -> Text { self.font(font).tracking(font == Look.hero ? -0.5 : font == Look.page ? -0.33 : -0.25) }
}

// MARK: - Buttons

/// The buttons: the one that matters in a place, everything else, one that stays out of the way, and what can't
/// be undone.
public struct LookButtonStyle: ButtonStyle {
    public enum Kind { case main, plain, quiet, danger, quietDanger }
    let kind: Kind
    let height: CGFloat

    public init(_ kind: Kind = .plain, height: CGFloat = Look.button) { self.kind = kind; self.height = height }

    public func makeBody(configuration: Configuration) -> some View { LookButtonBody(kind: kind, height: height, configuration: configuration) }
}

private struct LookButtonBody: View {
    let kind: LookButtonStyle.Kind
    let height: CGFloat
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(kind == .main || kind == .danger ? Look.bodyStrong : Look.bodyOn)
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, height < Look.button ? 10 : 14)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(fill).brightness(hovering && kind == .plain ? 0.03 : 0))
            .contentShape(RoundedRectangle(cornerRadius: Look.small, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : hovering && kind == .main ? 0.9 : 1) : 0.45)
            .onHover { hovering = $0 && enabled }
            .pointerStyle(.link)
    }

    private var foreground: Color {
        switch kind {
        case .main: .look(Look.mainInk)
        case .plain: .look(Look.text)
        case .quiet: .look(hovering ? Look.text : Look.muted)
        case .danger: .white
        case .quietDanger: .look(Look.danger)
        }
    }

    private var fill: Color {
        switch kind {
        case .main: .look(Look.main)
        case .plain: .look(Look.on)
        case .quiet: hovering ? .look(Look.on) : .clear
        case .danger: .look(Look.dangerFill)
        case .quietDanger: .look(Look.danger).opacity(0.10)
        }
    }
}

extension ButtonStyle where Self == LookButtonStyle {
    public static var look: LookButtonStyle { LookButtonStyle() }
    public static func look(_ kind: LookButtonStyle.Kind, height: CGFloat = Look.button) -> LookButtonStyle { LookButtonStyle(kind, height: height) }
}

/// Words that do something, among other words: underlined, never blue.
public struct LookLink: View {
    let title: String
    let font: Font
    let action: () -> Void
    @State private var hovering = false
    public init(_ title: String, font: Font = Look.body, action: @escaping () -> Void) { self.title = title; self.font = font; self.action = action }
    public var body: some View {
        Button(action: action) {
            Text(title).font(font).underline().foregroundStyle(.look(hovering ? Look.text : Look.muted)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { hovering = $0 }
    }
}

public extension EnvironmentValues {
    /// How big the sidebar and the tab strips are drawn: ⌘+ and ⌘− with the pointer over them (1 = as designed).
    @Entry var interfaceScale: CGFloat = 1
    /// The box behind an icon you point at, or whose menu is open. A lighter one inside a field.
    @Entry var iconBox: NSColor = Look.on
}

/// An icon to click: at least 28 pt, named for what it does.
public struct LookIcon: View {
    let symbol: String
    let name: String
    let keys: String?
    let size: CGFloat
    let box: CGFloat
    let tint: NSColor?
    let lit: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    /// `lit`: what it opens is open.
    public init(_ symbol: String, _ name: String, keys: String? = nil, size: CGFloat = 14, box: CGFloat = Look.target,
                tint: NSColor? = nil, lit: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol; self.name = name; self.keys = keys; self.size = size; self.box = box; self.tint = tint; self.lit = lit; self.action = action
    }

    public var body: some View {
        Button(action: action) {
            LookIconLabel(symbol: symbol, size: size, box: box, tint: tint, hovering: hovering && enabled, lit: lit)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .focusEffectDisabled()
        .opacity(enabled ? 1 : 0.35)
        .onHover { hovering = $0 }
        .help(keys.map { "\(name) (\($0))" } ?? name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(lit ? .isSelected : [])
    }
}

/// The same, without the button: for a menu's label.
public struct LookIconLabel: View {
    let symbol: String
    var size: CGFloat
    var box: CGFloat
    var tint: NSColor?
    var hovering: Bool
    var lit: Bool

    public init(symbol: String, size: CGFloat = 14, box: CGFloat = Look.target, tint: NSColor? = nil, hovering: Bool = false, lit: Bool = false) {
        self.symbol = symbol; self.size = size; self.box = box; self.tint = tint; self.hovering = hovering; self.lit = lit
    }

    @Environment(\.interfaceScale) private var scale
    @Environment(\.iconBox) private var over

    public var body: some View {
        LookSymbol(symbol, size: size * scale)
            .foregroundStyle(.look(tint ?? (hovering || lit ? Look.text : Look.muted)))
            .frame(width: box * scale, height: box * scale)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(over)).opacity(hovering || lit ? 1 : 0))
            .contentShape(.rect)
    }
}

/// An icon by its name: the Mac's own, or "sliders", which is ours (Settings).
public struct LookSymbol: View {
    let name: String
    let size: CGFloat
    public init(_ name: String, size: CGFloat = 14) { self.name = name; self.size = size }

    public var body: some View {
        if name == "sliders" {
            Sliders().stroke(style: StrokeStyle(lineWidth: 1.5 * size / 15, lineCap: .round)).frame(width: size * 1.07, height: size * 1.07)
        } else {
            Image(systemName: name).font(.system(size: size, weight: .medium))
        }
    }

    /// Two lines, each with a knob.
    private struct Sliders: Shape {
        func path(in rect: CGRect) -> Path {
            let u = rect.width / 16
            return Path { path in
                func line(_ x: CGFloat, _ end: CGFloat, _ y: CGFloat) { path.move(to: CGPoint(x: x * u, y: y * u)); path.addLine(to: CGPoint(x: end * u, y: y * u)) }
                line(2.5, 7.5, 5); line(11.5, 13.5, 5); line(2.5, 4.5, 11); line(8.5, 13.5, 11)
                path.addEllipse(in: CGRect(x: 7.5 * u, y: 3 * u, width: 4 * u, height: 4 * u))
                path.addEllipse(in: CGRect(x: 4.5 * u, y: 9 * u, width: 4 * u, height: 4 * u))
            }
        }
    }
}

/// A menu behind an icon: the icon answers to the pointer, as a button's does.
public struct LookMenu<Items: View>: View {
    let symbol: String
    let name: String
    let size: CGFloat
    @ViewBuilder let items: Items
    @State private var hovering = false

    public init(_ symbol: String, _ name: String, size: CGFloat = 14, @ViewBuilder items: () -> Items) {
        self.symbol = symbol; self.name = name; self.size = size; self.items = items()
    }

    public var body: some View {
        Menu { items } label: { LookIconLabel(symbol: symbol, size: size, hovering: hovering) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().pointerStyle(.link)
            .onHover { hovering = $0 }
            .help(name)
            .accessibilityLabel(name)
    }
}

/// A few choices side by side, one of them on: the views, Only changes or Whole file, light or dark.
public struct LookSwitch<Choice: Hashable>: View {
    public struct Item {
        let id: Choice, title: String, symbol: String?, help: String
        public init(_ id: Choice, _ title: String, symbol: String? = nil, help: String? = nil) {
            self.id = id; self.title = title; self.symbol = symbol; self.help = help ?? title
        }
    }
    let items: [Item]
    let on: Choice?
    /// What they sit in: a card's own color, on a box of rows.
    let box: NSColor
    /// Without the word on the picked one, where there's no room for it.
    let iconsOnly: Bool
    let pick: (Choice) -> Void
    @State private var over: Choice?

    public init(_ items: [Item], on: Choice?, box: NSColor = Look.raised, iconsOnly: Bool = false, pick: @escaping (Choice) -> Void) {
        self.items = items; self.on = on; self.box = box; self.iconsOnly = iconsOnly; self.pick = pick
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.id) { item in
                let selected = item.id == on
                // With icons, only the one you're in says its name.
                let named = item.symbol == nil || (selected && !iconsOnly)
                Button { pick(item.id) } label: {
                    HStack(spacing: 7) {
                        if let symbol = item.symbol { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) }
                        if named { Text(item.title).font(.system(size: 13, weight: selected ? .semibold : .medium)) }
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.look(selected || over == item.id ? Look.text : Look.muted))
                    .padding(.leading, selected && named ? 10 : 8)
                    .padding(.trailing, selected && named ? 12 : 8)
                    .frame(minWidth: 32)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(selected ? 1 : 0))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .focusEffectDisabled()
                .onHover { over = $0 ? item.id : over == item.id ? nil : over }
                .help(item.help)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.look(box)))
    }
}

/// A shortcut, beside what it does.
public struct LookKey: View {
    let keys: String
    @Environment(\.interfaceScale) private var scale
    public init(_ keys: String) { self.keys = keys }
    public var body: some View {
        Text(keys).font(.system(size: 12 * scale)).foregroundStyle(.look(Look.faint)).fixedSize().accessibilityHidden(true)
    }
}

/// What something is doing, as a dot.
public struct LookDot: View {
    let color: NSColor
    let size: CGFloat
    public init(_ color: NSColor, size: CGFloat = 8) { self.color = color; self.size = size }
    public var body: some View { Circle().fill(.look(color)).frame(width: size, height: size).accessibilityHidden(true) }
}

/// Text that grows with what's in it, without a box. SwiftUI draws a tall field's prompt as if it were typed text:
/// here it's quieter, as in every other field.
public struct LookWords: View {
    let prompt: String
    @Binding var text: String
    let lines: ClosedRange<Int>
    @FocusState private var typing: Bool
    public init(_ prompt: String, text: Binding<String>, lines: ClosedRange<Int> = 1...4) { self.prompt = prompt; _text = text; self.lines = lines }

    public var body: some View {
        // While you type in it, its own prompt: it goes at the first key of an accent, before there's any text.
        TextField(typing ? prompt : "", text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .focused($typing)
            .foregroundStyle(.look(Look.text))
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
            .overlay(alignment: .topLeading) {
                if text.isEmpty, !typing { Text(prompt).foregroundStyle(.look(Look.faint)).multilineTextAlignment(.leading).allowsHitTesting(false).accessibilityHidden(true) }
            }
            .accessibilityLabel(prompt)
    }
}

extension View {
    /// What a one-line field says while it's empty. SwiftUI gives a field's own prompt a color of its own, whatever it's
    /// told: too close to what's typed.
    public func lookPrompt(_ words: String, _ typed: String) -> some View {
        overlay(alignment: .leading) {
            if typed.isEmpty { Text(words).foregroundStyle(.look(Look.faint)).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
        }
        .accessibilityLabel(words)
    }
}

/// A field to search or type in, with its icon.
public struct LookField: View {
    let prompt: String
    let symbol: String?
    @Binding var text: String
    let height: CGFloat
    /// What's typed shows as dots.
    let secret: Bool
    /// In a card's bar, as the address is: filled, without an edge.
    let inBar: Bool
    let focus: FocusState<Bool>.Binding?
    let submit: () -> Void

    public init(_ prompt: String, text: Binding<String>, symbol: String? = nil, height: CGFloat = 36, secret: Bool = false, inBar: Bool = false,
                focus: FocusState<Bool>.Binding? = nil, submit: @escaping () -> Void = {}) {
        self.prompt = prompt; _text = text; self.symbol = symbol; self.height = height; self.secret = secret; self.inBar = inBar; self.focus = focus; self.submit = submit
    }

    public var body: some View {
        HStack(spacing: 9) {
            if let symbol { Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.look(Look.muted)) }
            if let focus { input.focused(focus) } else { input }
        }
        .padding(.horizontal, height < 36 ? 10 : 12)
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(inBar ? Look.on : Look.field)))
        .overlay { if !inBar { RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.fieldEdge)) } }
    }

    private var input: some View {
        Group { if secret { SecureField("", text: $text) } else { TextField("", text: $text) } }
            .textFieldStyle(.plain).onSubmit(submit).lookPrompt(prompt, text).font(Look.body)
    }
}

// MARK: - In what opens under a button (Pops)

/// A row: an icon, words, and its keys.
public struct LookMenuRow<Icon: View, Trailing: View>: View {
    let title: String
    let detail: String?
    let selected: Bool
    let height: CGFloat
    @ViewBuilder let icon: Icon
    @ViewBuilder let trailing: Trailing
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    public init(_ title: String, detail: String? = nil, selected: Bool = false, height: CGFloat? = nil, @ViewBuilder icon: () -> Icon,
                @ViewBuilder trailing: () -> Trailing = { EmptyView() }, action: @escaping () -> Void) {
        self.title = title; self.detail = detail; self.selected = selected; self.height = height ?? (detail == nil ? 40 : 48)
        self.icon = icon(); self.trailing = trailing(); self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon.frame(minWidth: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(selected ? Look.bodyStrong : Look.body).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.tail)
                    if let detail { Text(detail).font(Look.label).foregroundStyle(.look(Look.faint)).lineLimit(1).truncationMode(.middle) }
                }
                Spacer(minLength: 4)
                trailing
            }
            .padding(.horizontal, 12)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.on)).opacity(selected || (hovering && enabled) ? 1 : 0))
            .contentShape(.rect)
            .opacity(enabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension LookMenuRow where Icon == LookMenuSymbol {
    public init(_ title: String, detail: String? = nil, symbol: String, selected: Bool = false, @ViewBuilder trailing: () -> Trailing = { EmptyView() },
                action: @escaping () -> Void) {
        self.init(title, detail: detail, selected: selected, icon: { LookMenuSymbol(symbol) }, trailing: trailing, action: action)
    }
}

public struct LookMenuSymbol: View {
    let symbol: String
    public init(_ symbol: String) { self.symbol = symbol }
    public var body: some View { Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.look(Look.muted)).frame(width: 22) }
}

/// Between two groups of rows in one.
public struct LookRule: View {
    public init() {}
    public var body: some View { Rectangle().fill(.look(Look.hairline)).frame(height: 1).padding(6) }
}

// MARK: - Nothing here yet

/// The one shape of an empty place: a round icon, what's missing, one line, and what to do about it.
public struct LookEmpty<Icon: View, Action: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let icon: Icon
    @ViewBuilder let action: Action

    public init(_ title: String, _ detail: String, @ViewBuilder icon: () -> Icon, @ViewBuilder action: () -> Action = { EmptyView() }) {
        self.title = title; self.detail = detail; self.icon = icon(); self.action = action()
    }

    public var body: some View {
        VStack(spacing: 10) {
            icon.padding(.bottom, 8)
            Text(title).title().foregroundStyle(.look(Look.text))
            Text(detail).font(Look.body).foregroundStyle(.look(Look.muted)).lineSpacing(2).frame(maxWidth: 300).fixedSize(horizontal: false, vertical: true)
            action.padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension LookEmpty where Icon == LookEmptyIcon {
    public init(_ title: String, _ detail: String, symbol: String, @ViewBuilder action: () -> Action = { EmptyView() }) {
        self.init(title, detail, icon: { LookEmptyIcon(symbol) }, action: action)
    }
}

public struct LookEmptyIcon: View {
    let symbol: String
    public init(_ symbol: String) { self.symbol = symbol }
    public var body: some View {
        Image(systemName: symbol).font(.system(size: 22, weight: .regular)).foregroundStyle(.look(Look.muted))
            .frame(width: 64, height: 64)
            .overlay(Circle().strokeBorder(.look(Look.fieldEdge), lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

/// How far along something is.
public struct LookBar: View {
    let fraction: Double
    let height: CGFloat
    let fill: NSColor
    public init(_ fraction: Double, height: CGFloat = 4, fill: NSColor = Look.text) { self.fraction = fraction; self.height = height; self.fill = fill }
    public var body: some View {
        GeometryReader { g in
            Capsule().fill(.look(Look.on))
                .overlay(alignment: .leading) { Capsule().fill(.look(fill)).frame(width: max(height, g.size.width * min(1, max(0, fraction)))) }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A box to tick: white with its check when on, as switches are.
public struct LookCheck: View {
    let on: Bool
    let fill: AnyShapeStyle
    public init(on: Bool, fill: some ShapeStyle = Color.look(Look.main)) { self.on = on; self.fill = AnyShapeStyle(fill) }
    public var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(on ? fill : AnyShapeStyle(.clear))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.look(Look.fieldEdge), lineWidth: 1.5).opacity(on ? 0 : 1))
            .overlay { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.look(Look.mainInk)).opacity(on ? 1 : 0) }
            .frame(width: 16, height: 16)
    }
}

extension View {
    /// A card that floats on a page: solid, so it reads over any site.
    func pageCard() -> some View {
        background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.card)).shadow(color: .black.opacity(0.35), radius: 25, y: 12))
            .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
    }
}

// MARK: - Switches and choices

/// The one switch: 38 by 22, filled with the color you picked for them (Settings → Appearance).
public struct LookSwitchStyle: ToggleStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { Drawn(configuration: configuration) }

    private struct Drawn: View {
        let configuration: ToggleStyleConfiguration
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            Button { configuration.isOn.toggle() } label: {
                Capsule().fill(configuration.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.look(Look.fieldEdge)))
                    .frame(width: 38, height: 22)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? .look(Look.mainInk) : .white).frame(width: 18, height: 18).padding(2)
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .opacity(enabled ? 1 : 0.45)
            .animation(.snappy(duration: 0.16), value: configuration.isOn)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
        }
    }
}

/// A box to tick, with its words.
public struct LookCheckStyle: ToggleStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(alignment: .top, spacing: 10) {
                LookCheck(on: configuration.isOn, fill: .tint).padding(.top, 1)
                configuration.label
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// What a field with a menu shows: the one picked, with its picture if it has one.
public struct LookPickFace<Icon: View>: View {
    let title: String
    let icon: Icon
    @State private var hovering = false
    public init(_ title: String, @ViewBuilder icon: () -> Icon = { EmptyView() }) { self.title = title; self.icon = icon() }

    public var body: some View {
        HStack(spacing: 8) {
            icon
            Text(title).font(Look.body).foregroundStyle(.look(Look.text)).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium)).foregroundStyle(.look(Look.muted))
        }
        .padding(.horizontal, 10)
        .frame(height: Look.button)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(hovering ? Look.on : Look.field)))
        .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
        .contentShape(.rect)
        .onHover { hovering = $0 }
    }
}

/// One of a list, in a field: what's picked, and a menu of the rest.
public struct LookPick<Value: Hashable>: View {
    let name: String
    let options: [(value: Value, title: String)]
    @Binding var value: Value

    public init(_ name: String, _ options: [(value: Value, title: String)], selection: Binding<Value>) {
        self.name = name; self.options = options; _value = selection
    }

    public var body: some View {
        Menu {
            Picker(name, selection: $value) { ForEach(options, id: \.value) { Text($0.title).tag($0.value) } }
                .pickerStyle(.inline).labelsHidden()
        } label: { LookPickFace(options.first { $0.value == value }?.title ?? "") }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().pointerStyle(.link)
        .accessibilityLabel("\(name): \(options.first { $0.value == value }?.title ?? "")")
    }
}
