import CoreGraphics

/// Where Shannon's guide goes beside System Settings' window (Permissions.swift): lined up with the page side
/// of the window (its sidebar is on the left), just under it when the screen has room, else over its bottom edge.
public enum GuidePlacement {
    public static func frame(for size: CGSize, under window: CGRect, screen: CGRect) -> CGRect {
        let pageLeft = window.minX + min(250, window.width * 0.3)
        var x = (pageLeft + window.maxX - size.width) / 2
        x = min(max(x, screen.minX + 8), screen.maxX - size.width - 8)
        let below = window.minY - size.height - 10
        let y = below >= screen.minY + 8 ? below : window.minY + 14
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
