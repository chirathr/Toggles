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

    /// An espresso cup on a saucer. It is full and steaming while the Mac is being kept awake.
    static func cup(full: Bool) -> Piece {
        // Without steam it is shorter, so it sits higher to stay centred.
        Piece(width: 15) { x in moved(x, full ? 3 : 6) { drawCup(full: full) } }
    }

    /// 15 x 10 points, or 16 high with the steam.
    private nonisolated static func drawCup(full: Bool) {
        // The ink is slightly see-through, so draw it solid and fade the whole cup, or overlaps would show.
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setAlpha(ink.cgColor.alpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { context.endTransparencyLayer() }
        ink.withAlphaComponent(1).set()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 12, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()
        let bowl = NSBezierPath()
        bowl.move(to: NSPoint(x: 0.75, y: 9.25))
        bowl.line(to: NSPoint(x: 11.25, y: 9.25))
        bowl.curve(to: NSPoint(x: 6, y: 3.25), controlPoint1: NSPoint(x: 11.25, y: 5.5), controlPoint2: NSPoint(x: 9.25, y: 3.25))
        bowl.curve(to: NSPoint(x: 0.75, y: 9.25), controlPoint1: NSPoint(x: 2.75, y: 3.25), controlPoint2: NSPoint(x: 0.75, y: 5.5))
        bowl.close()
        if full { bowl.fill() }
        let handle = NSBezierPath()
        handle.move(to: NSPoint(x: 11.2, y: 8.6))
        handle.curve(to: NSPoint(x: 9.9, y: 5), controlPoint1: NSPoint(x: 15.4, y: 9.2), controlPoint2: NSPoint(x: 14.4, y: 4.8))
        var lines = [bowl, handle]
        if full {
            lines += [4, 8].map { x in
                let steam = NSBezierPath()
                steam.move(to: NSPoint(x: x, y: 11.75))
                steam.curve(to: NSPoint(x: x, y: 15.4), controlPoint1: NSPoint(x: x + 1.6, y: 13), controlPoint2: NSPoint(x: x - 1.6, y: 14.2))
                return steam
            }
        }
        for line in lines {
            line.lineWidth = line === bowl || line === handle ? 1.5 : 1.2
            line.lineCapStyle = .round
            line.lineJoinStyle = .round
            line.stroke()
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

    /// One large line, or two that fill the height. It is at least as wide as `widest`, so that the item keeps its width
    /// as the numbers change.
    static func text(_ rows: [String], widest: String = "") -> Piece {
        let two = rows.count > 1
        let font = NSFont.monospacedDigitSystemFont(ofSize: two ? 10 : 13, weight: .medium)
        let widths = rows.map { ($0 as NSString).size(withAttributes: [.font: font]).width }
        let width = ceil(max(widths.max() ?? 0, (widest as NSString).size(withAttributes: [.font: font]).width))
        let baselines: [CGFloat] = two ? [12, 3] : [6]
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
        return Piece(width: words.width + 4 + 27) { x in
            words.draw(x)
            moved(x + words.width + 4, 5) { drawBattery(battery.percent, low: battery.isLow, symbol: symbol) }
        }
    }

    /// 27 x 12 points.
    private nonisolated static func drawBattery(_ percent: Int, low: Bool, symbol name: String?) {
        ink.withAlphaComponent(0.6).set()
        let outline = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 0.5, width: 23, height: 11), xRadius: 3.5, yRadius: 3.5)
        outline.lineWidth = 1
        outline.stroke()
        NSBezierPath(roundedRect: NSRect(x: 25, y: 4, width: 2, height: 4), xRadius: 1, yRadius: 1).fill()
        (low ? NSColor.systemRed : .systemGreen).set()
        let level = max((20 * CGFloat(min(max(percent, 0), 100)) / 100).rounded(), 2)
        NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: level, height: 8), xRadius: min(2, level / 2), yRadius: 2).fill()

        guard let name, let picture = symbol(name, size: name.hasPrefix("powerplug") ? 10 : 9.5, weight: .semibold) else { return }
        let place = NSPoint(x: (12 - picture.size.width / 2).rounded(), y: (6 - picture.size.height / 2).rounded())
        for _ in 1...2 { picture.draw(at: place, from: .zero, operation: .sourceOver, fraction: 1) }  // twice, to stand out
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
