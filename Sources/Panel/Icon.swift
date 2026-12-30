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

    /// A steaming cup on a saucer. While the Mac is being kept awake it is full, with a shine, and the steam is solid.
    /// Otherwise it is empty and the steam is faint. Its size and place stay the same, so it never moves.
    static func cup(full: Bool) -> Piece {
        Piece(width: 17) { x in moved(x, 2) { drawCup(full: full) } }
    }

    /// 17 x 18 points.
    private nonisolated static func drawCup(full: Bool) {
        // The ink is slightly see-through, so draw it solid and fade the whole cup, or overlaps would show.
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setAlpha(ink.cgColor.alpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { context.endTransparencyLayer() }
        let solid = ink.withAlphaComponent(1)
        solid.set()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 14, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()

        let bowl = NSBezierPath()
        bowl.move(to: NSPoint(x: 0.75, y: 10.25))
        bowl.line(to: NSPoint(x: 13.25, y: 10.25))
        bowl.curve(to: NSPoint(x: 7, y: 3.25), controlPoint1: NSPoint(x: 13.25, y: 5.9), controlPoint2: NSPoint(x: 10.9, y: 3.25))
        bowl.curve(to: NSPoint(x: 0.75, y: 10.25), controlPoint1: NSPoint(x: 3.1, y: 3.25), controlPoint2: NSPoint(x: 0.75, y: 5.9))
        bowl.close()
        stroke(bowl, 1.5)
        stroke(curve((13.2, 9.4), (17.7, 10), (16.7, 5.1), (11.8, 5.3)), 1.5)  // the handle

        if full {
            bowl.fill()
            context.setBlendMode(.destinationOut)  // the shine is cut out
            stroke(curve((2.7, 8.3), (2.9, 7), (3.7, 5.9), (4.8, 5.2)), 1.2)
            context.setBlendMode(.normal)
        }

        solid.withAlphaComponent(full ? 1 : 0.3).set()
        for x in [4.6, 9.2] { stroke(curve((x, 12.7), (x + 1.9, 14.2), (x - 1.9, 15.4), (x, 16.8)), 1.3) }
    }

    private nonisolated static func curve(_ start: (Double, Double), _ control1: (Double, Double), _ control2: (Double, Double),
                                          _ end: (Double, Double)) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: start.0, y: start.1))
        path.curve(to: NSPoint(x: end.0, y: end.1), controlPoint1: NSPoint(x: control1.0, y: control1.1),
                   controlPoint2: NSPoint(x: control2.0, y: control2.1))
        return path
    }

    private nonisolated static func stroke(_ path: NSBezierPath, _ width: CGFloat) {
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }

    // Kept, because preparing them is slower than drawing everything else together.
    private static let bolt = symbol("bolt.fill", size: 9.5), plug = symbol("powerplug.portrait.fill", size: 10)

    private static func symbol(_ name: String, size: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .semibold).applying(.init(paletteColors: [ink])))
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
        let symbol: NSImage? = switch battery.source {
        case .battery: nil
        case .charging: bolt
        case .holding: plug
        }
        return Piece(width: words.width + 4 + 27) { x in
            words.draw(x)
            moved(x + words.width + 4, 5) { drawBattery(battery.percent, low: battery.isLow, symbol: symbol) }
        }
    }

    static let memorySteps = 12

    /// A bar that fills up with the memory in use. Its colour is macOS's verdict: green is fine, yellow is getting tight,
    /// and red is struggling.
    static func memory(fill: Int, _ pressure: MemoryPressure) -> Piece {
        Piece(width: 8) { x in
            moved(x, 3) {
                ink.withAlphaComponent(0.6).set()
                NSBezierPath(roundedRect: NSRect(x: 0.5, y: 0.5, width: 7, height: 15), xRadius: 2.5, yRadius: 2.5).stroke()
                pressure.color.set()
                NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 4, height: CGFloat(fill)), xRadius: 1, yRadius: min(1, CGFloat(fill) / 2)).fill()
            }
        }
    }

    /// 27 x 12 points.
    private nonisolated static func drawBattery(_ percent: Int, low: Bool, symbol: NSImage?) {
        ink.withAlphaComponent(0.6).set()
        let outline = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 0.5, width: 23, height: 11), xRadius: 3.5, yRadius: 3.5)
        outline.lineWidth = 1
        outline.stroke()
        NSBezierPath(roundedRect: NSRect(x: 25, y: 4, width: 2, height: 4), xRadius: 1, yRadius: 1).fill()
        (low ? NSColor.systemRed : .systemGreen).set()
        let level = max((20 * CGFloat(min(max(percent, 0), 100)) / 100).rounded(), 2)
        NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: level, height: 8), xRadius: min(2, level / 2), yRadius: 2).fill()

        guard let symbol else { return }
        let place = NSPoint(x: (12 - symbol.size.width / 2).rounded(), y: (6 - symbol.size.height / 2).rounded())
        for _ in 1...2 { symbol.draw(at: place, from: .zero, operation: .sourceOver, fraction: 1) }  // twice, to stand out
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

extension MemoryPressure {
    var color: NSColor {
        switch self {
        case .normal: .systemGreen
        case .high: .systemYellow
        case .critical: .systemRed
        }
    }
}
