import AppKit
import SwiftTerm

/// How every terminal looks: Shannon's own way (`own`, in Theme.swift), or as Terminal does by its default profile.
struct TerminalLook {
    var font: NSFont
    var background: NSColor
    var text: NSColor
    var selection: NSColor
    var cursor: NSColor
    /// The sixteen colors a program picks from by number, the bright ones last. Nil: SwiftTerm's.
    var palette: [NSColor]?
    /// What's behind a see-through window is blurred.
    var blurs = false
    var optionIsMeta = false

    var isTranslucent: Bool { background.alphaComponent < 0.999 }

    /// Terminal's is asked for with `defaults write com.julienroy.shannon useTerminalAppProfile -bool true`.
    static var chosen: TerminalLook {
        UserDefaults.standard.bool(forKey: "useTerminalAppProfile") ? TerminalLook(ofTerminalApp: "com.apple.Terminal") ?? own : own
    }

    func font(size: CGFloat?) -> NSFont { size.flatMap { NSFont(descriptor: font.fontDescriptor, size: $0) } ?? font }

    /// SwiftTerm keeps colors as they are at this moment, light or dark: to do again when that changes.
    @MainActor func apply(to view: TerminalView, fontSize: CGFloat?) {
        let dark = NSApp.effectiveAppearance.isDark
        func now(_ color: NSColor) -> NSColor { color.resolved(dark: dark) }
        view.font = font(size: fontSize)
        view.optionAsMetaKey = optionIsMeta
        view.nativeBackgroundColor = now(background)
        view.nativeForegroundColor = now(text)
        view.selectedTextBackgroundColor = now(selection)
        view.caretColor = now(cursor)
        if let palette { view.installColors(palette.map { now($0).forSwiftTerm }) }
    }
}

extension TerminalLook {
    /// The default profile of Terminal, by its settings. Its colors and font are archived objects in there; what one
    /// profile leaves out is as in Terminal's plain one.
    init?(ofTerminalApp app: String) {
        func setting(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, app as CFString) }
        guard let name = setting("Default Window Settings") as? String,
              let profile = (setting("Window Settings") as? [String: Any])?[name] as? [String: Any] else { return nil }
        func object<Kind: NSObject & NSSecureCoding>(_ key: String, _ kind: Kind.Type) -> Kind? {
            (profile[key] as? Data).flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: kind, from: $0) }
        }
        func color(_ key: String) -> NSColor? { object(key + "Color", NSColor.self) }

        self.init(font: object("Font", NSFont.self) ?? .monospacedSystemFont(ofSize: 13, weight: .regular),
                  background: color("Background") ?? NSColor(hex: 0x1E1E1E), text: color("Text") ?? NSColor(hex: 0xE6E6E6),
                  selection: color("Selection") ?? NSColor(hex: 0x3F638B), cursor: color("Cursor") ?? color("Text") ?? NSColor(hex: 0xA0A0A0))
        let colors = ["", "Bright"].flatMap { shade in
            ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"].compactMap { color("ANSI" + shade + $0) }
        }
        if colors.count == 16 { palette = colors }
        blurs = (profile["BackgroundBlur"] as? Double).map { $0 > 0 } ?? false
        optionIsMeta = profile["useOptionAsMetaKey"] as? Bool ?? false
    }
}

private extension NSColor {
    /// SwiftTerm counts each part up to 65535.
    var forSwiftTerm: SwiftTerm.Color {
        let rgb = usingColorSpace(.sRGB) ?? self
        let parts = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { UInt16($0 * 65535) }
        return SwiftTerm.Color(red: parts[0], green: parts[1], blue: parts[2])
    }
}
