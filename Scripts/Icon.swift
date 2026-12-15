import AppKit

let target = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let width = base * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.scaleBy(x: CGFloat(width) / 1024, y: CGFloat(width) / 1024)
    let rect = NSRect(x: 88, y: 88, width: 848, height: 848)
    let tile = NSBezierPath(roundedRect: rect, xRadius: 193, yRadius: 193)
    cg.saveGState()
    cg.setShadow(
      offset: CGSize(width: 0, height: -15), blur: 30,
      color: NSColor.black.withAlphaComponent(0.32).cgColor)
    NSColor.black.setFill()
    tile.fill()
    cg.restoreGState()
    NSGradient(
      starting: NSColor(srgbRed: 0.11, green: 0.19, blue: 0.22, alpha: 1),
      ending: NSColor(srgbRed: 0.028, green: 0.053, blue: 0.085, alpha: 1))!.draw(
        in: tile, angle: -70)
    tile.lineWidth = 5
    NSColor.white.withAlphaComponent(0.22).setStroke()
    tile.stroke()
    let mid = CGPoint(x: 512, y: 512)
    func arc(_ r: CGFloat, _ w: CGFloat, _ start: Double, _ end: Double, _ color: NSColor) {
      cg.setStrokeColor(color.cgColor)
      cg.setLineWidth(w)
      cg.addArc(
        center: mid, radius: r, startAngle: start * Double.pi / 180,
        endAngle: end * Double.pi / 180, clockwise: false)
      cg.strokePath()
    }
    let mint = NSColor(srgbRed: 0.48, green: 0.93, blue: 0.81, alpha: 1)
    let blue = NSColor(srgbRed: 0.38, green: 0.7, blue: 1, alpha: 1)
    arc(274, 84, 96, 268, mint)
    arc(274, 84, 274, 326, blue)
    arc(274, 84, 332, 389, blue.withAlphaComponent(0.67))
    arc(274, 84, 395, 444, mint.withAlphaComponent(0.7))
    arc(151, 102, 99, 284, mint.withAlphaComponent(0.8))
    arc(151, 102, 294, 442, blue)
    let wedge = NSBezierPath()
    wedge.move(to: mid)
    wedge.line(to: NSPoint(x: 838, y: 733))
    wedge.line(to: NSPoint(x: 571, y: 572))
    wedge.close()
    NSColor.white.setFill()
    wedge.fill()
    context.flushGraphics()
    NSGraphicsContext.current = nil
    let suffix = scale == 1 ? "" : "@2x"
    try rep.representation(using: .png, properties: [:])!.write(
      to: target.appendingPathComponent("icon_\(base)x\(base)\(suffix).png"))
  }
}
