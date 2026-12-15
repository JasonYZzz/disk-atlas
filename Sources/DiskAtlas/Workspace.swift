import AtlasCore
import SwiftUI
import UniformTypeIdentifiers

struct AtlasButton: ButtonStyle {
  let theme: Theme
  var primary = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 13, weight: .semibold))
      .padding(.horizontal, 15).frame(height: 37)
      .foregroundStyle(primary ? (theme == .mac ? Color.white : Color(hex: 0x112d25)) : theme.ink)
      .background(
        primary ? theme.button : theme.ink.opacity(0.055),
        in: RoundedRectangle(cornerRadius: theme.radius * 0.68)
      )
      .overlay(
        RoundedRectangle(cornerRadius: theme.radius * 0.68).stroke(
          theme.line, lineWidth: theme == .pixel ? 2 : 1)
      )
      .opacity(configuration.isPressed ? 0.6 : 1)
  }
}
extension View {
  func surface(_ t: Theme) -> some View {
    self.background(t.panel, in: RoundedRectangle(cornerRadius: t.radius))
      .overlay(
        RoundedRectangle(cornerRadius: t.radius).stroke(t.line, lineWidth: t == .pixel ? 2 : 1)
      )
      .background(
        RoundedRectangle(cornerRadius: t.radius).fill(t == .pixel ? t.ink : .clear).offset(
          x: 3, y: 3))
  }
}
struct Workspace: View {
  @EnvironmentObject var a: Atlas
  @State private var targeted = false
  var t: Theme { a.theme }
  var body: some View {
    HStack(spacing: 0) {
      if t == .mac { sidebar }
      VStack(spacing: 0) {
        header
        if a.working || a.scanning {
          busy
        } else if a.page == .history {
          HistoryPage()
        } else if let r = a.report, let node = a.active {
          if a.stale {
            Text("结果已过期。请重新扫描后再制定清理计划。").padding(8).frame(maxWidth: .infinity).background(
              .orange.opacity(0.22))
          }
          switch a.page {
          case .overview: Overview(report: r, node: node)
          case .browse: Browser(report: r, node: node)
          case .changes: Changes(report: r)
          case .clean: Cleanup(report: r)
          case .history: EmptyView()
          }
        } else {
          welcome
        }
        footer
      }.padding(.horizontal, t == .mac ? 30 : 40)
    }
    .background(t.bg).foregroundStyle(t.ink).tint(t.accent)
    .font(.system(size: 14, design: t == .pixel ? .monospaced : .default))
    .preferredColorScheme(t.dark ? .dark : .light)
    .sheet(item: $a.panel) { panel in PanelView(panel: panel).environmentObject(a) }
    .alert(
      "Disk Atlas",
      isPresented: Binding(get: { a.warning != nil }, set: { if !$0 { a.warning = nil } })
    ) {
      Button("好") { a.warning = nil }
    } message: {
      Text(a.warning ?? "")
    }
    .overlay { if targeted { RoundedRectangle(cornerRadius: 16).stroke(t.accent, lineWidth: 4) } }
    .dropDestination(for: URL.self) { urls, _ in
      guard let u = urls.first, u.isFileURL, u.hasDirectoryPath, !a.scanning, !a.working else {
        return false
      }
      a.scan(u)
      return true
    } isTargeted: {
      targeted = $0
    }
  }
  var brand: some View {
    HStack(spacing: 8) {
      Image(systemName: "chart.pie.fill").font(.system(size: 26)).foregroundStyle(t.accent)
      Text(t == .pixel ? "DISK ATLAS" : "Disk Atlas").font(
        .system(size: 20, weight: .bold, design: t == .pixel ? .monospaced : .rounded)
      ).tracking(-0.7)
    }
  }
  @ViewBuilder func link(_ p: Page) -> some View {
    Button {
      a.page = p
    } label: {
      HStack(spacing: 7) {
        Image(systemName: p.symbol)
        Text(p.rawValue).lineLimit(1)
        if t == .mac { Spacer() }
      }
      .padding(.horizontal, t == .mac ? 12 : 6).padding(.vertical, 10)
      .foregroundStyle(a.page == p ? t.accent : t.muted)
      .background(
        t == .mac && a.page == p ? .white.opacity(0.85) : Color.clear,
        in: RoundedRectangle(cornerRadius: 9))
    }.buttonStyle(.plain).disabled(a.scanning || a.working)
  }
  var sidebar: some View {
    VStack(alignment: .leading, spacing: 5) {
      brand.padding(.bottom, 24)
      Text("本机").font(.caption.bold()).foregroundStyle(t.muted).padding(.leading, 12)
      ForEach(Page.allCases) { p in link(p) }
      Spacer()
      Button {
        a.panel = .settings
      } label: {
        Label("偏好设置", systemImage: "gearshape")
      }.buttonStyle(.plain).padding(12).disabled(a.scanning || a.working)
    }.padding(.horizontal, 16).padding(.vertical, 28).frame(width: 184)
      .background(
        LinearGradient(
          colors: [Color(hex: 0xDDECFD), Color(hex: 0xE9EAF3)], startPoint: .topLeading,
          endPoint: .bottomTrailing))
  }
  var header: some View {
    HStack(spacing: 14) {
      if t != .mac {
        brand.padding(.trailing, 12)
        ForEach([Page.overview, .browse, .changes, .clean], id: \.self) { p in link(p) }
      } else {
        Text(a.page.rawValue).font(.title2.bold())
      }
      Spacer()
      Menu {
        Picker("外观", selection: $a.theme) {
          ForEach(Theme.allCases) { theme in Text(theme.rawValue).tag(theme) }
        }
      } label: {
        Label(t.rawValue, systemImage: "paintpalette")
      }
      .menuStyle(.borderlessButton).fixedSize().help("切换主题")
      Button {
        a.panel = .review
      } label: {
        Label(a.selected.isEmpty ? "清理清单" : "清单 · \(a.selected.count)", systemImage: "checklist")
      }.buttonStyle(AtlasButton(theme: t)).disabled(a.working || a.scanning)
    }.frame(height: 74)
      .overlay(alignment: .bottom) { Rectangle().fill(t.line).frame(height: 1) }
  }
  var footer: some View {
    HStack(spacing: 22) {
      Button {
        a.panel = .coverage
      } label: {
        Label(
          "扫描范围" + (a.report.map { " · 跳过 \($0.skipped) 项" } ?? ""), systemImage: "checkmark.shield"
        )
      }
      Spacer()
      if let disk = a.disk {
        Text("\(disk.name)　\(sizeText(disk.available)) 可用 / \(sizeText(disk.capacity))")
          .monospacedDigit()
      }
      if t != .mac {
        Button {
          a.page = .history
        } label: {
          Label("操作记录", systemImage: "clock.arrow.circlepath")
        }
        Button {
          a.panel = .settings
        } label: {
          Image(systemName: "gearshape")
        }.help("偏好设置")
      }
    }.disabled(a.scanning || a.working).buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(
      t.muted
    ).frame(height: 52)
  }
  var busy: some View {
    VStack(spacing: 20) {
      ProgressView()
      Text(a.working ? "正在核对文件并更新记录" : "正在只读扫描").font(.title2.bold())
      if !a.working {
        Text("\(a.progress?.entries ?? 0) 项　·　" + sizeText(a.progress?.bytes ?? 0))
          .monospacedDigit()
        Text(a.progress?.current ?? "正在读取目录…").lineLimit(1).truncationMode(.middle).frame(
          maxWidth: 560
        ).foregroundStyle(t.muted)
        Button("取消扫描") { a.cancel() }.buttonStyle(AtlasButton(theme: t))
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  var welcome: some View {
    VStack(spacing: 24) {
      if t == .pixel { Forest().frame(height: 170).surface(t) }
      HStack(spacing: 32) {
        if t != .pixel {
          VolumeDial(volume: a.disk, theme: t).frame(maxWidth: 460, maxHeight: 450).padding(10)
        }
        VStack(alignment: .leading, spacing: 18) {
          Label(a.disk?.name ?? "本机磁盘", systemImage: "internaldrive").foregroundStyle(t.accent)
            .font(.headline)
          Text("空间都用在哪儿了？").font(.system(size: 31, weight: .semibold))
          Text("选择文件夹或将它拖到这里，逐层查看磁盘占用。扫描只读取本机文件的元数据。").foregroundStyle(t.muted).lineSpacing(6)
            .fixedSize(horizontal: false, vertical: true)
          HStack {
            Button {
              a.selectFolder()
            } label: {
              Label("选择文件夹", systemImage: "folder.badge.plus")
            }.buttonStyle(AtlasButton(theme: t, primary: true))
            Button("扫描下载目录") {
              a.scan(
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads"))
            }.buttonStyle(AtlasButton(theme: t))
          }.padding(.top, 6)
        }.frame(maxWidth: 390, alignment: .leading)
      }.frame(maxWidth: .infinity)
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
struct VolumeDial: View {
  let volume: Volume?
  let theme: Theme
  var body: some View {
    let free = volume?.available ?? 0
    let ratio = Double(free) / Double(max(volume?.capacity ?? 1, 1))
    ZStack {
      Circle().stroke(theme.muted.opacity(0.36), style: StrokeStyle(lineWidth: 9, dash: [1, 6]))
      Circle().stroke(theme.muted.opacity(0.16), lineWidth: 34).padding(35)
      Circle().trim(from: 0, to: min(ratio, 1)).stroke(theme.accent, lineWidth: 34).rotationEffect(
        .degrees(-90)
      ).padding(35)
      Circle().stroke(theme.accent.opacity(0.35), lineWidth: 1).padding(62)
      VStack(spacing: 8) {
        Text("本机可用空间").foregroundStyle(theme.muted)
        Text(sizeText(free)).font(.system(size: 38, weight: .medium, design: .rounded))
        Text("共 " + sizeText(volume?.capacity ?? 0)).foregroundStyle(theme.muted)
      }
    }.aspectRatio(1, contentMode: .fit)
  }
}
struct Forest: View {
  var body: some View {
    Canvas { ctx, s in
      let scale = s.height / 72
      ctx.scaleBy(x: scale, y: scale)
      let w = Int(s.width / scale) + 1
      func box(_ c: Int, _ x: Int, _ y: Int, _ width: Int, _ height: Int) {
        ctx.fill(
          Path(CGRect(x: x, y: y, width: width, height: height)), with: .color(Color(hex: c)))
      }
      for i in 0..<6 {
        box([0x84CEE4, 0x94D7E9, 0xA9DEEB, 0xBCE6EB, 0xC9E9DD, 0x80CABC][i], 0, i * 12, w, 12)
      }
      for y in -9...9 {
        let r = Int(sqrt(Double(90 - y * y)))
        box(0xFFF5BA, w * 3 / 4 - r, 17 + y, r * 2, 1)
      }
      for i in stride(from: 12, to: w, by: 87) {
        box(0xfffce6, i, 12 + i % 7, 36, 2)
        box(0xfffce6, i + 7, 9 + i % 7, 16, 4)
      }
      for x in 0..<w {
        for layer in 0..<3 {
          let n = Double(x + layer * 41)
          let wave = sin(n / 14.0) * 6.0 + cos(n / 6.0) * 2.0
          let y = 28 + layer * 7 + Int(wave)
          box([0x80BDBE, 0x589C90, 0x347869][layer], x, y, 1, max(0, 54 - y))
        }
        if x % 23 == 0 { box(0xB0E9D7, x, 55 + x % 6, 16, 1) }
        box(0x503B25, x, 65, 1, 8)
        box(0x9C6032, x, 66, 1, 3 + x % 4)
        box(0x95C840, x, 63 + x % 2, 1, 3)
      }
      for x in stride(from: 5, to: w, by: 19) where x < w / 3 || x > w * 85 / 100 {
        let h = 15 + x % 25
        for j in 0..<h {
          let r = j / 5 + j % 6 / 2
          box(0x204E3F, x - r, 64 - h + j, r * 2 + 1, 1)
          box(0x407B52, x - r, 64 - h + j, r + 1, 1)
        }
      }
      let fox = [
        " #       #    ", " #o#   #o#    ", " #oo###oo#    ", "#ooooooooo#   ", "#oofooofoo#  #",
        "#oo#ooo#oo# #f#", "#fffo#offf##ff#", " #fffffff#ooo# ", "  #doffodooo#  ",
        "  #ooooooo##   ", "  ## # # ##    ",
      ]
      for (j, row) in fox.enumerated() {
        for (i, c) in row.enumerated() where c != " " {
          box(
            c == "#" ? 0x25342D : c == "f" ? 0xFFFBE5 : 0xEF7E31, w * 6 / 10 + i * 2, 42 + j * 2, 2,
            2)
        }
      }
    }
  }
}
struct DirectoryTitle: View {
  @EnvironmentObject var a: Atlas
  let node: Node
  var body: some View {
    HStack(spacing: 12) {
      if !a.trail.isEmpty {
        Button {
          a.trail.removeLast()
          a.query = ""
        } label: {
          Image(systemName: "chevron.left")
        }.buttonStyle(AtlasButton(theme: a.theme)).help("上级目录")
      }
      VStack(alignment: .leading, spacing: 5) {
        Text(node.name).font(.system(size: 25, weight: .semibold)).lineLimit(1).truncationMode(
          .middle)
        Text(node.path).font(.caption).foregroundStyle(a.theme.muted).lineLimit(1).truncationMode(
          .middle
        ).textSelection(.enabled)
      }
      Spacer()
      Button {
        a.selectFolder()
      } label: {
        Label("更换目录", systemImage: "folder")
      }.buttonStyle(AtlasButton(theme: a.theme))
      Button {
        if let r = a.report { a.scan(URL(fileURLWithPath: r.root.path), after: a.page) }
      } label: {
        Label("重新扫描", systemImage: "arrow.clockwise")
      }.buttonStyle(AtlasButton(theme: a.theme))
    }.padding(.vertical, 18)
  }
}
