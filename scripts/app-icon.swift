// Draws the app's icon, the circle on black, at every size a Mac asks for: its three lines get thicker as it gets
// smaller, so they still read in a list. Full bleed: macOS rounds the corners.
//
//   swift scripts/app-icon.swift          # Resources/AppIcon.png and .icns, and the same for Shannon Dev
//
// The shapes and colors are VoiceRing's (Sources/AtlastKit/VoiceRing.swift).
import AppKit

let working: [UInt32] = [0xD1684E, 0xF08A5D, 0xE0475B]
/// Shannon Dev's: the same in blue, with its name under it.
let dev: [UInt32] = [0x5B9FE6, 0x8EC0F5, 0x3F7BD9]

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// One line, in a box 100 across: a circle that rises and dips `waves` times.
func loop(_ line: Int, radius: Double, amplitude: Double, waves: Double, phase: Double, loose: Double, least: Double) -> CGPath {
    let path = CGMutablePath(), points = 360
    for j in 0..<points {
        let t = 2 * .pi * Double(j) / Double(points)
        let envelope = least + (1 - least) * (1 + cos(t - loose)) / 2
        let r = radius + amplitude * envelope * sin(waves * t + 2 * .pi * Double(line) / 3 - phase)
        let p = CGPoint(x: 50 + r * cos(t), y: 50 + r * sin(t))
        if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    path.closeSubpath()
    return path
}

func render(_ px: Int, dev isDev: Bool) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let ctx = context.cgContext, side = CGFloat(px)
    ctx.setFillColor(color(0x000000))
    ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
    let colors = isDev ? dev : working
    // How much of the icon the circle takes, and how thick its lines are (of 100).
    let (share, width): (CGFloat, CGFloat) = switch px {
    case 512...: (0.66, 2.0)
    case 256...: (0.67, 2.8)
    case 128...: (0.68, 3.8)
    case 64...: (0.70, 5)
    case 32...: (0.74, 7)
    default: (0.80, 10)
    }
    let ring = side * (isDev ? share * 0.86 : share)
    ctx.saveGState()
    ctx.translateBy(x: (side - ring) / 2, y: (side - ring) / 2 + (isDev ? side * 0.08 : 0))
    ctx.scaleBy(x: ring / 100, y: ring / 100)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(width)
    if px < 32 {
        // Two lines crossing, as the small circle in the chat list.
        for (i, turn) in [0.0, .pi / 2].enumerated() {
            ctx.saveGState()
            ctx.translateBy(x: 50, y: 50); ctx.rotate(by: turn); ctx.translateBy(x: -50, y: -50)
            ctx.addPath(loop(0, radius: 37, amplitude: 5.5, waves: 2, phase: 0.3, loose: .pi, least: 1))
            ctx.setStrokeColor(color(colors[1 - i])); ctx.strokePath()
            ctx.restoreGState()
        }
    } else {
        for i in 0..<3 {
            ctx.addPath(loop(i, radius: 38, amplitude: 7.5, waves: 3, phase: Double(i) * 0.5, loose: .pi + Double(i) * 0.6, least: 0.3))
            // The rose line only where it doesn't read as red.
            ctx.setStrokeColor(color(px < 128 ? colors[min(i, 1)] : colors[i])); ctx.strokePath()
        }
    }
    ctx.restoreGState()
    if isDev, px >= 32 {
        let text = NSAttributedString(string: "DEV", attributes: [
            .font: NSFont.systemFont(ofSize: side * 0.15, weight: .bold), .kern: side * 0.02, .foregroundColor: NSColor(cgColor: color(dev[1]))!])
        text.draw(at: CGPoint(x: (side - text.size().width + side * 0.02) / 2, y: side * 0.055))
    }
    context.flushGraphics()
    return rep
}

for (name, isDev) in [("AppIcon", false), ("AppIcon-dev", true)] {
    try render(1024, dev: isDev).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Resources/\(name).png"))
    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("\(name)-\(ProcessInfo.processInfo.processIdentifier).iconset")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let file = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
            try render(base * scale, dev: isDev).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(file))
        }
    }
    let make = Process()
    make.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    make.arguments = ["-c", "icns", folder.path, "-o", "Resources/\(name).icns"]
    try make.run(); make.waitUntilExit()
    if let keep = ProcessInfo.processInfo.environment["KEEP_ICONSET"] { try? FileManager.default.moveItem(at: folder, to: URL(fileURLWithPath: keep).appendingPathComponent(folder.lastPathComponent)) }
    else { try? FileManager.default.removeItem(at: folder) }
    print(make.terminationStatus == 0 ? "wrote Resources/\(name).png and .icns" : "iconutil failed")
}
