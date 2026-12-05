import AppKit

enum ShineIcon {
    /// The Shine's face: twelve LED dots in a ring inside the round puck. A template
    /// image, so macOS tints it to match the menu bar.
    static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let centre = NSPoint(x: rect.midX, y: rect.midY)
            NSColor.black.set()

            let rim = NSBezierPath(ovalIn: rect.insetBy(dx: 0.75, dy: 0.75))
            rim.lineWidth = 1
            rim.stroke()

            let ringRadius: CGFloat = 5.6
            let dot: CGFloat = 1.8
            for hour in 0..<12 {
                let angle = CGFloat(hour) * .pi / 6
                let x = centre.x + ringRadius * sin(angle)
                let y = centre.y + ringRadius * cos(angle)
                NSBezierPath(ovalIn: NSRect(
                    x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Shine"
        return image
    }()
}
