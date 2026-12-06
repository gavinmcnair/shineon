import AppKit

enum ShineIcon {
    /// The Shine's face: twelve LED dots in a ring inside the round puck. A template
    /// image, so macOS tints it to match the menu bar.
    static let menuBar = image(lit: nil)

    /// The face with as many lights on as the goal is full, as the watch shows it.
    static func progress(_ fraction: Double) -> NSImage {
        image(lit: nil, filled: max(0, min(12, Int(fraction * 12))))
    }

    /// One step of the syncing animation: the dot at `frame` is brightest, with a
    /// fading tail behind it, like the lights on the Shine itself.
    static let spinning: [NSImage] = (0..<12).map { image(lit: $0) }

    private static func image(lit frame: Int?, filled: Int? = nil) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let centre = NSPoint(x: rect.midX, y: rect.midY)
            NSColor.black.withAlphaComponent(frame == nil ? 1 : 0.35).set()

            let rim = NSBezierPath(ovalIn: rect.insetBy(dx: 0.75, dy: 0.75))
            rim.lineWidth = 1
            rim.stroke()

            let ringRadius: CGFloat = 5.6
            for hour in 0..<12 {
                var alpha: CGFloat = 1
                var dot: CGFloat = 1.8
                if let filled {
                    // Hour 1 lights first and twelve last, clockwise.
                    let place = (hour + 11) % 12
                    alpha = place < filled ? 1 : 0.22
                    dot = place < filled ? 2.2 : 1.6
                }
                if let frame {
                    let behind = (frame - hour + 12) % 12
                    alpha = max(0.15, 1 - CGFloat(behind) * 0.17)
                    if behind < 2 { dot = 2.6 }
                }
                NSColor.black.withAlphaComponent(alpha).set()
                let angle = CGFloat(hour) * .pi / 6
                let x = centre.x + ringRadius * sin(angle)
                let y = centre.y + ringRadius * cos(angle)
                NSBezierPath(ovalIn: NSRect(
                    x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = frame == nil ? "Shine" : "Shine, syncing"
        return image
    }
}
