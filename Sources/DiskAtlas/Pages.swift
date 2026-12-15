import AtlasCore
import SwiftUI

struct Overview: View {
  @EnvironmentObject var a: Atlas
  let report: Report
  let node: Node
  var t: Theme { a.theme }
  var body: some View {
    VStack(spacing: 0) {
      DirectoryTitle(node: node)
      if t == .pixel { Forest().frame(height: 130).surface(t).padding(.bottom, 16) }
      HStack(spacing: 38) {
        if t == .orbit {
          Orbit(root: node, theme: t, open: a.open).id(node.path).padding(10).frame(
            maxWidth: .infinity, maxHeight: .infinity)
        }
        VStack(spacing: 14) {
          HStack {
            Text("占用 " + sizeText(node.bytes)).font(.title2.bold())
            Spacer()
            Button {
              a.page = .browse
            } label: {
              Label("浏览全部", systemImage: "list.bullet")
            }.buttonStyle(.plain).foregroundStyle(t.accent)
          }
          GeometryReader { geo in
            HStack(spacing: 0) {
              ForEach(Array(node.children.prefix(48).enumerated()), id: \.offset) { i, n in
                Rectangle().fill(t.swatch(i)).frame(
                  width: geo.size.width * Double(n.bytes) / Double(max(1, node.bytes)))
              }
            }
          }.frame(height: t == .mac ? 14 : 6).clipShape(RoundedRectangle(cornerRadius: 4))
          HStack {
            Text("当前目录 · \(node.children.count) 项")
            Spacer()
            Text("占比           磁盘占用     ")
          }.font(.caption).foregroundStyle(t.muted)
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(Array(node.children.prefix(40).enumerated()), id: \.offset) { i, n in
                Button {
                  a.open(n)
                } label: {
                  HStack(spacing: 12) {
                    if t == .orbit {
                      Circle().fill(t.swatch(i)).frame(width: 10)
                    } else {
                      Image(systemName: n.isDirectory ? "folder.fill" : "doc.fill").foregroundStyle(
                        t.swatch(i))
                    }
                    Text(n.name).lineLimit(1).truncationMode(.middle)
                    if n.incomplete { Image(systemName: "exclamationmark.circle").help("未完整读取") }
                    Spacer()
                    Text(
                      node.bytes > 0
                        ? String(format: "%.1f%%", 100 * Double(n.bytes) / Double(node.bytes)) : "—"
                    ).foregroundStyle(t.muted).font(.system(size: 12, design: .monospaced))
                    Text(sizeText(n.bytes)).fontWeight(.medium).frame(
                      width: 92, alignment: .trailing)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(t.muted)
                  }.padding(.vertical, 15).contentShape(Rectangle())
                }.buttonStyle(.plain).help(n.path)
                Divider()
              }
              if node.children.isEmpty {
                Text(node.incomplete ? "目录未完整读取，请查看扫描范围" : "空文件夹").padding(24)
              }
              if node.children.count > 40 {
                Button("浏览其余 \(node.children.count-40) 项") { a.page = .browse }.padding()
              }
            }
          }.id(node.path)
        }.padding(t == .orbit ? 0 : 18).frame(maxWidth: .infinity).background(
          t == .orbit ? Color.clear : t.panel, in: RoundedRectangle(cornerRadius: t.radius))
      }.frame(maxHeight: .infinity)
      HStack(spacing: 18) {
        Image(systemName: "square.stack.3d.up.fill").font(.title).foregroundStyle(t.accent)
        VStack(alignment: .leading, spacing: 6) {
          Text("可重建候选  " + sizeText(report.rebuild.reduce(0) { $0 + $1.bytes })).font(
            .title3.bold())
          Text("整个扫描范围内有 \(report.candidates.count) 项可检查，移入废纸篓前需复核。").foregroundStyle(t.muted).font(
            .callout)
        }
        Spacer()
        Button {
          a.page = .clean
        } label: {
          Label("查看清理建议", systemImage: "arrow.right")
        }.buttonStyle(AtlasButton(theme: t, primary: true))
      }.padding(20).surface(t).padding(.top, 18)
    }
  }
}

struct FileRow: View {
  @EnvironmentObject var a: Atlas
  let n: Node
  var navigate = false
  var selectable = false
  var body: some View {
    HStack(spacing: 14) {
      if selectable {
        Toggle(
          "选择 " + n.name,
          isOn: Binding(get: { a.selected.contains(n.path) }, set: { _ in a.toggle(n) })
        ).labelsHidden().toggleStyle(.checkbox).disabled(a.stale)
      }
      Image(systemName: n.isDirectory ? "folder.fill" : "doc.text.fill").font(.title2)
        .foregroundStyle(a.theme.accent)
      Button {
        if navigate { a.open(n) } else { a.inspect(n) }
      } label: {
        VStack(alignment: .leading, spacing: 4) {
          Text(n.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
          Text(n.path).foregroundStyle(a.theme.muted).font(.caption).lineLimit(1).truncationMode(
            .middle)
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.help(n.path)
      Text(n.risk.name).font(.caption).foregroundStyle(
        n.risk == .build ? a.theme.accent : a.theme.muted)
      Text(sizeText(n.bytes)).monospacedDigit().frame(width: 95, alignment: .trailing)
      Button {
        a.show(n)
      } label: {
        Image(systemName: "magnifyingglass")
      }.help("在 Finder 中显示")
      Button {
        a.inspect(n)
      } label: {
        Image(systemName: "info.circle")
      }.help("查看详情")
    }.buttonStyle(.plain).padding(.vertical, 10)
    Divider()
  }
}
struct Browser: View {
  @EnvironmentObject var a: Atlas
  let report: Report
  let node: Node
  @State var large = false
  @State var kind: AtlasCore.Category?
  @State var sort = 0
  var entries: [Node] {
    let list =
      large
      ? (report.categories.first { $0.category == kind }?.largest ?? report.largest) : node.children
    let result =
      a.query.isEmpty ? list : list.filter { $0.name.localizedCaseInsensitiveContains(a.query) }
    if sort == 1 {
      return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    if sort == 2 { return result.sorted { $0.changed > $1.changed } }
    return result
  }
  var body: some View {
    VStack(alignment: .leading) {
      DirectoryTitle(node: large ? report.root : node)
      HStack {
        Picker("范围", selection: $large) {
          Text("当前目录").tag(false)
          Text("大文件与分类").tag(true)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
        Spacer()
        TextField("筛选当前列表", text: $a.query).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
        Picker("排序", selection: $sort) {
          Text("磁盘占用").tag(0)
          Text("名称").tag(1)
          Text("最近修改").tag(2)
        }.frame(width: 150)
      }
      if large {
        HStack {
          Picker("按文件类型", selection: $kind) {
            Text("全部 · 前 200 项").tag(nil as AtlasCore.Category?)
            ForEach(report.categories, id: \.category) { g in
              Text(g.category.rawValue + " · " + sizeText(g.bytes)).tag(Optional(g.category))
            }
          }.fixedSize()
          if let group = report.categories.first(where: { $0.category == kind }) {
            Text("共 \(group.count) 个文件，最多显示前 50 项").foregroundStyle(a.theme.muted)
          }
        }
      }
      let filtered = entries
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(filtered) { n in
            FileRow(
              n: n, navigate: true,
              selectable: n.risk != .protected && report.candidates.contains { $0.path == n.path })
          }
          if filtered.isEmpty { Text("当前没有匹配的项目").padding() }
        }
      }.id(node.path)
    }
  }
}
struct Cleanup: View {
  @EnvironmentObject var a: Atlas
  let report: Report
  @State var filter = 0
  var goal: Int64 {
    guard let n = Double(a.goal), n > 0, n < 1e8 else { return 0 }
    return Int64(n * 1e9)
  }
  var body: some View {
    let plan = Planner.propose(report, goal: goal)
    let total = plan.reduce(Int64(0)) { $0 + $1.bytes }
    VStack(alignment: .leading, spacing: 16) {
      Text("按容量规划").font(.title.bold()).padding(.top, 18)
      HStack(spacing: 12) {
        Text("希望腾出")
        TextField("目标", text: $a.goal).textFieldStyle(.roundedBorder).frame(width: 78)
        Text("GB")
        Divider().frame(height: 26)
        VStack(alignment: .leading, spacing: 4) {
          Text(
            goal == 0
              ? "请输入有效的 GB 数值"
              : "建议 \(plan.count) 项 · " + sizeText(total)
                + (goal > total ? "，尚差 " + sizeText(goal - total) : ""))
          Text("仅使用可重建候选。实际释放量以磁盘复测为准。").font(.caption).foregroundStyle(a.theme.muted)
        }
        Spacer()
        Button("将建议加入清单") {
          a.selected.formUnion(plan.map(\.path))
          a.panel = .review
        }.buttonStyle(AtlasButton(theme: a.theme, primary: true)).disabled(plan.isEmpty || a.stale)
      }.padding(18).surface(a.theme)
      HStack {
        Picker("筛选", selection: $filter) {
          Text("全部").tag(0)
          Text("可重建").tag(1)
          Text("需核对").tag(2)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 256)
        Spacer()
        Text("已选 \(a.selected.count) 项 · " + sizeText(a.sum))
        Button("复核清单") { a.panel = .review }.buttonStyle(AtlasButton(theme: a.theme))
      }
      let rows = report.candidates.filter {
        filter == 0 || (filter == 1 ? $0.risk == .build : $0.risk == .review)
      }
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(rows) { n in FileRow(n: n, selectable: true) }
          if rows.isEmpty {
            Text("没有符合条件的项目。最近 30 天内修改的内容和受保护目录会保留。").foregroundStyle(a.theme.muted).padding(
              .top, 65)
          }
        }
      }
    }
  }
}
struct Changes: View {
  @EnvironmentObject var a: Atlas
  let report: Report
  @State var priorID: UUID?
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("空间变化").font(.title.bold()).padding(.top, 20)
      if let now = a.snapshots.first,
        let prev = a.snapshots.dropFirst().first(where: { $0.id == priorID })
          ?? a.snapshots.dropFirst().first
      {
        HStack {
          Picker("与此快照比较", selection: Binding(get: { prev.id }, set: { priorID = $0 })) {
            ForEach(a.snapshots.dropFirst()) { s in
              Text(
                s.date.formatted(date: .abbreviated, time: .standard) + " · " + sizeText(s.total)
              ).tag(s.id)
            }
          }.fixedSize()
          Spacer()
          Text(
            now.partial || prev.partial
              ? "部分覆盖 · 仅比较完整的共同项"
              : (now.total >= prev.total ? "增加 " : "减少 ") + sizeText(abs(now.total - prev.total))
          ).foregroundStyle(a.theme.accent)
        }
        let changes = now.changes(since: prev)
        ScrollView {
          LazyVStack {
            if changes.isEmpty { Text("没有可比较的变化").padding(30) }
            ForEach(changes) { d in
              HStack {
                Text(d.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(d.label).foregroundStyle(a.theme.muted)
                Text((d.change >= 0 ? "+" : "−") + sizeText(abs(d.change))).foregroundStyle(
                  d.change > 0 ? .orange : a.theme.accent
                ).frame(width: 115, alignment: .trailing)
              }.padding(.vertical, 12)
              Divider()
            }
          }
        }
      } else {
        Text(a.keepHistory ? "再次扫描同一目录后，可以对比一级目录和文件的占用变化。" : "快照已关闭。可在设置中开启本机快照。").foregroundStyle(
          a.theme.muted)
        Button("重新扫描") { a.scan(URL(fileURLWithPath: report.root.path), after: .changes) }
          .buttonStyle(AtlasButton(theme: a.theme))
        Spacer()
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
struct HistoryPage: View {
  @EnvironmentObject var a: Atlas
  @State var restoring: Receipt?
  @State var forget: Receipt?
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("操作记录").font(.title.bold()).padding(.top, 20)
      Text(a.resultNote.isEmpty ? "恢复需要原目录仍在，且废纸篓尚未清空。" : a.resultNote).foregroundStyle(
        a.theme.muted)
      ScrollView {
        LazyVStack(alignment: .leading) {
          if a.receipts.isEmpty { Text("暂无操作记录").padding(.vertical, 20) }
          ForEach(a.receipts) { item in
            HStack {
              VStack(alignment: .leading, spacing: 6) {
                Text(item.original).lineLimit(1).truncationMode(.middle).help(item.original)
                Text(item.date.formatted() + " · " + sizeText(item.bytes) + " · " + item.message)
                  .font(.caption).foregroundStyle(a.theme.muted)
              }
              Spacer()
              if item.state == .moved {
                Button("恢复") { restoring = item }.buttonStyle(AtlasButton(theme: a.theme))
              }
              Button("移除记录") { forget = item }.buttonStyle(.plain)
            }.padding(.vertical, 10)
            Divider()
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .alert(
      "恢复到原位置？",
      isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
      presenting: restoring
    ) { item in
      Button("恢复") { a.restore(item) }
      Button("取消", role: .cancel) {}
    } message: { item in
      Text(item.original)
    }
    .alert(
      "仅移除这条记录？", isPresented: Binding(get: { forget != nil }, set: { if !$0 { forget = nil } }),
      presenting: forget
    ) { item in
      Button("移除记录", role: .destructive) {
        do {
          try a.history?.forget(item.id)
          a.loadReceipts()
        } catch { a.warning = error.localizedDescription }
      }
      Button("取消", role: .cancel) {}
    } message: { _ in
      Text("文件将保留，应用内的恢复入口会消失。")
    }
  }
}
