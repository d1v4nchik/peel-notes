import AppKit

// Draws Peel's app icon (a happy sticky note) as a 1024px PNG.
let output = CommandLine.arguments[1]

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let graphics = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = graphics
let ctx = graphics.cgContext

// Rounded tile.
let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.28))
ctx.addPath(tile)
ctx.setFillColor(rgb(0xFFC4D6))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tile)
ctx.clip()
let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                          colors: [rgb(0xFFE4EE), rgb(0xFFB3CC)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
ctx.restoreGState()

/// A sticky note with its bottom-right corner curling up.
func sticky(center: CGPoint, side: CGFloat, degrees: CGFloat, paper: UInt32, edge: UInt32, face: Bool) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: degrees * .pi / 180)
    let h = side / 2
    let fold = side * 0.26
    let r = side * 0.085

    let sheet = CGMutablePath()
    sheet.move(to: CGPoint(x: -h + r, y: h))
    sheet.addLine(to: CGPoint(x: h - r, y: h))
    sheet.addArc(tangent1End: CGPoint(x: h, y: h), tangent2End: CGPoint(x: h, y: h - r), radius: r)
    sheet.addLine(to: CGPoint(x: h, y: -h + fold))
    sheet.addLine(to: CGPoint(x: h - fold, y: -h))
    sheet.addLine(to: CGPoint(x: -h + r, y: -h))
    sheet.addArc(tangent1End: CGPoint(x: -h, y: -h), tangent2End: CGPoint(x: -h, y: -h + r), radius: r)
    sheet.addLine(to: CGPoint(x: -h, y: h - r))
    sheet.addArc(tangent1End: CGPoint(x: -h, y: h), tangent2End: CGPoint(x: -h + r, y: h), radius: r)
    sheet.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: rgb(0x7A2B4A, 0.30))
    ctx.addPath(sheet)
    ctx.setFillColor(rgb(paper))
    ctx.fillPath()
    ctx.restoreGState()

    // The curl.
    let curl = CGMutablePath()
    curl.move(to: CGPoint(x: h - fold, y: -h))
    curl.addLine(to: CGPoint(x: h - fold + r * 0.5, y: -h + fold - r * 0.5))
    curl.addQuadCurve(to: CGPoint(x: h, y: -h + fold), control: CGPoint(x: h - fold + r * 0.6, y: -h + fold))
    curl.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: -4, height: 6), blur: 12, color: rgb(0x000000, 0.18))
    ctx.addPath(curl)
    ctx.setFillColor(rgb(edge))
    ctx.fillPath()
    ctx.restoreGState()

    if face {
        let ink = rgb(0x4A3B32)
        ctx.setFillColor(ink)
        for x in [-side * 0.17, side * 0.17] {
            ctx.fillEllipse(in: CGRect(x: x - 21, y: side * 0.04 - 26, width: 42, height: 52))
        }
        ctx.setFillColor(rgb(0xFFFFFF, 0.9))
        for x in [-side * 0.17, side * 0.17] {
            ctx.fillEllipse(in: CGRect(x: x + 2, y: side * 0.04 + 4, width: 13, height: 13))
        }
        ctx.setFillColor(rgb(0xFF8FB0, 0.75))
        for x in [-side * 0.31, side * 0.31] {
            ctx.fillEllipse(in: CGRect(x: x - 36, y: -side * 0.115 - 20, width: 72, height: 40))
        }
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(15)
        ctx.setLineCap(.round)
        ctx.addArc(center: CGPoint(x: 0, y: -side * 0.045), radius: 36, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
        ctx.strokePath()
    }
    ctx.restoreGState()
}

sticky(center: CGPoint(x: 560, y: 545), side: 470, degrees: 11, paper: 0xCFF2DC, edge: 0xA9E0BF, face: false)
sticky(center: CGPoint(x: 500, y: 505), side: 500, degrees: -6, paper: 0xFFF2A8, edge: 0xF6DB78, face: true)

// A little heart floating off the corner.
let config = NSImage.SymbolConfiguration(pointSize: 120, weight: .bold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(srgbRed: 1, green: 0.38, blue: 0.58, alpha: 1)]))
if let heart = NSImage(systemSymbolName: "heart.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
    ctx.saveGState()
    ctx.translateBy(x: 742, y: 748)
    ctx.rotate(by: -14 * .pi / 180)
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: rgb(0x7A2B4A, 0.25))
    let size = heart.size
    heart.draw(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
    ctx.restoreGState()
}

graphics.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
