import AtlasCore
import SwiftUI

struct RingSegment: Identifiable {
  let id: Int
  let node: Node
  let shape: Path
  let color: Color
}
struct Orbit: View {
  let root: Node
  let theme: Theme
  let open: (Node) -> Void
  @State private var hover: Int?
  private func segments(_ side: CGFloat) -> [RingSegment] {
    let c = CGPoint(x: side / 2, y: side / 2)
    var parts = [RingSegment]()
    func draw(_ parent: Node, _ start: Double, _ span: Double, _ level: Int, _ color: Color) {
      guard parent.bytes > 0 && level < 4 else { return }
      var a = start
      for (i, n) in parent.children.enumerated() {
        let width = span * Double(n.bytes) / Double(parent.bytes)
        if width < 0.004 { break }
        let hue = level == 0 ? theme.swatch(i) : color
        let gap = min(width * 0.12, 0.011)
        let inner = side * [0.226, 0.32, 0.389, 0.443][level]
        let outer = side * [0.312, 0.381, 0.435, 0.471][level]
        var p = Path()
        p.addArc(
          center: c, radius: outer, startAngle: .radians(a + gap),
          endAngle: .radians(a + width - gap), clockwise: false)
        p.addArc(
          center: c, radius: inner, startAngle: .radians(a + width - gap),
          endAngle: .radians(a + gap), clockwise: true)
        p.closeSubpath()
        parts.append(
          RingSegment(
            id: parts.count, node: n, shape: p,
            color: hue.opacity(1 - Double(level) * 0.14 - Double(i % 3) * 0.055)))
        if width > 0.02 { draw(n, a, width, level + 1, hue) }
        a += width
      }
    }
    draw(root, -Double.pi / 2, 2 * Double.pi, 0, theme.accent)
    return parts
  }

  private func ticks(_ context: inout GraphicsContext, side: CGFloat) {
    let mid: CGFloat = side / 2
    for i in 0..<180 {
      let angle = Double(i) * Double.pi / 90.0
      let dx = CGFloat(cos(angle))
      let dy = CGFloat(sin(angle))
      let r: CGFloat = side * (i.isMultiple(of: 5) ? 0.499 : 0.49)
      let base: CGFloat = side * 0.484
      var tick = Path()
      tick.move(to: CGPoint(x: mid + dx * base, y: mid + dy * base))
      tick.addLine(to: CGPoint(x: mid + dx * r, y: mid + dy * r))
      let opacity: Double = i.isMultiple(of: 5) ? 0.75 : 0.35
      context.stroke(tick, with: .color(theme.muted.opacity(opacity)), lineWidth: 1)
    }
  }

  private func readout(_ focus: Node?, side: CGFloat) -> some View {
    let current: Node = focus ?? root
    return VStack(spacing: 6) {
      Text(focus?.name ?? "目录占用").lineLimit(1).truncationMode(.middle).foregroundStyle(theme.muted)
      Text(sizeText(current.bytes)).font(
        .system(size: side * 0.082, weight: .medium, design: .rounded)
      ).minimumScaleFactor(0.52).lineLimit(1)
      Text("\(current.files) 个文件").font(.system(size: 12, design: .monospaced)).foregroundStyle(
        theme.muted)
    }.frame(width: side * 0.37)
  }

  private func chart(_ side: CGFloat) -> some View {
    let arcs = segments(side)
    let focus = hover.flatMap { arcs.indices.contains($0) ? arcs[$0].node : nil }
    return ZStack {
      Canvas { ctx, _ in
        ticks(&ctx, side: side)
        for arc in arcs {
          let color: Color = arc.id == hover ? theme.ink : arc.color
          ctx.fill(arc.shape, with: .color(color))
        }
      }
      Circle().stroke(theme.accent.opacity(0.4), lineWidth: 1).frame(
        width: side * 0.42, height: side * 0.42)
      readout(focus, side: side)
    }.frame(width: side, height: side).contentShape(Circle())
      .onContinuousHover { phase in
        switch phase {
        case .active(let p):
          let next = arcs.first(where: { $0.shape.contains(p) })?.id
          if hover != next { hover = next }
        case .ended: hover = nil
        }
      }
      .onTapGesture { (p: CGPoint) in
        if let item = arcs.first(where: { $0.shape.contains(p) }) { open(item.node) }
      }
  }
  var body: some View {
    GeometryReader { g in
      chart(min(g.size.width, g.size.height))
    }.aspectRatio(1, contentMode: .fit)
      .accessibilityElement(children: .combine)
      .accessibilityLabel("目录占用 " + sizeText(root.bytes) + "，可从同页列表进入各目录")
  }
}
