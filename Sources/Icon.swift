import AppKit

/// Draws the menu bar item. Edges sit on whole points, so that they stay sharp on standard-resolution screens too.
@MainActor
enum Icon {
    /// Part of the picture. It is 22 points high, and `draw` gets its left edge.
    struct Piece {
        let width: CGFloat
        let draw: (CGFloat) -> Void
    }

    /// Black or white, to suit the menu bar. It is worked out when drawing.
    private nonisolated static var ink: NSColor { .labelColor }

    static let gap: CGFloat = 8

    static func joined(_ pieces: [Piece]) -> NSImage {
        let width = pieces.map(\.width).reduce(0, +) + gap * CGFloat(max(pieces.count - 1, 0))
        let gap = gap
        let image = NSImage(size: NSSize(width: ceil(width), height: 22), flipped: false) { _ in
            var x: CGFloat = 0
            for piece in pieces {
                piece.draw(x)
                x += piece.width + gap
            }
            return true
        }
        image.cacheMode = .never  // the menu bar can be light on one screen and dark on another
        return image
    }

    /// Full while the Mac is being kept awake.
    static func cup(full: Bool) -> Piece {
        let name = full ? "mug.fill" : "mug"
        return Piece(width: 16) { x in
            guard let picture = symbol(name, size: 14, weight: .medium) else { return }
            let place = NSPoint(x: (x + (16 - picture.size.width) / 2).rounded(), y: (11 - picture.size.height / 2).rounded())
            for _ in 1...2 { picture.draw(at: place, from: .zero, operation: .sourceOver, fraction: 1) }  // twice, to match the text
        }
    }

    private nonisolated static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight).applying(.init(paletteColors: [ink])))
    }

    /// Two switches, for when there is nothing else to click to open the panel.
    static func switches(awake: Bool) -> Piece {
        Piece(width: 16) { x in
            moved(x - 1, 2) {
                drawSwitch(y: 9.8, on: true)
                drawSwitch(y: 1.2, on: awake)
            }
        }
    }

    /// The narrow version of the system font, with digits of equal width so that the text doesn't shift about.
    private static func condensed(_ size: CGFloat) -> NSFont {
        let font = NSFont.systemFont(ofSize: size, weight: .semibold, width: .condensed)
        let digits: [NSFontDescriptor.FeatureKey: Int] = [.typeIdentifier: kNumberSpacingType, .selectorIdentifier: kMonospacedNumbersSelector]
        return NSFont(descriptor: font.fontDescriptor.addingAttributes([.featureSettings: [digits]]), size: size) ?? font
    }

    /// One large line, or two that fill the height.
    static func text(_ rows: [String]) -> Piece {
        let two = rows.count > 1
        let font = condensed(two ? 11.5 : 14.5)
        let widths = rows.map { ($0 as NSString).size(withAttributes: [.font: font]).width }
        let width = ceil(widths.max() ?? 0)
        let baselines: [CGFloat] = two ? [12, 2] : [6]
        return Piece(width: width) { x in
            for (index, row) in rows.prefix(2).enumerated() {
                (row as NSString).draw(at: NSPoint(x: (x + (width - widths[index]) / 2).rounded(), y: baselines[index] + font.descender),
                                       withAttributes: [.font: font, .foregroundColor: ink])
            }
        }
    }

    /// The percentage, the time when there is one, and a battery that is green, or red when low.
    /// A bolt means charging, and a plug means plugged in but holding.
    static func battery(_ battery: MacBattery) -> Piece {
        let words = text(["\(battery.percent)%", battery.time].compactMap { $0 })
        let symbol: String? = switch battery.source {
        case .battery: nil
        case .charging: "bolt.fill"
        case .holding: "powerplug.portrait.fill"
        }
        return Piece(width: words.width + 4 + 31) { x in
            words.draw(x)
            moved(x + words.width + 4, 4) { drawBattery(battery.percent, low: battery.isLow, symbol: symbol) }
        }
    }

    /// 31 x 14 points.
    private nonisolated static func drawBattery(_ percent: Int, low: Bool, symbol name: String?) {
        let context = NSGraphicsContext.current!.cgContext
        context.beginTransparencyLayer(auxiliaryInfo: nil)  // so that the gap around the symbol cuts only the battery
        ink.withAlphaComponent(0.6).set()
        let outline = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 0.5, width: 27, height: 13), xRadius: 4, yRadius: 4)
        outline.lineWidth = 1
        outline.stroke()
        NSBezierPath(roundedRect: NSRect(x: 29, y: 4, width: 2, height: 6), xRadius: 1, yRadius: 1).fill()
        (low ? NSColor.systemRed : .systemGreen).set()
        let level = max((24 * CGFloat(min(max(percent, 0), 100)) / 100).rounded(), 2)
        NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: level, height: 10), xRadius: min(2.5, level / 2), yRadius: 2.5).fill()

        if let name, let picture = symbol(name, size: 13, weight: .semibold) {
            let place = NSPoint(x: (14 - picture.size.width / 2).rounded(), y: (7 - picture.size.height / 2).rounded())
            for angle in stride(from: 0.0, to: 2 * .pi, by: .pi / 8) {
                picture.draw(at: NSPoint(x: place.x + 1.5 * cos(angle), y: place.y + 1.5 * sin(angle)), from: .zero, operation: .destinationOut, fraction: 1)
            }
            for _ in 1...2 { picture.draw(at: place, from: .zero, operation: .sourceOver, fraction: 1) }  // twice, to stand out
        }
        context.endTransparencyLayer()
    }

    private nonisolated static func moved(_ x: CGFloat, _ y: CGFloat, _ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: x, yBy: y)
        transform.concat()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }

    private nonisolated static func drawSwitch(y: CGFloat, on: Bool) {
        ink.set()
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
