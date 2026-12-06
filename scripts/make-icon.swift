// Draws the app icon (our own artwork: a brushed disc with a ring of twelve lights)
// into an .iconset folder. Usage: swift scripts/make-icon.swift <folder>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func colour(_ r: Double, _ g: Double, _ b: Double) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

func draw(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let size = CGFloat(pixels)
    let tile = NSRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 0.09, dy: size * 0.09)
    NSGradient(colors: [colour(0.17, 0.13, 0.29), colour(0.07, 0.07, 0.12)])!
        .draw(in: NSBezierPath(roundedRect: tile, xRadius: size * 0.18, yRadius: size * 0.18),
              angle: -90)
    let puck = tile.insetBy(dx: size * 0.1, dy: size * 0.1)
    NSGradient(colors: [colour(0.62, 0.64, 0.68), colour(0.27, 0.28, 0.32), colour(0.5, 0.51, 0.56)])!
        .draw(in: NSBezierPath(ovalIn: puck), angle: -60)
    let centre = NSPoint(x: puck.midX, y: puck.midY)
    let lights = [colour(1, 0.45, 0.40), colour(1, 0.70, 0.25), colour(0.15, 0.72, 0.68),
                  colour(0.52, 0.38, 0.95)]
    for hour in 0..<12 {
        let angle = CGFloat(hour) * .pi / 6
        let radius = puck.width * 0.35
        let dot = puck.width * 0.085
        let light = lights[hour / 3]
        let shadow = NSShadow()
        shadow.shadowColor = light
        shadow.shadowBlurRadius = dot * 0.9
        shadow.set()
        light.set()
        NSBezierPath(ovalIn: NSRect(
            x: centre.x + radius * sin(angle) - dot / 2,
            y: centre.y + radius * cos(angle) - dot / 2, width: dot, height: dot)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try draw(pixels: points).write(to: folder.appendingPathComponent("icon_\(points)x\(points).png"))
    try draw(pixels: points * 2)
        .write(to: folder.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
