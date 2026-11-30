// Renders the app icon to an .iconset folder. Usage: swift make-icon.swift <out.iconset>
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func drawIcon(in ctx: CGContext) {
    // Apple icon grid: 824pt body centered on a 1024 canvas.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let radius: CGFloat = 185
    let shape = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.45))
    ctx.addPath(shape)
    ctx.setFillColor(rgb(0x14161B))
    ctx.fillPath()
    ctx.restoreGState()

    // Background gradient
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let bg = CGGradient(colorsSpace: space, colors: [rgb(0x2A3140), rgb(0x161A22), rgb(0x0E1015)] as CFArray,
                        locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Soft green glow behind the emblem
    let glow = CGGradient(colorsSpace: space, colors: [rgb(0x4ADE80, 0.28), rgb(0x4ADE80, 0)] as CFArray,
                          locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 512), startRadius: 0,
                           endCenter: CGPoint(x: 512, y: 512), endRadius: 420, options: [])

    // Top sheen
    let sheen = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF, 0.10), rgb(0xFFFFFF, 0)] as CFArray,
                           locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 640), options: [])

    // Green diamond
    let c = CGPoint(x: 512, y: 512), r: CGFloat = 318
    let diamond = CGMutablePath()
    diamond.move(to: CGPoint(x: c.x, y: c.y + r))
    diamond.addLine(to: CGPoint(x: c.x + r, y: c.y))
    diamond.addLine(to: CGPoint(x: c.x, y: c.y - r))
    diamond.addLine(to: CGPoint(x: c.x - r, y: c.y))
    diamond.closeSubpath()
    let rounded = diamond.copy(strokingWithWidth: 36, lineCap: .round, lineJoin: .round, miterLimit: 10)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: rgb(0x000000, 0.55))
    ctx.addPath(diamond); ctx.addPath(rounded)
    ctx.setFillColor(rgb(0x0B3B1C))
    ctx.fillPath(using: .winding)
    ctx.restoreGState()

    let inner = CGMutablePath()
    let ri = r - 26
    inner.move(to: CGPoint(x: c.x, y: c.y + ri))
    inner.addLine(to: CGPoint(x: c.x + ri, y: c.y))
    inner.addLine(to: CGPoint(x: c.x, y: c.y - ri))
    inner.addLine(to: CGPoint(x: c.x - ri, y: c.y))
    inner.closeSubpath()
    ctx.saveGState()
    ctx.addPath(inner); ctx.clip()
    let green = CGGradient(colorsSpace: space, colors: [rgb(0x86EFAC), rgb(0x22C55E), rgb(0x15803D)] as CFArray,
                           locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(green, start: CGPoint(x: 400, y: 820), end: CGPoint(x: 620, y: 200), options: [])
    // Facet: lighter upper-left half
    let facet = CGMutablePath()
    facet.move(to: CGPoint(x: c.x - ri, y: c.y)); facet.addLine(to: CGPoint(x: c.x, y: c.y + ri))
    facet.addLine(to: CGPoint(x: c.x + ri, y: c.y)); facet.closeSubpath()
    ctx.addPath(facet); ctx.setFillColor(rgb(0xFFFFFF, 0.10)); ctx.fillPath()
    ctx.restoreGState()

    // Bold "V" with small serifs
    let v = CGMutablePath()
    v.addLines(between: [
        CGPoint(x: 268, y: 668), CGPoint(x: 452, y: 668), CGPoint(x: 452, y: 618), CGPoint(x: 418, y: 618),
        CGPoint(x: 520, y: 400),
        CGPoint(x: 612, y: 618), CGPoint(x: 584, y: 618), CGPoint(x: 584, y: 668), CGPoint(x: 756, y: 668),
        CGPoint(x: 756, y: 618), CGPoint(x: 722, y: 618),
        CGPoint(x: 548, y: 262), CGPoint(x: 470, y: 262),
        CGPoint(x: 302, y: 618), CGPoint(x: 268, y: 618),
    ])
    v.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 16, color: rgb(0x000000, 0.5))
    ctx.addPath(v)
    ctx.setLineWidth(22); ctx.setLineJoin(.round)
    ctx.setStrokeColor(rgb(0x0B2614))
    ctx.drawPath(using: .fillStroke)
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(v); ctx.clip()
    let silver = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF), rgb(0xE5E9F0), rgb(0xAEB7C4)] as CFArray,
                            locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(silver, start: CGPoint(x: 512, y: 680), end: CGPoint(x: 512, y: 262), options: [])
    ctx.restoreGState()

    ctx.restoreGState()

    // Hairline edge highlight
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), cornerWidth: radius - 1.5,
                       cornerHeight: radius - 1.5, transform: nil))
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.10))
    ctx.setLineWidth(3)
    ctx.strokePath()
    ctx.restoreGState()
}

func render(pixels: Int) -> Data {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)
    ctx.interpolationQuality = .high
    drawIcon(in: ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try! render(pixels: size).write(to: URL(fileURLWithPath: "\(outDir)/icon_\(size)x\(size).png"))
    try! render(pixels: size * 2).write(to: URL(fileURLWithPath: "\(outDir)/icon_\(size)x\(size)@2x.png"))
}
print("Wrote \(outDir)")
