// Draws Icon/Toggles.icns, the icon in Finder and System Settings. Only needed when changing the design:
//   swift Icon/make.swift && iconutil -c icns build/Toggles.iconset -o Icon/Toggles.icns
import AppKit

let folder = "build/Toggles.iconset"
try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

func draw() {  // on a 1024 x 1024 canvas
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.36, green: 0.42, blue: 0.95, alpha: 1), ending: NSColor(srgbRed: 0.20, green: 0.20, blue: 0.62, alpha: 1))!.draw(in: tile, angle: -90)
    func drawSwitch(y: CGFloat, on: Bool) {
        (on ? NSColor(srgbRed: 0.30, green: 0.85, blue: 0.48, alpha: 1) : NSColor(white: 1, alpha: 0.28)).set()
        NSBezierPath(roundedRect: NSRect(x: 262, y: y, width: 500, height: 224), xRadius: 112, yRadius: 112).fill()
        NSColor.white.set()
        NSBezierPath(ovalIn: NSRect(x: on ? 564 : 286, y: y + 24, width: 176, height: 176)).fill()
    }
    drawSwitch(y: 540, on: true)
    drawSwitch(y: 260, on: false)
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw()
        NSGraphicsContext.current!.flushGraphics()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name)"))
    }
}
