import AtlasCore
import CrystalRenderer
import SwiftUI

/// The image and pointer coordinates share this orthographic projection.
private struct CrystalFace: Equatable, Sendable {
  struct Part: Equatable, Sendable {
    let end: Double
    let color: Int
  }

  let parts: [Part]
  let focus: Int?
  private static let width = 1280
  private static let height = 1088
  private static let center = 432
  static let aspect = CGFloat(width) / CGFloat(height)
  static let hubY = CGFloat(center) / CGFloat(height)

  private var slices: [CrystalSlice] {
    parts.map { CrystalSlice(endTurn: $0.end, rgb: UInt32($0.color)) }
  }

  func pick(_ p: CGPoint, in size: CGSize) -> Int? {
    guard size.width > 0 else { return nil }
    let radius = size.width / 2
    let i = crystalPick(
      p.x / radius - 1, (p.y - size.height * Self.hubY) / radius, slices, Int32(parts.count))
    return i < 0 ? nil : Int(i)
  }

  func render() -> CGImage? {
    let stride = Self.width * 4
    var buffer = Data(count: stride * Self.height)
    buffer.withUnsafeMutableBytes { bytes in
      crystalRender(
        bytes.bindMemory(to: UInt8.self).baseAddress, Int32(Self.width), Int32(Self.height),
        Double(Self.width) / 2, Double(Self.center), slices, Int32(parts.count), Int32(focus ?? -1))
    }
    guard let provider = CGDataProvider(data: buffer as CFData),
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    return CGImage(
      width: Self.width, height: Self.height, bitsPerComponent: 8, bitsPerPixel: 32,
      bytesPerRow: stride, space: space,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}

struct CrystalWelcome: View {
  @EnvironmentObject private var a: Atlas
  private let blue = Color(hex: 0x0071E3)

  var body: some View {
    GeometryReader { geo in
      let compact = geo.size.height < 610
      VStack(spacing: 0) {
        Text("空间都用在哪儿了？")
          .font(.system(size: compact ? 37 : 46, weight: .semibold)).tracking(-1)
          .padding(.leading, compact ? 16 : 20)
        Text((a.disk.map { $0.available < $0.capacity / 10 } ?? false)
          ? "可用空间低于 10%。建议先分析主目录，再深入检查占用较大的文件夹。"
          : "分析主目录或拖入文件夹，查看每个项目占用的空间。扫描只读取文件信息。")
          .font(.system(size: compact ? 15 : 17)).foregroundStyle(Theme.crystal.muted)
          .padding(.top, 8)
        HStack(spacing: 14) {
          HomeAction()
          Button {
            a.selectFolder()
          } label: {
            Text("选择文件夹").padding(.horizontal, 22).frame(height: 42)
              .foregroundStyle(Theme.crystal.accent).overlay(Capsule().strokeBorder(blue))
          }
          Button {
            a.scan(
              FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads"))
          } label: {
            Text("扫描下载目录").padding(.horizontal, 22).frame(height: 42)
              .foregroundStyle(Theme.crystal.accent).overlay(Capsule().strokeBorder(blue))
          }
        }
        .buttonStyle(.plain).font(.system(size: 16))
        .padding(.top, compact ? 16 : 20).padding(.bottom, compact ? 22 : 32)
        CrystalVolume(volume: a.disk).frame(maxWidth: 610)
      }
      .padding(.vertical, compact ? 16 : 24)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}

private struct CrystalVolume: View {
  let volume: Volume?
  @State private var hovered: Int?
  var body: some View {
    VStack(spacing: 18) {
      CrystalDisk(volume: volume, hovered: $hovered)
      if let volume {
        HStack(spacing: 22) {
          legend("可用", volume.available, volume.capacity, Theme.crystal.swatch(0))
          legend(
            "已用", max(0, volume.capacity - volume.available), volume.capacity, Color(hex: 0xB4B9C3))
        }
        .font(.callout).monospacedDigit()
      }
    }
  }

  private func legend(_ label: String, _ bytes: Int64, _ total: Int64, _ tint: Color) -> some View {
    HStack(spacing: 6) {
      Circle().fill(tint.gradient).frame(width: 9, height: 9)
      Text(label).foregroundStyle(Theme.crystal.muted)
      Text(share(bytes, of: total))
    }
  }
}

private struct CrystalDisk: View {
  var node: Node?
  var volume: Volume?
  @Binding var hovered: Int?
  var select: (Int) -> Void = { _ in }
  @State private var image: CGImage?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private let t = Theme.crystal
  static let limit = 40

  private var parts: [CrystalFace.Part] {
    let neutral = 0xB4B9C3
    guard let node else {
      guard let volume, volume.capacity > 0 else { return [.init(end: 1, color: neutral)] }
      let ratio = min(1, Double(volume.available) / Double(volume.capacity))
      var result = [CrystalFace.Part]()
      if ratio > 0 { result.append(.init(end: ratio, color: t.swatchRGB(0))) }
      if ratio < 1 { result.append(.init(end: 1, color: neutral)) }
      return result
    }
    guard node.bytes > 0 else { return [.init(end: 1, color: neutral)] }
    var used: Int64 = 0
    var result = [CrystalFace.Part]()
    for (i, n) in node.children.prefix(Self.limit).enumerated() where n.bytes > 0 {
      used += n.bytes
      result.append(.init(end: Double(used) / Double(node.bytes), color: t.swatchRGB(i)))
    }
    if used < node.bytes { result.append(.init(end: 1, color: neutral)) }
    return result
  }

  private func display(_ size: CGSize) -> some View {
    let item = hovered.flatMap { i in
      i < Self.limit && i < (node?.children.count ?? 0) ? node?.children[i] : nil
    }
    let rest = hovered == Self.limit
    let used = hovered != nil && volume != nil && (hovered == 1 || volume?.available == 0)
    let available = volume.map { used ? max(0, $0.capacity - $0.available) : $0.available }
    let bytes =
      rest
      ? node.map { $0.bytes - $0.children.prefix(Self.limit).reduce(0) { $0 + $1.bytes } }
      : item?.bytes ?? node?.bytes ?? available
    let volumeTitle = used ? "本机已用空间" : "本机可用空间"
    let title = rest ? "其余项目" : item?.name ?? (node == nil ? volumeTitle : "目录占用")
    let detail: String
    if let node {
      if hovered != nil {
        detail = share(bytes ?? 0, of: node.bytes)
      } else {
        detail = "\(node.files) 个文件"
      }
    } else {
      detail = volume.map { "共 " + sizeText($0.capacity) } ?? "暂时无法读取"
    }
    return VStack(spacing: size.width * 0.009) {
      Text(title).foregroundStyle(t.muted).truncationMode(.middle).frame(
        maxWidth: size.width * 0.31)
      Text(bytes.map(sizeText) ?? "—")
        .font(.system(size: size.width * 0.068, weight: .semibold, design: .default))
        .minimumScaleFactor(0.55).monospacedDigit()
      Text(detail).foregroundStyle(hovered == nil ? t.muted : t.accent)
        .fontWeight(.medium)
    }
    .lineLimit(1).font(.system(size: min(16, max(11, size.width * 0.026))))
    .frame(width: size.width * 0.39)
    .position(x: size.width / 2, y: size.height * CrystalFace.hubY)
  }

  var body: some View {
    let segments = parts
    let focus = hovered.flatMap { i in
      i < segments.count && (volume != nil || (node?.bytes ?? 0) > 0) ? i : nil
    }
    let face = CrystalFace(parts: segments, focus: focus)
    GeometryReader { geo in
      let size = geo.size
      ZStack {
        Ellipse()
          .fill(
            EllipticalGradient(
              stops: [
                .init(color: .black.opacity(0.34), location: 0.64),
                .init(color: .clear, location: 1),
              ],
              endRadiusFraction: 0.5)
          )
          .scaleEffect(x: 1.03, y: 0.74).offset(y: size.height * 0.175)
        if let image {
          Image(decorative: image, scale: 2).resizable().interpolation(.high)
            .shadow(color: Color(hex: 0x272838).opacity(0.09), radius: 10, x: 1, y: 14)
            .contentTransition(.opacity)
        }
        display(size)
      }
      .overlay {
        if volume != nil || (node?.bytes ?? 0) > 0 {
          CrystalPointer(
            hover: { p in
              let next = p.flatMap { face.pick($0, in: size) }
              if hovered != next { hovered = next }
            },
            select: { p in
              if node != nil, let i = face.pick(p, in: size) { select(i) }
            })
        }
      }
    }
    .aspectRatio(CrystalFace.aspect, contentMode: .fit)
    .task(id: face) {
      if image != nil {
        // Skip brief crossings of narrow sectors before starting another render.
        try? await Task.sleep(for: .milliseconds(28))
        guard !Task.isCancelled else { return }
      }
      let rendered = await Task.detached(priority: .userInitiated) { face.render() }.value
      guard !Task.isCancelled else { return }
      withAnimation(reduceMotion || image == nil ? nil : .easeOut(duration: 0.14)) {
        image = rendered
      }
    }
    .accessibilityElement(children: .combine)
  }
}

private func share(_ bytes: Int64, of total: Int64) -> String {
  guard total > 0 else { return "—" }
  let fraction = 100 * Double(bytes) / Double(total)
  return fraction > 0 && fraction < 0.1 ? "<0.1%" : String(format: "%.1f%%", fraction)
}

struct CrystalDirectory: View {
  @EnvironmentObject private var a: Atlas
  @State private var hovered: Int?
  let node: Node
  private let t = Theme.crystal

  var body: some View {
    GeometryReader { geo in
      HStack(spacing: 32) {
        CrystalDisk(node: node, hovered: $hovered) { i in
          if i < CrystalDisk.limit, i < node.children.count {
            a.open(node.children[i])
          } else {
            a.page = .browse
          }
        }
        .padding(.horizontal, 14).padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        VStack(spacing: 0) {
          HStack(spacing: 9) {
            Text("空间分布").font(.system(size: 18, weight: .semibold))
            Text("\(node.children.count) 项").font(.callout).foregroundStyle(t.muted)
            Spacer()
            Button {
              a.page = .browse
            } label: {
              Label("浏览全部", systemImage: "list.bullet")
            }.buttonStyle(.plain).foregroundStyle(t.accent).font(.callout)
          }.padding(.bottom, 16)
          Divider()
          if node.children.isEmpty {
            CrystalPlaceholder(
              symbol: "folder", title: node.incomplete ? "目录未完整读取" : "空文件夹",
              detail: node.incomplete ? "请查看扫描范围" : "")
          } else {
            GeometryReader { list in
              let rows = max(1, (list.size.height / 52).rounded())
              ScrollView {
                LazyVStack(spacing: 0) {
                  ForEach(Array(node.children.prefix(CrystalDisk.limit).enumerated()), id: \.offset)
                  {
                    i, n in
                    row(n, i, height: list.size.height / rows)
                  }
                  if node.children.count > CrystalDisk.limit {
                    Button("浏览其余 \(node.children.count - CrystalDisk.limit) 项") { a.page = .browse }
                      .buttonStyle(.plain).foregroundStyle(t.accent).padding()
                  }
                }
              }
            }
          }
        }
        .padding(20).frame(width: geo.size.width * 0.45).surface(t)
      }
    }
  }

  private func row(_ n: Node, _ i: Int, height: CGFloat) -> some View {
    let color = t.swatch(i)
    let active = hovered == i
    return Button {
      a.open(n)
    } label: {
      HStack(spacing: 12) {
        Image(systemName: n.isDirectory ? "folder.fill" : "doc.fill")
          .font(.system(size: 18)).foregroundStyle(color.gradient).frame(width: 23)
          .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
        VStack(alignment: .leading, spacing: 7) {
          HStack(spacing: 5) {
            Text(n.name).lineLimit(1).truncationMode(.middle)
            if n.incomplete { Image(systemName: "exclamationmark.circle").help("未完整读取") }
          }
          GeometryReader { g in
            Capsule().fill(t.line).overlay(alignment: .leading) {
              Capsule().fill(color.gradient)
                .frame(width: g.size.width * Double(n.bytes) / Double(max(node.bytes, 1)))
            }
          }.frame(height: 3)
        }
        Text(share(n.bytes, of: node.bytes)).font(.callout)
          .foregroundStyle(t.muted).frame(width: 52, alignment: .trailing)
        Text(sizeText(n.bytes)).fontWeight(.semibold).frame(width: 85, alignment: .trailing)
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(t.muted)
      }.monospacedDigit().frame(height: height).contentShape(Rectangle())
    }
    .buttonStyle(.plain).help(n.path)
    .background(
      RoundedRectangle(cornerRadius: 9).fill(color.opacity(active ? 0.13 : 0)).padding(
        .horizontal, -8)
    )
    .onHover { inside in
      if inside { hovered = i } else if hovered == i { hovered = nil }
    }
  }
}

/// A transparent AppKit layer keeps pointer tracking independent of animated image changes.
private struct CrystalPointer: NSViewRepresentable {
  let hover: (CGPoint?) -> Void
  let select: (CGPoint) -> Void

  func makeNSView(context: Context) -> PointerView { PointerView() }

  func updateNSView(_ view: PointerView, context: Context) {
    view.handler = self
  }

  final class PointerView: NSView {
    var handler: CrystalPointer?
    private var pressed: CGPoint?
    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      guard trackingAreas.isEmpty else { return }
      addTrackingArea(
        NSTrackingArea(
          rect: bounds,
          options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
          owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
      handler?.hover(convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) { handler?.hover(nil) }
    override func mouseDown(with event: NSEvent) {
      pressed = event.locationInWindow
    }
    override func mouseUp(with event: NSEvent) {
      defer { pressed = nil }
      let end = event.locationInWindow
      guard let pressed, hypot(pressed.x - end.x, pressed.y - end.y) < 5 else { return }
      handler?.select(convert(end, from: nil))
    }
  }
}
