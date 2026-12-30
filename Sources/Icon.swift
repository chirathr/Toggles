import AppKit

/// Pictures for the menu bar. The main one is two switches; the lower one is on while the Mac is being kept awake.
@MainActor
enum Icon {
    static let normal = make(awake: false)
    static let awake = make(awake: true)

    private static let fullCup = drawCup(full: true), emptyCup = drawCup(full: false)
    static func cup(full: Bool) -> NSImage { full ? fullCup : emptyCup }

    private static func drawCup(full: Bool) -> NSImage {
        let image = NSImage(systemSymbolName: full ? "cup.and.saucer.fill" : "cup.and.saucer", accessibilityDescription: nil) ?? NSImage()
        image.isTemplate = true
        return image
    }

    /// One line, or two small ones. `widest` keeps the width steady as the numbers change.
    static func text(_ rows: [String], widest: String = "", color: NSColor? = nil) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: rows.count > 1 ? 9 : 12, weight: rows.count > 1 ? .medium : .regular)
        let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color ?? .black]
        let width = (rows + [widest]).map { ($0 as NSString).size(withAttributes: style).width }.max() ?? 0
        let image = NSImage(size: NSSize(width: ceil(width), height: 22), flipped: false) { _ in
            for (index, row) in rows.enumerated() {
                let height = (row as NSString).size(withAttributes: style).height
                let middle: CGFloat = rows.count == 1 ? 11 : index == 0 ? 16 : 6
                (row as NSString).draw(at: NSPoint(x: 0, y: middle - height / 2), withAttributes: style)
            }
            return true
        }
        image.isTemplate = color == nil
        return image
    }

    /// The percentage, the time when there is one, and a battery. Red when low.
    static func battery(_ battery: MacBattery) -> NSImage {
        let color: NSColor? = battery.isLow ? .systemRed : nil
        let words = text(["\(battery.percent)%", battery.time].compactMap { $0 }, color: color)
        let settings = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular).applying(.init(paletteColors: [color ?? .black]))
        let picture = NSImage(systemSymbolName: batterySymbol(percent: battery.percent, charging: battery.charging), accessibilityDescription: nil)?
            .withSymbolConfiguration(settings) ?? NSImage()
        let image = NSImage(size: NSSize(width: words.size.width + 4 + picture.size.width, height: 22), flipped: false) { _ in
            words.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
            picture.draw(at: NSPoint(x: words.size.width + 4, y: 11 - picture.size.height / 2), from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        image.isTemplate = color == nil
        return image
    }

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
