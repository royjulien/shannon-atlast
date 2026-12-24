import AppKit
import SwiftTerm

/// Look and feel of every terminal. By default the app's own Smart theme (dark or light); with
/// `defaults write com.julienroy.shannon useTerminalAppProfile -bool true` it is
/// imported from Terminal.app's default profile (font, colors, translucency, option-as-meta).
struct TerminalProfile {
    var name: String
    var font: NSFont
    var background: NSColor
    var text: NSColor
    var boldText: NSColor?
    var selection: NSColor
    var cursor: NSColor
    /// 16 ANSI colors (normal 0-7, bright 8-15), nil = SwiftTerm defaults.
    var ansi: [NSColor]?
    var blur: Bool
    var optionAsMeta: Bool

    var isTranslucent: Bool { background.alphaComponent < 0.999 }

    static func load() -> TerminalProfile {
        guard UserDefaults.standard.bool(forKey: "useTerminalAppProfile") else { return smart }
        return TerminalAppImporter.defaultProfile() ?? smart
    }

    /// Colors that follow the mode (Smart's) are fixed to the app's current one; apply
    /// again when it changes.
    @MainActor func apply(to view: TerminalView, fontSize: CGFloat?) {
        let dark = NSApp.effectiveAppearance.isDark
        view.font = fontSize.flatMap { NSFont(descriptor: font.fontDescriptor, size: $0) } ?? font
        view.nativeForegroundColor = text.resolved(dark: dark)
        view.nativeBackgroundColor = background.resolved(dark: dark)
        view.selectedTextBackgroundColor = selection.resolved(dark: dark)
        view.caretColor = cursor.resolved(dark: dark)
        view.optionAsMetaKey = optionAsMeta
        if let ansi, ansi.count == 16 {
            view.installColors(ansi.map { $0.resolved(dark: dark).swiftTermColor })
        }
    }
}

private extension NSColor {
    var swiftTermColor: SwiftTerm.Color {
        let c = usingColorSpace(.sRGB) ?? self
        return SwiftTerm.Color(red: UInt16(c.redComponent * 65535),
                               green: UInt16(c.greenComponent * 65535),
                               blue: UInt16(c.blueComponent * 65535))
    }
}

/// Reads `com.apple.Terminal` preferences. Values are NSKeyedArchiver blobs.
enum TerminalAppImporter {
    static func defaultProfile() -> TerminalProfile? {
        let domain = "com.apple.Terminal" as CFString
        guard let name = CFPreferencesCopyAppValue("Default Window Settings" as CFString, domain) as? String,
              let all = CFPreferencesCopyAppValue("Window Settings" as CFString, domain) as? [String: Any],
              let p = all[name] as? [String: Any] else { return nil }

        func color(_ key: String) -> NSColor? {
            (p[key] as? Data).flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: $0) }
        }
        let font = (p["Font"] as? Data).flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSFont.self, from: $0) }
        let names = ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"]
        let ansi = (names + names.map { "Bright" + $0 }).compactMap { color("ANSI\($0)Color") }

        return TerminalProfile(
            name: name,
            font: font ?? .monospacedSystemFont(ofSize: 13, weight: .regular),
            background: color("BackgroundColor") ?? NSColor(hex: 0x1E1E1E),
            text: color("TextColor") ?? NSColor(hex: 0xE6E6E6),
            boldText: color("TextBoldColor"),
            selection: color("SelectionColor") ?? NSColor(hex: 0x3F638B),
            cursor: color("CursorColor") ?? color("TextColor") ?? NSColor(hex: 0xA0A0A0),
            ansi: ansi.count == 16 ? ansi : nil,
            blur: ((p["BackgroundBlur"] as? Double) ?? 0) > 0,
            optionAsMeta: (p["useOptionAsMetaKey"] as? Bool) ?? false)
    }
}
