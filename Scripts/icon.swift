// Draws the app icon: swift Scripts/icon.swift <out.iconset>
import AppKit

let out = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let lamp = NSColor(srgbRed: 1, green: 0.70, blue: 0.24, alpha: 1)

func draw(_ s: CGFloat) {
    let body = NSRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
    let plate = NSBezierPath(roundedRect: body, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowBlurRadius = s * 0.025; shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    shadow.shadowColor = .black.withAlphaComponent(0.4); shadow.set()
    NSColor.black.setFill(); plate.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 0.24, green: 0.245, blue: 0.265, alpha: 1), ending: NSColor(srgbRed: 0.09, green: 0.092, blue: 0.105, alpha: 1))!.draw(in: plate, angle: -90)

    // The pad.
    let pad = NSRect(x: s * 0.2, y: s * 0.29, width: s * 0.6, height: s * 0.42)
    let glass = NSBezierPath(roundedRect: pad, xRadius: s * 0.07, yRadius: s * 0.07)
    NSColor.black.withAlphaComponent(0.45).setFill(); glass.fill()
    NSColor.white.withAlphaComponent(0.16).setStroke(); glass.lineWidth = s * 0.008; glass.stroke()

    // One edge lit to two thirds, like a level.
    let marks = 9
    for i in 0..<marks {
        let y = pad.minY + s * 0.06 + CGFloat(i) * (pad.height - s * 0.12 - s * 0.016) / CGFloat(marks - 1)
        (i < 6 ? lamp : NSColor.white.withAlphaComponent(0.2)).setFill()
        NSBezierPath(roundedRect: NSRect(x: pad.minX + s * 0.05, y: y, width: s * 0.085, height: s * 0.018), xRadius: s * 0.009, yRadius: s * 0.009).fill()
    }
    // A finger, with its glow.
    let c = NSPoint(x: pad.midX + s * 0.085, y: pad.midY), r = s * 0.088
    NSGradient(starting: lamp.withAlphaComponent(0.55), ending: lamp.withAlphaComponent(0))!.draw(fromCenter: c, radius: r * 0.6, toCenter: c, radius: r * 2.1, options: [])
    lamp.setFill()
    NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()
}

for (points, scale) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
    let pixels = points * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(CGFloat(pixels))
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: name))
}
