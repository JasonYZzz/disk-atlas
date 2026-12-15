import AtlasCore
import SwiftUI

struct ConsoleVolume: View {
  let volume: Volume?
  private let t = Theme.console
  var body: some View {
    ZStack {
      Canvas { context, size in
        let scale = size.width / 500
        context.scaleBy(x: scale, y: scale)
        func rect(
          _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color
        ) {
          context.fill(
            Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r),
            with: .color(color))
        }
        let graphite = Color(hex: 0x24262D)
        let black = Color(hex: 0x101114)
        func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
          rect(x - r, y - r, r * 2, r * 2, r, color)
        }
        func stick(_ x: CGFloat, _ y: CGFloat) {
          disc(x, y + 2, 22, black.opacity(0.35))
          disc(x, y, 22, black)
          disc(x, y, 20, Color(hex: 0x53535B))
          disc(x, y + 1, 18, graphite)
        }
        // Split controllers, with a continuous screen between the rails.
        rect(0, 0, 210, 220, 48, t.swatch(0))
        rect(290, 0, 210, 220, 48, t.swatch(1))
        rect(76, 0, 348, 220, 5, black)
        rect(88, 12, 324, 196, 4, graphite)
        rect(51, 20, 15, 5, 1, graphite)
        rect(434, 20, 15, 5, 1, graphite)
        rect(439, 15, 5, 15, 1, graphite)
        stick(39, 68)
        stick(461, 143)
        for i in 0..<4 {
          let angle = Double(i) * .pi / 2
          let dx = 20 * cos(angle)
          let dy = 20 * sin(angle)
          disc(39 + dx, 138 + dy, 9.5, graphite)
          disc(461 + dx, 72 + dy, 9.5, graphite)
          let key = Text(["A", "B", "Y", "X"][i]).font(.system(size: 10, weight: .bold))
            .foregroundColor(.white)
          context.draw(key, at: CGPoint(x: 461 + dx, y: 72 + dy))
        }
        rect(50, 177, 14, 14, 3, graphite)
        disc(443, 186, 10, graphite)
        disc(443, 186, 6, Color(hex: 0x797B84))
      }
      VStack(spacing: 8) {
        Text("本机可用空间").font(.headline)
        if let volume, volume.capacity > 0 {
          Text(sizeText(volume.available)).font(.system(size: 35, weight: .bold, design: .rounded))
          GeometryReader { geo in
            Capsule().fill(.white.opacity(0.2))
              .overlay(alignment: .leading) {
                Capsule().fill(t.swatch(0)).frame(
                  width: geo.size.width * min(1, Double(volume.available) / Double(volume.capacity))
                )
              }
          }.frame(height: 7).padding(.horizontal, 12)
          Text("共 " + sizeText(volume.capacity)).font(.callout)
        } else {
          Text("暂时无法读取")
        }
      }.foregroundStyle(.white).frame(maxWidth: 218)
    }.aspectRatio(500.0 / 220, contentMode: .fit)
      .shadow(color: .black.opacity(0.13), radius: 12, y: 14)
  }
}

struct ConsoleShelf: View {
  @EnvironmentObject private var a: Atlas
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let node: Node
  @State private var offset = 0
  @State private var hovered: Int?
  private let t = Theme.console
  private let count = 5
  private var page: Range<Int> {
    min(offset, node.children.count)..<min(offset + count, node.children.count)
  }

  var body: some View {
    VStack(spacing: 18) {
      Spacer(minLength: 0)
      HStack(alignment: .firstTextBaseline, spacing: 14) {
        Text(sizeText(node.bytes)).font(.system(size: 30, weight: .bold, design: .rounded))
        Text("当前目录 · \(node.children.count) 项").foregroundStyle(t.muted)
        Spacer()
        Button {
          a.page = .browse
        } label: {
          Label("浏览全部", systemImage: "square.grid.2x2.fill")
        }.buttonStyle(.plain).foregroundStyle(t.accent)
        if node.children.count > count {
          step(-1)
          Text("\(offset / count + 1) / \((node.children.count + count - 1) / count)")
            .monospacedDigit()
          step(1)
        }
      }
      if node.children.isEmpty {
        Text(node.incomplete ? "目录未完整读取，请查看扫描范围" : "空文件夹")
          .frame(maxWidth: .infinity, minHeight: 140)
      } else {
        GeometryReader { g in
          let width = min((g.size.width - 4 * 18) / 5, g.size.height - 65)
          HStack(spacing: 18) {
            ForEach(page, id: \.self) { i in
              let item = node.children[i]
              Button {
                a.open(item)
              } label: {
                cover(item, i, side: max(1, width))
              }
              .buttonStyle(.plain).help(item.path)
              .onHover { inside in
                if inside { hovered = i } else if hovered == i { hovered = nil }
              }
            }
          }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }.frame(maxHeight: 302)
        GeometryReader { geo in
          HStack(spacing: 0) {
            ForEach(page, id: \.self) { i in
              let fraction = Double(node.children[i].bytes) / Double(max(1, node.bytes))
              Rectangle().fill(t.swatch(i)).frame(width: geo.size.width * fraction)
                .opacity(hovered == nil || hovered == i ? 1 : 0.35)
            }
          }.frame(maxWidth: .infinity, alignment: .leading).background(t.line).clipShape(Capsule())
        }.frame(height: 10)
          .help("彩色部分为本页各项占当前目录的比例，灰色为其他项目。")
      }
      Spacer(minLength: 0)
    }
  }

  private func step(_ delta: Int) -> some View {
    let next = offset + count * delta
    return Button {
      offset = next
      hovered = nil
    } label: {
      Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
        .font(.headline).frame(width: 32, height: 32).background(t.panel, in: Circle())
    }.buttonStyle(.plain).disabled(next < 0 || next >= node.children.count)
      .accessibilityLabel(delta < 0 ? "上一组" : "下一组")
  }

  private func symbol(_ item: Node) -> String {
    if item.isDirectory {
      switch item.name.lowercased() {
      case "downloads", "下载": return "arrow.down.circle.fill"
      case "music", "音乐": return "music.note.list"
      case "pictures", "photos", "图片", "照片": return "photo.on.rectangle.angled"
      case "movies", "videos", "影片", "视频": return "film.fill"
      case "documents", "文稿": return "doc.on.doc.fill"
      case "desktop", "桌面": return "desktopcomputer"
      case "applications", "应用程序": return "square.grid.2x2.fill"
      default: return "folder.fill"
      }
    }
    switch (item.name as NSString).pathExtension.lowercased() {
    case "mov", "mp4", "mkv", "avi": return "film.fill"
    case "pkg", "dmg": return "shippingbox.fill"
    case "zip", "rar", "7z", "tar", "gz": return "archivebox.fill"
    default: return "doc.fill"
    }
  }

  private func cover(_ item: Node, _ i: Int, side: CGFloat) -> some View {
    let active = hovered == i
    let color = t.swatch(i)
    let ratio =
      node.bytes > 0 ? String(format: "%.1f%%", 100 * Double(item.bytes) / Double(node.bytes)) : "—"
    return VStack(alignment: .leading, spacing: 8) {
      ZStack {
        LinearGradient(
          colors: [color, color, .black.opacity(0.28)], startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
        .background(color)
        Canvas { ctx, s in
          let center = CGPoint(x: s.width * 0.5, y: s.height * 0.5)
          ctx.translateBy(x: center.x, y: center.y)
          ctx.rotate(by: .degrees(-32 + Double(i % 4) * 21))
          for j in -5...5 {
            let r = side * CGFloat(j) / 9
            let shape = CGRect(x: -side, y: r, width: 2 * side, height: side * 0.05)
            if i % 2 == 0 {
              ctx.fill(Path(shape), with: .color(.white.opacity(0.11)))
            } else if j > 0 {
              ctx.stroke(
                Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)),
                with: .color(.white.opacity(0.16)), lineWidth: side * 0.04)
            }
          }
        }
        Image(systemName: symbol(item)).accessibilityLabel(item.isDirectory ? "文件夹" : "文件")
          .font(.system(size: side * 0.39)).foregroundStyle(.white)
          .shadow(color: .black.opacity(0.2), radius: 3, y: 5)
          .rotationEffect(.degrees(active ? -9 : -4))
        Text(String(format: "%02d", i + 1)).font(
          .system(size: 14, weight: .black, design: .rounded)
        )
        .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 3).background(
          .black.opacity(0.52), in: Capsule()
        ).padding(10).frame(
          maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
      .frame(width: side, height: side)
      .clipShape(RoundedRectangle(cornerRadius: 5))
      .overlay {
        RoundedRectangle(cornerRadius: 8).inset(by: -5)
          .stroke(active ? Color(hex: 0x00A8BB) : .clear, lineWidth: 3)
      }
      .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: active)
      HStack(spacing: 5) {
        Text(item.name).font(.system(size: 16, weight: .semibold)).lineLimit(1).truncationMode(
          .middle)
        if item.incomplete { Image(systemName: "exclamationmark.circle").help("未完整读取") }
      }.padding(.top, 3)
      HStack {
        Text(sizeText(item.bytes))
        Spacer()
        Text(ratio)
      }.font(.callout.monospacedDigit()).foregroundStyle(t.muted)
    }.frame(width: side).contentShape(Rectangle())
  }
}
