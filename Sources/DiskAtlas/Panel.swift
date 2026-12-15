import AtlasCore
import SwiftUI

struct PanelView: View {
  @EnvironmentObject var a: Atlas
  @Environment(\.dismiss) var dismiss
  @AppStorage("statusItem") var statusItem = false
  let panel: Panel
  @AppStorage("days") var days = 30
  @AppStorage("cap") var cap = 64
  @AppStorage("watchRoot") var watchRoot = ""
  @AppStorage("watchGB") var watchGB = 20
  @State var confirm = false
  @State var clear = false
  @State var verified = false
  var title: String {
    switch panel {
    case .settings: return "偏好设置"
    case .review: return "清理清单"
    case .detail: return "项目详情"
    case .compare: return "本地查重"
    case .export: return "预览匿名报告"
    case .coverage: return "扫描范围"
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text(title).font(.title2.bold())
        Spacer()
        Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Divider()
      switch panel {
      case .settings: settings
      case .review: review
      case .detail: details
      case .coverage: coverage
      case .compare: ComparePanel()
      case .export: ExportPanel()
      }
    }.padding(26).frame(width: 600)
      .background(a.theme.bg).foregroundStyle(a.theme.ink).tint(a.theme.accent)
      .preferredColorScheme(a.theme.dark ? .dark : .light)
  }
  var settings: some View {
    Group {
      Picker("界面主题", selection: $a.theme) {
        ForEach(Theme.allCases) { t in Text(t.rawValue).tag(t) }
      }.pickerStyle(.segmented)
      Toggle("在菜单栏显示 Disk Atlas", isOn: $statusItem)
      if statusItem {
        HStack {
          if let r = a.report {
            Button("监测当前卷 · " + r.volume.name) {
              UserDefaults.standard.set(Int(r.root.identity.device), forKey: "watchDevice")
              watchRoot = r.root.path
            }
          }
          if !watchRoot.isEmpty {
            Stepper("低于 \(watchGB) GB 提示", value: $watchGB, in: 1...500)
            Button("停止") { watchRoot = "" }
          }
        }
        if !watchRoot.isEmpty { Text(watchRoot).lineLimit(1).truncationMode(.middle) }
      }
      HStack {
        Toggle("保存目录快照", isOn: $a.keepHistory)
        Picker("保留", selection: $days) {
          ForEach([7, 14, 30], id: \.self) { Text("\($0) 天").tag($0) }
        }
        Picker("数据上限", selection: $cap) {
          ForEach([16, 32, 64], id: \.self) { Text("\($0) MB").tag($0) }
        }
      }
      if !a.retained.isEmpty {
        Menu("解除项目保留（\(a.retained.count)）") {
          ForEach(a.retained.sorted(), id: \.self) { path in
            Button(path) { a.retained.remove(path) }
          }
        }
      }
      HStack {
        Text("上限在写入时生效。关闭后不再新建快照。").foregroundStyle(a.theme.muted)
        Spacer()
        Button("清空快照…") { clear = true }
      }
      .alert("清空所有目录快照？", isPresented: $clear) {
        Button("清空", role: .destructive) { a.clear() }
        Button("取消", role: .cancel) {}
      }
      Divider()
      HStack {
        Text("排除子目录").font(.headline)
        Spacer()
        Button("添加…") { a.selectFolder(exclude: true) }
      }
      ScrollView {
        ForEach(a.exclusions, id: \.self) { path in
          HStack {
            Text(path).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button("移除") {
              a.exclusions.removeAll { $0 == path }
              a.invalidate()
            }
          }
        }
      }.frame(height: 95)
      Text("新规则在下次扫描生效。选择目录 ⌘O　重新扫描 ⌘R").font(.caption).foregroundStyle(a.theme.muted)
    }
  }
  @ViewBuilder var coverage: some View {
    if let r = a.report {
      Text(r.root.path).textSelection(.enabled)
      Text("\(r.date.formatted()) · \(r.root.files) 个文件 · 跳过 \(r.skipped) 项")
      Text("逻辑大小 " + sizeText(r.root.logical) + "　分配空间 " + sizeText(r.root.bytes))
      Text("不跟随链接，不跨卷。硬链接只计算一次。共享块、快照和压缩可能影响实际释放量。以下最多列出 200 条。").foregroundStyle(a.theme.muted)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 8) {
          ForEach(Array(r.warnings.enumerated()), id: \.offset) { _, s in
            Text(s).textSelection(.enabled)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: 240)
    } else {
      Text("尚未扫描。只读取所选目录的本地元数据，不上传文件或路径。")
    }
  }
  @ViewBuilder var details: some View {
    if let n = a.detail {
      HStack {
        Text(n.name).font(.title3.bold()).lineLimit(1).truncationMode(.middle)
        Spacer()
        if !n.isDirectory { PreviewButton(node: n, shortcut: true) }
      }
      Text(n.path).textSelection(.enabled)
      Text("分配空间 " + sizeText(n.bytes) + "　逻辑大小 " + sizeText(n.logical))
      Text("最近修改 " + n.changed.formatted() + "　·　" + n.risk.name)
      Text(n.reason).foregroundStyle(a.theme.muted)
      if n.risk == .build {
        Text(n.evidence)
        Text("所属项目或位置 · " + n.owner).textSelection(.enabled)
      }
      if n.isDirectory {
        let path = n.risk == .build && [".build", ".next"].contains(n.name) ? n.owner : n.path
        Toggle(
          "保留此项目，禁止加入清单",
          isOn: Binding(
            get: { a.retained.contains(path) },
            set: {
              if $0 { a.retained.insert(path) } else { a.retained.remove(path) }
            }))
        Text(path).font(.caption).lineLimit(1).truncationMode(.middle)
      }
      HStack {
        Button("在 Finder 中显示") { a.show(n) }
        if n.isDirectory && !a.exclusions.contains(n.path) {
          Button("排除此目录") {
            a.exclusions.append(n.path)
            a.invalidate()
            dismiss()
          }
        }
        Spacer()
        if a.report?.candidates.contains(where: { $0.path == n.path }) == true {
          Button(a.selected.contains(n.path) ? "移出清单" : "加入清单") {
            a.toggle(n)
            dismiss()
          }.buttonStyle(AtlasButton(theme: a.theme, primary: true)).disabled(
            a.stale || n.overlaps(a.retained))
        }
      }
    }
  }
  @ViewBuilder var review: some View {
    if a.selected.isEmpty {
      Text("清单为空。请先检查各项用途和处理影响。")
      if a.report != nil {
        Button("查看清理建议") {
          dismiss()
          a.page = .clean
        }.buttonStyle(AtlasButton(theme: a.theme, primary: true))
      }
    } else {
      HStack {
        Text("已选 \(a.selected.count) 项 · " + sizeText(a.sum)).font(.headline)
        Spacer()
        if let r = a.report { Validity(report: r) }
      }
      if let capacity = a.capacity {
        Text("目标可用 " + sizeText(capacity.target) + " · 已选体积不等于已释放空间").foregroundStyle(a.theme.muted)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 12) {
          ForEach(a.chosen) { n in
            HStack {
              Text(n.path).textSelection(.enabled)
              Spacer()
              if !n.isDirectory { PreviewButton(node: n) }
              Button("定位") { a.show(n) }
              Button("移出") {
                a.toggle(n)
                verified = false
              }
            }
            Text(
              (a.suggested.contains(n.path) ? "按建议加入" : "手动加入") + " · " + sizeText(n.bytes) + " · "
                + n.changed.formatted())
            Text(n.risk.name + "　" + n.evidence).font(.callout)
              .foregroundStyle(a.theme.muted)
            Divider()
          }
        }
      }.frame(maxHeight: 280)
      Toggle("我已退出相关应用，确认所选项目可以移走", isOn: $verified)
      HStack {
        Text("移入废纸篓后仍占用空间。").foregroundStyle(a.theme.muted)
        Spacer()
        TimelineView(.periodic(from: .now, by: 1)) { context in
          Button("移入废纸篓…") { confirm = true }
            .disabled(
              !verified || a.stale || a.history == nil
                || (a.report?.date.addingTimeInterval(900) ?? .distantPast) <= context.date
            )
            .controlSize(.large)
        }.fixedSize()
      }.alert("确定移入废纸篓？", isPresented: $confirm) {
        Button("移入废纸篓", role: .destructive) { a.move() }
        Button("取消", role: .cancel) {}
      } message: {
        Text("共 \(a.selected.count) 项，" + sizeText(a.sum) + "。已变更的项目将被跳过。")
      }
    }
  }
}
