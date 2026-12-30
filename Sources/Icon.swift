import AppKit

/// Draws the menu bar item.
@MainActor
enum Icon {
    /// Part of the picture. It is 22 points high, and `draw` gets its left edge.
    struct Piece {
        let width: CGFloat
        let draw: (CGFloat) -> Void
    }

    /// Black or white, to suit the menu bar. It is worked out when drawing.
    private nonisolated static var ink: NSColor { .labelColor }

    static let gap: CGFloat = 9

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
        Piece(width: 21) { x in
            let look = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular).applying(.init(paletteColors: [ink]))
            guard let picture = NSImage(systemSymbolName: full ? "cup.and.saucer.fill" : "cup.and.saucer", accessibilityDescription: nil)?
                .withSymbolConfiguration(look) else { return }
            let place = NSPoint(x: x + (21 - picture.size.width) / 2, y: 11 - picture.size.height / 2)
            for _ in 1...2 { picture.draw(at: place, from: .zero, operation: .sourceOver, fraction: 1) }  // twice, to match the text
        }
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

    /// One line, or two small ones.
    static func text(_ rows: [String]) -> Piece {
        let small = rows.count > 1
        let font = NSFont.monospacedDigitSystemFont(ofSize: small ? 9 : 12, weight: small ? .medium : .regular)
        let sizes = rows.map { ($0 as NSString).size(withAttributes: [.font: font]) }
        let width = ceil(sizes.map(\.width).max() ?? 0)
        return Piece(width: width) { x in
            for (index, row) in rows.enumerated() {
                let middle: CGFloat = small ? (index == 0 ? 16 : 6) : 11
                (row as NSString).draw(at: NSPoint(x: x + (width - sizes[index].width) / 2, y: middle - sizes[index].height / 2),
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
        return Piece(width: words.width + 4 + 26) { x in
            words.draw(x)
            moved(x + words.width + 4, 5) { drawBattery(battery.percent, low: battery.isLow, symbol: symbol) }
        }
    }

    /// 26 x 12 points.
    private nonisolated static func drawBattery(_ percent: Int, low: Bool, symbol: String?) {
        let context = NSGraphicsContext.current!.cgContext
        context.beginTransparencyLayer(auxiliaryInfo: nil)  // so that the gap around the symbol cuts only the battery
        ink.withAlphaComponent(0.55).set()
        let outline = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 0.5, width: 22.5, height: 11), xRadius: 3.5, yRadius: 3.5)
        outline.lineWidth = 1
        outline.stroke()
        NSBezierPath(roundedRect: NSRect(x: 24.2, y: 4, width: 1.6, height: 4), xRadius: 0.8, yRadius: 0.8).fill()
        (low ? NSColor.systemRed : .systemGreen).set()
        let level = max(19.5 * CGFloat(min(max(percent, 0), 100)) / 100, 2)
        NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: level, height: 8), xRadius: min(2, level / 2), yRadius: 2).fill()

        let look = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .bold).applying(.init(paletteColors: [ink]))
        if let symbol, let picture = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(look) {
            let place = NSPoint(x: 11.75 - picture.size.width / 2, y: 6 - picture.size.height / 2)
            for angle in stride(from: 0.0, to: 2 * .pi, by: .pi / 6) {
                picture.draw(at: NSPoint(x: place.x + 1.3 * cos(angle), y: place.y + 1.3 * sin(angle)), from: .zero, operation: .destinationOut, fraction: 1)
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
