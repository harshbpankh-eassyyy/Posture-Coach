import AppKit

let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let background = NSColor(srgbRed: 0.075, green: 0.13, blue: 0.10, alpha: 1).cgColor
let top = NSColor(srgbRed: 0.15, green: 0.26, blue: 0.20, alpha: 1).cgColor
let mint = NSColor(srgbRed: 0.70, green: 0.95, blue: 0.79, alpha: 1).cgColor

func render(size: Int) -> Data {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)

    let tile = CGPath(roundedRect: CGRect(x: 100, y: 106, width: 824, height: 824),
                      cornerWidth: 182, cornerHeight: 182, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 23, color: NSColor.black.withAlphaComponent(0.32).cgColor)
    ctx.setFillColor(background)
    ctx.addPath(tile)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(tile)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: colorSpace, colors: [background, top] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 106), end: CGPoint(x: 512, y: 930), options: [])

    ctx.setStrokeColor(mint.copy(alpha: 0.24)!)
    ctx.setLineWidth(12)
    ctx.setLineCap(.round)
    for (x, y, dx, dy) in [(285.0, 290.0, 1.0, 1.0), (739, 290, -1, 1), (285, 745, 1, -1), (739, 745, -1, -1)] {
        ctx.move(to: CGPoint(x: x + 65 * dx, y: y))
        ctx.addLine(to: CGPoint(x: x, y: y))
        ctx.addLine(to: CGPoint(x: x, y: y + 65 * dy))
    }
    ctx.strokePath()

    ctx.setFillColor(mint)
    ctx.fillEllipse(in: CGRect(x: 447, y: 638, width: 106, height: 106))
    ctx.setStrokeColor(mint)
    ctx.setLineWidth(48)
    ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: 487, y: 594))
    ctx.addLine(to: CGPoint(x: 474, y: 461))
    ctx.addLine(to: CGPoint(x: 596, y: 461))
    ctx.addLine(to: CGPoint(x: 628, y: 351))
    ctx.move(to: CGPoint(x: 490, y: 574))
    ctx.addLine(to: CGPoint(x: 542, y: 522))
    ctx.addLine(to: CGPoint(x: 603, y: 522))
    ctx.strokePath()

    ctx.setStrokeColor(mint.copy(alpha: 0.55)!)
    ctx.setLineWidth(27)
    ctx.move(to: CGPoint(x: 421, y: 538))
    ctx.addLine(to: CGPoint(x: 411, y: 414))
    ctx.addLine(to: CGPoint(x: 554, y: 414))
    ctx.move(to: CGPoint(x: 491, y: 414))
    ctx.addLine(to: CGPoint(x: 491, y: 337))
    ctx.strokePath()
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(size: size).write(to: destination.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size: size * 2).write(to: destination.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
