import AppKit
import ImageIO

// Normalized artwork for both the menu's small mark and the Finder icon.
func paint(_ pixels: Int) {
    let unit = CGFloat(pixels) / 1024
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: unit, y: unit)
    let tiny = pixels < 64
    func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
    func gradient(_ colors: [NSColor], _ from: CGPoint, _ to: CGPoint) {
        NSGradient(colors: colors)!.draw(from: from, to: to, options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
    }
    func glow(_ at: CGPoint, _ radius: CGFloat, _ hex: Int, _ alpha: CGFloat) {
        NSGradient(colors: [color(hex, alpha), color(hex, 0)])!.draw(fromCenter: at, radius: 0,
            toCenter: at, radius: radius, options: [])
    }

    let edge = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 194, yRadius: 194)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 21, color: color(0x001526, 0.32).cgColor)
    color(0x072039).setFill()
    edge.fill()
    ctx.restoreGState()
    ctx.saveGState()
    edge.addClip()
    gradient([color(0x1C7279), color(0x0C3547), color(0x091932)], CGPoint(x: 275,y: 933), CGPoint(x: 710,y: 104))
    glow(CGPoint(x: 140,y: 955), 663, 0x35EBDB, 0.44)
    glow(CGPoint(x: 839,y: 166), 515, 0x1154C6, 0.36)
    if !tiny {
        color(0xD2FFF9, 0.32).setStroke()
        edge.lineWidth = 10
        edge.stroke()
        glow(CGPoint(x: 330,y: 800), 310, 0x48D0FF, 0.24)
    }
    let center = CGPoint(x: 512, y: 512)
    let radius: CGFloat = 273
    let width: CGFloat = tiny ? 97 : 80
    // The open sweep leaves room for a warm session marker.
    let sweep = NSBezierPath()
    sweep.appendArc(withCenter: center, radius: radius, startAngle: 91, endAngle: -203, clockwise: true)
    sweep.lineWidth = width
    sweep.lineCapStyle = .round
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -15), blur: 20, color: color(0x000E28, 0.52).cgColor)
    color(0x168FBD).setStroke()
    sweep.stroke()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addArc(center: center, radius: radius, startAngle: 91 * .pi / 180, endAngle: -203 * .pi / 180, clockwise: true)
    ctx.setLineWidth(width)
    ctx.setLineCap(.round)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    gradient([color(0xC2FFF3),color(0x3CEFD1),color(0x15AFEE),color(0x79B4FF)],
             CGPoint(x: 518,y: 820), CGPoint(x: 317,y: 355))
    glow(CGPoint(x: 266,y: 590), 285, 0xA0BDFF, 0.75)
    ctx.restoreGState()
    let dot = CGPoint(x: 357,y: 737)
    let dr: CGFloat = tiny ? 56 : 48
    let marker = NSBezierPath(ovalIn: CGRect(x: dot.x-dr, y: dot.y-dr, width: 2*dr, height: 2*dr))
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 11, color: color(0x003252, 0.45).cgColor)
    color(0xFFAC44).setFill()
    marker.fill()
    ctx.restoreGState()
    ctx.saveGState()
    marker.addClip()
    gradient([color(0xFFE997), color(0xFF9E37)], CGPoint(x: 349,y: 780), CGPoint(x: 364,y: 680))
    ctx.restoreGState()
    let hands = NSBezierPath()
    hands.move(to: CGPoint(x: 393, y: 541))
    hands.line(to: CGPoint(x: 493, y: 449))
    hands.line(to: CGPoint(x: 647, y: 635))
    hands.lineWidth = tiny ? 96 : 78
    hands.lineCapStyle = .round
    hands.lineJoinStyle = .round
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 15, color: color(0x000F2C, 0.42).cgColor)
    color(0xF1FFFF).setStroke()
    hands.stroke()
    ctx.restoreGState()
}

let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        // Use high precision for the gradients, then round once to PNG8 channels.
        // Direct 8-bit shading adds dithering that dominates the large icon sizes.
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: pixels >= 128 ? 16 : 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        paint(pixels)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        let file = destination.appendingPathComponent(name)
        let writer = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
        let options = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGCompressionFilter: 248]]
        var image = bitmap.cgImage!
        if pixels >= 128 {
            let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
                              space: image.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
            image = ctx.makeImage()!
        }
        CGImageDestinationAddImage(writer, image, options as CFDictionary)
        precondition(CGImageDestinationFinalize(writer))
    }
}
