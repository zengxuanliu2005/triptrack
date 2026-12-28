import AppKit
import Foundation

// Render an application icon at each native macOS resolution.
func drawIcon() {
    func color(_ rgb: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
    NSGraphicsContext.saveGraphicsState()
    let tile =
        CommandLine.arguments.contains("--phone")
        ? NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1024, height: 1024))
        : NSBezierPath(roundedRect: NSRect(x: 98, y: 98, width: 828, height: 828), xRadius: 186, yRadius: 186)
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 26
    shadow.shadowOffset = NSSize(width: 0, height: -16)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.26)
    shadow.set()
    color(0x0a999a).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    NSGradient(starting: color(0x08a5ae), ending: color(0x9ff5c9))?.draw(in: tile, angle: 90)
    color(0xd8ffbd).setFill()
    NSBezierPath(ovalIn: NSRect(x: 208, y: 568, width: 148, height: 148)).fill()
    func hill(_ x: CGFloat, _ y: CGFloat, _ start: CGFloat, _ end: CGFloat, _ tint: Int) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 0, y: start))
        path.line(to: NSPoint(x: x, y: y))
        path.line(to: NSPoint(x: 1100, y: end))
        path.line(to: NSPoint(x: 1100, y: 0))
        path.line(to: .zero)
        path.close()
        color(tint).setFill()
        path.fill()
    }
    hill(417, 596, 355, 136, 0x54d5b5)
    hill(775, 510, 116, 287, 0x14b1af)
    hill(217, 403, 301, 9, 0x078b94)
    let path = NSBezierPath()
    path.move(to: NSPoint(x: 236, y: 260))
    path.curve(
        to: NSPoint(x: 553, y: 499), controlPoint1: NSPoint(x: 343, y: 139), controlPoint2: NSPoint(x: 585, y: 331))
    path.lineWidth = 20
    path.setLineDash([27, 44], count: 2, phase: 0)
    path.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.95).setStroke()
    path.stroke()
    let mark = NSBezierPath()
    for (i, p) in [NSPoint(x: 402, y: 660), NSPoint(x: 804, y: 813), NSPoint(x: 650, y: 410), NSPoint(x: 589, y: 595)]
        .enumerated()
    {
        if i == 0 { mark.move(to: p) } else { mark.line(to: p) }
    }
    mark.close()
    mark.lineJoinStyle = .round
    mark.lineWidth = 28
    color(0x005d64).setFill()
    color(0x005d64).setStroke()
    mark.fill()
    mark.stroke()
    NSGraphicsContext.restoreGraphicsState()
}
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let phone = CommandLine.arguments.contains("--phone")
for size in phone ? [20, 29, 40, 60, 1024] : [16, 32, 128, 256, 512] {
    for scale in phone ? (size == 1024 ? [1] : [2, 3]) : [1, 2] {
        let width = size * scale
        let alpha: CGImageAlphaInfo = phone ? .noneSkipLast : .premultipliedLast
        guard
            let canvas = CGContext(
                data: nil, width: width, height: width, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
        canvas.scaleBy(x: CGFloat(width) / 1024, y: CGFloat(width) / 1024)
        drawIcon()
        NSGraphicsContext.restoreGraphicsState()
        guard let cgImage = canvas.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        let image = NSBitmapImageRep(cgImage: cgImage)
        let name =
            phone
            ? (size == 1024 ? "AppIcon.png" : "Icon\(size)@\(scale)x.png")
            : "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
    }
}
