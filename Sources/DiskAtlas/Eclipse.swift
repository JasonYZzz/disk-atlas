import AtlasCore
import SwiftUI

/// A sector always spans the same fraction as its row, even when the rim is textured.
struct Eclipse: View {
  let node: Node?
  let volume: Volume?
  let open: (Node) -> Void
  var browse: () -> Void = {}
  @Binding var hovered: Int?
  private let t = Theme.eclipse

  private struct Sector: Identifiable {
    let id: Int
    let start: Double
    let end: Double
    let color: Color
    let item: Node?
  }

  private var sectors: [Sector] {
    guard let node else {
      guard let volume, volume.capacity > 0 else { return [] }
      let free = min(1, Double(volume.available) / Double(volume.capacity))
      return [
        Sector(id: 0, start: 0, end: free, color: t.swatch(0), item: nil),
        Sector(id: 1, start: free, end: 1, color: Color(hex: 0x864365), item: nil),
      ]
    }
    guard node.bytes > 0 else { return [] }
    var cursor = 0.0
    var result = [Sector]()
    for (i, child) in node.children.prefix(40).enumerated() where child.bytes > 0 {
      let end = cursor + Double(child.bytes) / Double(node.bytes)
      result.append(Sector(id: i, start: cursor, end: end, color: t.swatch(i), item: child))
      cursor = end
    }
    if cursor < 0.999999 {
      result.append(Sector(id: 40, start: cursor, end: 1, color: t.muted, item: nil))
    }
    return result
  }

  private func draw(_ ctx: inout GraphicsContext, _ side: CGFloat, _ parts: [Sector]) {
    let mid = side / 2
    let center = CGPoint(x: mid, y: mid)
    func disk(_ radius: CGFloat) -> Path {
      Path(
        ellipseIn: CGRect(x: mid - radius, y: mid - radius, width: radius * 2, height: radius * 2))
    }
    func arc(_ from: Double, _ to: Double, _ radius: CGFloat) -> Path {
      var path = Path()
      path.addArc(
        center: center, radius: radius, startAngle: .degrees(from * 360 - 90),
        endAngle: .degrees(to * 360 - 90), clockwise: false)
      return path
    }
    let base = side * 0.303
    ctx.stroke(disk(base), with: .color(t.line), lineWidth: 1)
    ctx.stroke(disk(side * 0.467), with: .color(t.line), lineWidth: 0.6)
    for part in parts where part.end > part.start {
      let gap = min((part.end - part.start) / 8, 0.0016)
      let start = part.start + gap
      let end = part.end - gap
      let active = hovered == part.id
      let color = part.color
      let intensity = active || hovered == nil ? 1.0 : 0.43
      let gradient = Gradient(stops: [
        .init(color: color.opacity(intensity), location: 0),
        .init(color: color.opacity(0.73 * intensity), location: 0.13),
        .init(color: color.opacity(0.18 * intensity), location: 0.50),
        .init(color: color.opacity(0), location: 1),
      ])
      ctx.stroke(
        arc(start, end, side * 0.3815),
        with: .radialGradient(gradient, center: center, startRadius: base, endRadius: side * 0.46),
        lineWidth: side * 0.157)
      ctx.stroke(
        arc(start, end, base), with: .color(color.opacity(intensity)), lineWidth: active ? 5 : 2)
      ctx.stroke(
        arc(start, end, side * 0.422), with: .color(color.opacity(intensity)),
        lineWidth: active ? 4 : 1)
      let steps = max(1, Int((end - start) * 840))
      var rays = Path()
      for i in 0..<steps {
        let f = start + (end - start) * (Double(i) + 0.5) / Double(steps)
        let angle = f * 2 * Double.pi
        let dx = sin(angle)
        let dy = -cos(angle)
        let wave = cos(angle * 7) * 0.017 + sin(angle * 3) * 0.02
        let texture = abs(sin(7919 * angle + 31 * cos(37 * angle))) * 0.055
        let radius = side * (0.36 + wave + texture)
        rays.move(to: CGPoint(x: mid + dx * base, y: mid + dy * base))
        rays.addLine(to: CGPoint(x: mid + dx * radius, y: mid + dy * radius))
      }
      ctx.stroke(
        rays, with: .color(color.opacity(0.78 * intensity)), lineWidth: max(0.55, side / 530))
    }
    for i in 0..<100 {
      let angle = Double(i) * .pi / 50
      let dx = sin(angle)
      let dy = -cos(angle)
      let r = side * (i % 5 == 0 ? 0.489 : 0.476)
      var tick = Path()
      tick.move(to: CGPoint(x: mid + dx * side * 0.467, y: mid + dy * side * 0.467))
      tick.addLine(to: CGPoint(x: mid + dx * r, y: mid + dy * r))
      ctx.stroke(tick, with: .color(t.muted.opacity(i % 5 == 0 ? 0.9 : 0.45)), lineWidth: 1)
    }
  }

  private func readout(_ part: Sector?, _ side: CGFloat) -> some View {
    let item = part?.item ?? node
    let rest = part?.id == 40
    let label = rest ? "其余项目" : part?.item?.name ?? (node == nil ? "本机可用空间" : "目录占用")
    let bytes =
      rest
      ? node.map { $0.bytes - $0.children.prefix(40).reduce(0) { $0 + $1.bytes } }
      : item?.bytes ?? volume?.available
    return VStack(spacing: 9) {
      Text(label).foregroundStyle(t.muted).lineLimit(1).truncationMode(.middle)
      Text(bytes.map(sizeText) ?? "—")
        .font(.system(size: side * 0.103, weight: .regular, design: .serif))
        .lineLimit(1).minimumScaleFactor(0.5)
      if let part {
        Text(String(format: "%.1f%%", (part.end - part.start) * 100)).foregroundStyle(part.color)
      } else if let node {
        Text("\(node.files) 个文件").foregroundStyle(t.accent)
      } else if let volume {
        Text("共 " + sizeText(volume.capacity)).foregroundStyle(t.accent)
      }
    }.frame(width: side * 0.49)
  }

  private func chart(_ side: CGFloat) -> some View {
    let parts = sectors
    func hit(_ p: CGPoint) -> Sector? {
      let x = p.x - side / 2
      let y = p.y - side / 2
      let r = hypot(x, y)
      guard node != nil, r >= side * 0.30, r <= side * 0.46 else { return nil }
      let angle = atan2(x, -y) / (2 * .pi)
      let f = angle < 0 ? angle + 1 : angle
      return parts.first { f >= $0.start && f < $0.end }
    }
    return ZStack {
      Canvas { context, _ in draw(&context, side, parts) }
      readout(parts.first { $0.id == hovered }, side)
    }.frame(width: side, height: side).contentShape(Circle())
      .onContinuousHover { phase in
        switch phase {
        case .active(let p):
          let next = hit(p)?.id
          if hovered != next { hovered = next }
        case .ended: hovered = nil
        }
      }
      .onTapGesture { (p: CGPoint) in
        guard let part = hit(p) else { return }
        if let item = part.item { open(item) } else { browse() }
      }
  }

  var body: some View {
    GeometryReader { geo in
      chart(min(geo.size.width, geo.size.height))
    }.aspectRatio(1, contentMode: .fit)
      .accessibilityElement(children: .combine)
  }
}
