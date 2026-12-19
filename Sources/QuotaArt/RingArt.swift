import AppKit

/// Colours and drawing for the concentric ring icons. Order: Claude, Codex, Antigravity.
public enum RingArt {
    public static func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                blue: CGFloat(v & 0xff) / 255, alpha: a)
    }

    /// Gradient pairs (start, end) for each agent, tuned for the menu bar.
    public static func trayColors(dark: Bool) -> [(NSColor, NSColor)] {
        dark ? [(hex(0xffb36b), hex(0xff6a3d)), (hex(0x7fe3ff), hex(0x2f9dff)), (hex(0xfff08a), hex(0xffb800))]
             : [(hex(0xf58a3c), hex(0xd9481f)), (hex(0x22b2c8), hex(0x0a6fc0)), (hex(0xe9b100), hex(0xb87800))]
    }

    public static func iconColors(dark: Bool) -> [(NSColor, NSColor)] {
        dark ? [(hex(0xffb36b), hex(0xff7d55)), (hex(0x7fe3ff), hex(0x45b6ff)), (hex(0xfff08a), hex(0xffc53d))]
             : [(hex(0xf59a3c), hex(0xe0532a)), (hex(0x22b2c8), hex(0x0a7fd1)), (hex(0xe9b100), hex(0xc78600))]
    }

    /// Strokes an arc from 12 o'clock clockwise covering `fraction` of the circle, filled with a diagonal gradient.
    static func gradientArc(_ ctx: CGContext, center: CGPoint, radius: CGFloat, width: CGFloat, fraction: CGFloat,
                            colors: (NSColor, NSColor), box: CGRect) {
        guard fraction > 0.005 else { return }
        let path = CGMutablePath()
        let start = CGFloat.pi / 2
        path.addArc(center: center, radius: radius, startAngle: start, endAngle: start - 2 * .pi * min(fraction, 1),
                    clockwise: true)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [colors.0.cgColor, colors.1.cgColor] as CFArray, locations: [0, 1])!
        // Top-left to bottom-right, like the artifact's canvas gradient (y is flipped in CG).
        ctx.drawLinearGradient(grad, start: CGPoint(x: box.minX, y: box.maxY), end: CGPoint(x: box.maxX, y: box.minY),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    static func track(_ ctx: CGContext, center: CGPoint, radius: CGFloat, width: CGFloat, color: NSColor) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Menu bar glyph: three rings in a `size`-point square. `fractions` are remaining shares 0...1 (nil = no data).
    public static func drawTray(in ctx: CGContext, size: CGFloat, fractions: [CGFloat?], dark: Bool) {
        let box = CGRect(x: 0, y: 0, width: size, height: size)
        let c = CGPoint(x: size / 2, y: size / 2)
        let k = size / 54
        let cols = trayColors(dark: dark)
        let trackColor = dark ? NSColor(white: 1, alpha: 0.24) : NSColor(white: 0, alpha: 0.2)
        for (i, r) in [23.0, 15.5, 8.0].enumerated() {
            let radius = CGFloat(r) * k, w = 5.2 * k
            track(ctx, center: c, radius: radius, width: w, color: trackColor)
            if let f = fractions[safe: i], let f {
                gradientArc(ctx, center: c, radius: radius, width: w, fraction: f, colors: cols[i], box: box)
            }
        }
    }

    /// App icon: rings on an aluminium (light) or graphite (dark) rounded tile, in a `size`-pixel square.
    public static func drawAppIcon(in ctx: CGContext, size: CGFloat, dark: Bool) {
        let k = size / 256
        // Apple's macOS icon grid: an 824/1024 tile centred in the canvas.
        let tile = CGRect(x: 25 * k, y: 25 * k, width: 206 * k, height: 206 * k)
        let tilePath = CGPath(roundedRect: tile, cornerWidth: 46 * k, cornerHeight: 46 * k, transform: nil)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!

        // Soft drop shadow under the tile.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4 * k), blur: 10 * k,
                      color: NSColor(white: 0, alpha: dark ? 0.45 : 0.25).cgColor)
        ctx.addPath(tilePath)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(tilePath)
        ctx.clip()
        let bg = dark ? [hex(0x262b34).cgColor, hex(0x0a0c0f).cgColor] : [hex(0xffffff).cgColor, hex(0xdfe3e8).cgColor]
        ctx.drawLinearGradient(CGGradient(colorsSpace: space, colors: bg as CFArray, locations: [0, 1])!,
                               start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY),
                               options: [])
        // Warm radial glow in the top-left corner, as in the panel.
        let glow = [hex(0xff6e3c, dark ? 0.22 : 0.12).cgColor, hex(0xff6e3c, 0).cgColor]
        ctx.drawRadialGradient(CGGradient(colorsSpace: space, colors: glow as CFArray, locations: [0, 1])!,
                               startCenter: CGPoint(x: tile.minX + 40 * k, y: tile.maxY - 30 * k), startRadius: 0,
                               endCenter: CGPoint(x: tile.minX + 40 * k, y: tile.maxY - 30 * k), endRadius: 170 * k,
                               options: [])
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(tilePath)
        ctx.setStrokeColor((dark ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0, alpha: 0.08)).cgColor)
        ctx.setLineWidth(2 * k)
        ctx.strokePath()
        ctx.restoreGState()

        let c = CGPoint(x: 128 * k, y: 128 * k)
        let cols = iconColors(dark: dark)
        let trackColor = dark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.07)
        for (i, (r, frac)) in [(79.0, 0.8), (57.0, 0.625), (35.0, 0.425)].enumerated() {
            track(ctx, center: c, radius: CGFloat(r) * k, width: 16.5 * k, color: trackColor)
            gradientArc(ctx, center: c, radius: CGFloat(r) * k, width: 16.5 * k, fraction: CGFloat(frac), colors: cols[i],
                        box: CGRect(x: 0, y: 0, width: size, height: size))
        }
    }

    /// Renders the app icon to an NSImage of `pixels` square.
    public static func appIconImage(pixels: Int, dark: Bool) -> NSImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        if let ctx = NSGraphicsContext.current?.cgContext {
            drawAppIcon(in: ctx, size: CGFloat(pixels), dark: dark)
        }
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: NSSize(width: pixels, height: pixels))
        img.addRepresentation(rep)
        return img
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
