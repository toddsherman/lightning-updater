import AppKit

// Render the same vector mark at all macOS icon sizes.
func drawIcon(_ size: Int, to path: String) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 193, yRadius: 193)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -16), blur: 25,
                      color: NSColor.black.withAlphaComponent(0.25).cgColor)
    NSColor.systemBlue.setFill()
    tile.fill()
    context.restoreGState()
    NSGradient(starting: NSColor(srgbRed: 0.12, green: 0.66, blue: 1, alpha: 1),
               ending: NSColor(srgbRed: 0.12, green: 0.21, blue: 0.84, alpha: 1))!.draw(in: tile, angle: -68)
    NSColor.white.withAlphaComponent(0.26).setStroke()
    tile.lineWidth = 4
    tile.stroke()
    let stroke = NSBezierPath()
    for angle in [CGFloat(25), CGFloat(205)] {
        stroke.move(to: NSPoint(x: 512 + 290*cos(angle * .pi/180), y: 512 + 290*sin(angle * .pi/180)))
        stroke.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: 290, startAngle: angle, endAngle: angle+107)
    }
    stroke.lineCapStyle = .round
    stroke.lineWidth = 58
    NSColor.white.withAlphaComponent(0.6).setStroke()
    stroke.stroke()
    let bolt = NSBezierPath()
    bolt.move(to: NSPoint(x: 607, y: 790))
    for (x, y) in [(340, 473), (493, 473), (415, 234), (684, 551), (530, 551)] {
        bolt.line(to: NSPoint(x: x,y: y))
    }
    bolt.close()
    bolt.lineJoinStyle = .round
    bolt.lineWidth = 26
    NSColor.white.setFill()
    NSColor.white.setStroke()
    bolt.fill()
    bolt.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let directory = CommandLine.arguments[1]
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 1 ? "" : "@2x"
        try drawIcon(size * scale, to: "\(directory)/icon_\(size)x\(size)\(suffix).png")
    }
}
