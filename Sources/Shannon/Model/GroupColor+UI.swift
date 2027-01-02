import AppKit
import SwiftUI
import ShannonCore

extension GroupColor {
    /// In dark mode and in light: the first nine are Chrome's, for its own groups; the deep ones are Shannon's.
    private var shades: (dark: UInt32, light: UInt32) {
        switch self {
        case .grey: (0xDADCE0, 0x5F6368)
        case .blue: (0x8AB4F8, 0x1A73E8)
        case .red: (0xF28B82, 0xD93025)
        case .yellow: (0xFDD663, 0xE37400)
        case .green: (0x81C995, 0x1E8E3E)
        case .pink: (0xFF8BCB, 0xD01884)
        case .purple: (0xC58AF9, 0x9334E6)
        case .cyan: (0x78D9EC, 0x007B83)
        case .orange: (0xFCAD70, 0xFA903E)
        case .crimson: (0xB3261E, 0x8C1D18)
        case .rust: (0xB4471A, 0x9A3412)
        case .forest: (0x2E7D32, 0x1B5E20)
        case .teal: (0x00796B, 0x00695C)
        case .navy: (0x2850A8, 0x173A86)
        case .indigo: (0x5B3CC4, 0x4527A0)
        case .plum: (0x8E2470, 0x6A1B54)
        case .brown: (0x7B5544, 0x5D4037)
        case .slate: (0x546E7A, 0x37474F)
        }
    }

    var nsColor: NSColor { .mode(dark: shades.dark, light: shades.light) }
    var color: Color { Color(nsColor: nsColor) }
    /// For words written on it.
    var onColor: Color { Color(nsColor: .mode(dark: isDeep ? 0xFFFFFF : 0x202124, light: 0xFFFFFF)) }
}

extension NSColor {
    /// As written in a web page: 0x1A73E8.
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        func part(_ byte: Int) -> CGFloat { CGFloat(hex >> (8 * byte) & 0xFF) / 255 }
        self.init(srgbRed: part(2), green: part(1), blue: part(0), alpha: alpha)
    }
}
