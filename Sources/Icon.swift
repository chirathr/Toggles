import AppKit

/// The menu bar icon: two switches. The lower one is on while the Mac is being kept awake.
@MainActor
enum Icon {
    static let normal = make(awake: false)
    static let awake = make(awake: true)

    private static func make(awake: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            drawSwitch(y: 9.8, on: true)
            drawSwitch(y: 1.2, on: awake)
            return true
        }
        image.isTemplate = true  // macOS colours it to suit the menu bar
        image.accessibilityDescription = awake ? "Toggles, keeping the Mac awake" : "Toggles"
        return image
    }

    private nonisolated static func drawSwitch(y: CGFloat, on: Bool) {
        NSColor.black.set()
        if on {
            let shape = NSBezierPath(roundedRect: NSRect(x: 1.2, y: y, width: 15.6, height: 7), xRadius: 3.5, yRadius: 3.5)
            shape.appendOval(in: NSRect(x: 11.1, y: y + 1.3, width: 4.4, height: 4.4))  // a hole for the knob
            shape.windingRule = .evenOdd
            shape.fill()
        } else {
            let outline = NSBezierPath(roundedRect: NSRect(x: 1.85, y: y + 0.65, width: 14.3, height: 5.7), xRadius: 2.85, yRadius: 2.85)
            outline.lineWidth = 1.3
            outline.stroke()
            NSBezierPath(ovalIn: NSRect(x: 3.3, y: y + 2, width: 3, height: 3)).fill()
        }
    }
}
