// Makes the dev instance's icon from the app's: its colors turned, labelled DEV.
//   swift scripts/dev-icon.swift Resources/AppIcon.png <out.png>
// Then: swift scripts/compose-icon.swift <out.png> Resources/AppIcon-dev.png --icns
import AppKit
import CoreImage

let args = CommandLine.arguments
guard args.count == 3, let art = CIImage(contentsOf: URL(fileURLWithPath: args[1])) else {
    print("usage: dev-icon.swift <icon.png> <out.png>"); exit(1)
}
let orange = art.applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: -100 * Double.pi / 180])
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = context
context.cgContext.draw(CIContext().createCGImage(orange, from: art.extent)!, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
let band = CGRect(x: 0, y: 0, width: 1024, height: 230)
NSColor(srgbRed: 1, green: 0.58, blue: 0.16, alpha: 1).setFill()
band.fill()
let text = NSAttributedString(string: "DEV", attributes: [
    .font: NSFont.systemFont(ofSize: 180, weight: .black), .kern: 20, .foregroundColor: NSColor.black])
let size = text.size()
text.draw(at: CGPoint(x: (1024 - size.width + 20) / 2, y: band.midY - size.height / 2 + 6))
context.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
