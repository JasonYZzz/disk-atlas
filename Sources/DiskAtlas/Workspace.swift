import AtlasCore
import SwiftUI
import UniformTypeIdentifiers

struct AtlasButton: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  let theme: Theme
  var primary = false
  func makeBody(configuration: Configuration) -> some View {
    let radius = theme == .console ? 19 : theme.radius * 0.68
    configuration.label.font(.system(size: 13, weight: .semibold, design: theme.type))
      .padding(.horizontal, 15).frame(height: 37)
      .foregroundStyle(primary ? theme.onButton : theme.ink)
      .background {
        if theme == .crystal {
          CrystalSurface(isButton: true, primary: primary)
        } else {
          let shape = RoundedRectangle(cornerRadius: radius)
          shape.fill(
            primary ? theme.button : (theme == .console ? theme.panel : theme.ink.opacity(0.055))
          )
          .overlay(shape.stroke(primary ? Color.clear : theme.line, lineWidth: 1))
        }
      }
      .opacity(!enabled ? 0.48 : configuration.isPressed ? 0.6 : 1)
  }
}
extension View {
  @ViewBuilder func surface(_ t: Theme) -> some View {
    if t == .crystal {
      background { CrystalSurface() }
    } else {
      self.background(t.panel, in: RoundedRectangle(cornerRadius: t.radius))
        .overlay(
          RoundedRectangle(cornerRadius: t.radius).stroke(t.line, lineWidth: 1)
        )
    }
  }
}
struct Workspace: View {
  @EnvironmentObject var a: Atlas
  @State private var targeted = false
  @State private var highlighted: Page?
  var t: Theme { a.theme }
  var body: some View {
    HStack(spacing: 0) {
      if t == .mac { sidebar }
      VStack(spacing: 0) {
        header
        UpdateReminder(updates: a.updates, theme: t)
        if a.working || a.scanning {
          busy
        } else if a.page == .history {
          HistoryPage()
        } else if let r = a.report, let node = a.active {
          if a.stale {
            Button("结果已过期 · 重新扫描") {
              a.scan(URL(fileURLWithPath: r.root.path), overview: r.overview)
            }
            .padding(8).frame(maxWidth: .infinity).background(
              .orange.opacity(0.22))
          }
          if r.overview && a.page != .changes {
            Discovery(report: r)
          } else {
            switch a.page {
            case .overview: Overview(report: r, node: node)
            case .browse: Browser(report: r, node: node)
            case .changes: Changes(report: r)
            case .clean: Cleanup(report: r)
            case .history: EmptyView()
            }
          }
        } else {
          if t == .crystal { CrystalWelcome() } else { welcome }
        }
        footer
      }.padding(.horizontal, t == .mac ? 30 : 40)
    }
    .background(t.bg).foregroundStyle(t.ink).tint(t.accent)
    .font(.system(size: 14, design: t.type))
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
    .alert(
      "移入废纸篓？",
      isPresented: Binding(get: { a.pendingDelete != nil }, set: { if !$0 { a.pendingDelete = nil } })
    ) {
      Button("移入废纸篓", role: .destructive) {
        if let item = a.pendingDelete { a.trash(item) }
      }
      Button("取消", role: .cancel) { a.pendingDelete = nil }
    } message: {
      if let item = a.pendingDelete {
        Text("将移入废纸篓，仍可在操作记录中恢复。" + "\n" + item.name + " · " + sizeText(item.bytes))
      } else {
        Text("")
      }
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
      if t == .crystal {
        CrystalMark()
      } else if t == .console {
        Image(systemName: "gamecontroller.fill").font(.system(size: 30))
          .foregroundStyle(
            LinearGradient(
              stops: [
                .init(color: t.swatch(0), location: 0.49),
                .init(color: t.swatch(1), location: 0.51),
              ], startPoint: .leading, endPoint: .trailing))
      } else if t == .eclipse {
        Image(systemName: "sun.haze.fill").font(.system(size: 25)).foregroundStyle(t.accent)
      } else {
        Image(systemName: "chart.pie.fill").font(.system(size: 26)).foregroundStyle(t.accent)
      }
      Text("Disk Atlas").font(
        .system(
          size: t == .eclipse ? 23 : 20, weight: .bold, design: t == .eclipse ? .serif : .rounded)
      ).tracking(-0.5).fixedSize()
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
      .fontWeight(a.page == p ? .semibold : .regular)
      .padding(.horizontal, t == .mac || t == .crystal ? 12 : 6).padding(.vertical, 10)
      .foregroundStyle(a.page == p ? (t == .crystal ? t.ink : t.accent) : t.muted)
      .background(
        t == .mac && a.page == p ? .white.opacity(0.85) : Color.clear,
        in: RoundedRectangle(cornerRadius: 9)
      )
      .background {
        if t == .crystal {
          if a.page == p {
            Capsule().fill(t.ink.opacity(0.075))
          } else if highlighted == p {
            Capsule().fill(t.ink.opacity(0.04))
          }
        }
      }
      .overlay(alignment: .bottom) {
        if a.page == p && (t == .console || t == .eclipse) {
          Capsule().fill(t == .console ? t.swatch(0) : t.accent).frame(
            height: t == .console ? 3 : 1)
        }
      }
    }.buttonStyle(.plain).disabled(
      a.scanning || a.working || (a.report?.overview == true && (p == .browse || p == .clean))
    )
    .onHover { inside in
      if t == .crystal {
        if inside { highlighted = p } else if highlighted == p { highlighted = nil }
      }
    }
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
    HStack(spacing: 10) {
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
        a.panel = .ai
      } label: {
        Label("AI 解释", systemImage: "sparkles")
      }.buttonStyle(AtlasButton(theme: t)).disabled(
        a.report == nil || a.report?.overview == true || a.working || a.scanning
      )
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
      if a.report != nil && a.report?.overview == false {
        Button(a.discovery == nil ? "分析主目录" : "返回概览") {
          if a.discovery == nil { a.discover() } else { a.goBackToDiscovery() }
        }
      }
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
      Text(a.working ? "正在核对文件并更新记录" : a.summaryScan ? "正在统计主目录" : "正在只读扫描").font(.title2.bold())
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
      HStack(spacing: 32) {
        if t == .console {
          ConsoleVolume(volume: a.disk).frame(maxWidth: 520).padding(10)
        } else if t == .eclipse {
          Eclipse(node: nil, volume: a.disk, open: { _ in }, hovered: .constant(nil))
            .frame(maxWidth: 490, maxHeight: 490)
        } else {
          VolumeDial(volume: a.disk, theme: t).frame(maxWidth: 460, maxHeight: 450).padding(10)
        }
        VStack(alignment: .leading, spacing: 18) {
          Label(a.disk?.name ?? "本机磁盘", systemImage: "internaldrive").foregroundStyle(t.accent)
            .font(.headline)
          if let disk = a.disk, disk.available < disk.capacity / 10 {
            Label("可用空间低于 10%，建议先检查大目录", systemImage: "exclamationmark.triangle")
              .font(.callout).foregroundStyle(t.ink)
          }
          Text("空间都用在哪儿了？").font(.system(size: 31, weight: .semibold, design: t.titleType))
          Text("先统计主目录和隐藏文件夹，再深入分析大目录。扫描只读文件信息，不会移动文件。").foregroundStyle(t.muted).lineSpacing(6)
            .fixedSize(horizontal: false, vertical: true)
          HomeAction()
          HStack {
            Button {
              a.selectFolder()
            } label: {
              Label("选择文件夹", systemImage: "folder.badge.plus")
            }.buttonStyle(AtlasButton(theme: t))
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
struct DirectoryTitle: View {
  @EnvironmentObject var a: Atlas
  let node: Node
  var body: some View {
    HStack(spacing: 12) {
      if !a.trail.isEmpty && node.path == a.active?.path {
        Button {
          a.trail.removeLast()
          a.query = ""
        } label: {
          Image(systemName: "chevron.left")
        }.buttonStyle(AtlasButton(theme: a.theme)).help("上级目录").keyboardShortcut(
          "[", modifiers: .command)
      }
      VStack(alignment: .leading, spacing: 5) {
        Text(node.name).font(.system(size: 25, weight: .semibold, design: a.theme.titleType))
          .lineLimit(1).truncationMode(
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
        if let r = a.report {
          a.scan(URL(fileURLWithPath: r.root.path), after: a.page, overview: r.overview)
        }
      } label: {
        Label("重新扫描", systemImage: "arrow.clockwise")
      }.buttonStyle(AtlasButton(theme: a.theme))
    }.padding(.vertical, 18)
  }
}
