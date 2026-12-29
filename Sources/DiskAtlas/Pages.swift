import AtlasCore
import SwiftUI

struct Overview: View {
  @EnvironmentObject var a: Atlas
  let report: Report
  let node: Node
  var t: Theme { a.theme }
  @State private var hovered: Int?
  var body: some View {
    VStack(spacing: 0) {
      DirectoryTitle(node: node)
      if t == .console {
        ConsoleShelf(node: node).id(node.path)
      } else if t == .crystal {
        CrystalDirectory(node: node).id(node.path)
      } else {
        directory.id(node.path)
      }
      suggestions
    }.onChange(of: node.path) { hovered = nil }.onChange(of: t) { hovered = nil }
  }

  private var directory: some View {
    HStack(spacing: 38) {
      if t == .eclipse {
        Eclipse(
          node: node, volume: nil, open: a.open, browse: { a.page = .browse }, hovered: $hovered
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if t == .orbit {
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
        if t == .eclipse {
          Text(node.bytes == 0 ? "当前目录没有已计量的占用。" : "悬停查看占比，点击光环或列表查看项目。").font(.callout)
            .foregroundStyle(t.muted).frame(maxWidth: .infinity, alignment: .leading)
        } else {
          GeometryReader { geo in
            HStack(spacing: 0) {
              ForEach(Array(node.children.prefix(48).enumerated()), id: \.offset) { i, n in
                Rectangle().fill(t.swatch(i)).frame(
                  width: geo.size.width * Double(n.bytes) / Double(max(1, node.bytes)))
              }
            }
          }.frame(height: t == .mac ? 14 : 6).clipShape(RoundedRectangle(cornerRadius: 4))
        }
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
                  if t == .eclipse {
                    Text(String(format: "%02d", i + 1)).monospacedDigit().foregroundStyle(
                      t.swatch(i))
                  } else if t == .orbit {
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
                .background(t == .eclipse && hovered == i ? t.swatch(i).opacity(0.14) : Color.clear)
                .onHover { inside in
                  if t == .eclipse {
                    if inside { hovered = i } else if hovered == i { hovered = nil }
                  }
                }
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
      }.padding(t.dark ? 0 : 18).frame(maxWidth: .infinity).background(
        t.dark ? Color.clear : t.panel, in: RoundedRectangle(cornerRadius: t.radius))
    }.frame(maxHeight: .infinity)
  }

  private var suggestions: some View {
    let rebuild = report.rebuild.filter { !$0.overlaps(a.retained) }
    let manual = report.candidates.filter { $0.risk == .review && !$0.overlaps(a.retained) }.count
    let title: String
    if manual == 0 && rebuild.isEmpty {
      title = "查看大目录与项目批次"
    } else if rebuild.isEmpty {
      title = "仅有需手动核对的文件"
    } else {
      title = "预计可回收  " + sizeText(rebuild.reduce(0) { $0 + $1.estimate })
    }
    return HStack(spacing: 18) {
      Image(systemName: "square.stack.3d.up.fill").font(.title).foregroundStyle(t.accent)
      VStack(alignment: .leading, spacing: 6) {
        Text(title).font(.title3.bold())
        Text(
          (manual == 0 && rebuild.isEmpty)
            ? "没有可自动规划的缓存。已读文件独占 " + report.root.privateText + "，可按目录核对。"
            : "扫描范围内有 \(rebuild.count) 项缓存候选，另有 \(manual) 项需手动核对。移入废纸篓后仍占空间。"
        )
        .foregroundStyle(t.muted).font(.callout)
      }
      Spacer()
      Button {
        a.page = .clean
      } label: {
        Label((manual == 0 && rebuild.isEmpty) ? "检查占用" : "查看清理建议", systemImage: "arrow.right")
      }.buttonStyle(AtlasButton(theme: t, primary: true))
    }.padding(18).surface(t).padding(.vertical, 16)
  }
}

struct FileRow: View {
  @EnvironmentObject var a: Atlas
  let n: Node
  var navigate = false
  var selectable = false
  var recommended = false
  var showsDelete = false
  var body: some View {
    HStack(spacing: 14) {
      if selectable {
        Toggle(
          "选择 " + n.name,
          isOn: Binding(get: { a.selected.contains(n.path) }, set: { _ in a.toggle(n) })
        ).labelsHidden().toggleStyle(.checkbox).disabled(a.stale || n.overlaps(a.retained))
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
      if recommended {
        Text(a.selected.contains(n.path) ? "方案内 · 已选" : "建议新增").font(.caption).foregroundStyle(
          a.theme.accent)
      }
      if !n.isDirectory { PreviewButton(node: n) }
      Text(n.overlaps(a.retained) ? "已保留" : n.risk.name).font(.caption).foregroundStyle(
        n.risk == .build ? a.theme.accent : a.theme.muted)
      VStack(alignment: .trailing, spacing: 3) {
        Text(sizeText(n.bytes))
        Text("独占 " + n.privateText).font(.caption).foregroundStyle(a.theme.muted)
      }.monospacedDigit().frame(minWidth: 102, alignment: .trailing)
      Button {
        a.show(n)
      } label: {
        Image(systemName: "magnifyingglass")
      }.help("在 Finder 中显示")
      if showsDelete && a.canDelete(n) {
        Button {
          a.requestDelete(n)
        } label: {
          Image(systemName: "trash")
        }.help("移入废纸篓，可在操作记录中恢复")
      }
      Button {
        a.inspect(n)
      } label: {
        Image(systemName: "info.circle")
      }.help("查看详情")
    }.buttonStyle(.plain).padding(.vertical, 10)
    Divider()
  }
}
struct Cleanup: View {
  @EnvironmentObject var a: Atlas
  let report: Report
  @State var filter = 0
  private func planning(_ plan: [Node]) -> some View {
    let capacity = a.capacity
    let goal = capacity?.required ?? 0
    let total = plan.reduce(Int64(0)) { $0 + $1.estimate }
    let fresh = Set(plan.map(\.path)).subtracting(a.selected)
    return VStack(alignment: .leading, spacing: 12) {
      HStack {
        Picker("目标", selection: $a.finalGoal) {
          Text("再腾出").tag(false)
          Text("最终可用").tag(true)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
        TextField("容量", text: $a.goal).textFieldStyle(.roundedBorder).frame(width: 76)
        Text("GB")
        Spacer()
        Menu {
          Picker("方案", selection: $a.strategy) {
            ForEach(Strategy.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }
        } label: {
          Text("方案 · " + a.strategy.rawValue)
        }
        .menuStyle(.borderlessButton).fixedSize()
        Button("加入建议并复核") {
          a.selected.formUnion(fresh)
          a.suggested.formUnion(fresh)
          a.panel = .review
        }.buttonStyle(AtlasButton(theme: a.theme, primary: true)).disabled(plan.isEmpty || a.stale)
      }
      HStack {
        if capacity == nil {
          Text("请输入有效容量")
        } else if goal == 0 {
          Text("当前可用量已达到目标，无需添加建议。")
        } else {
          Text(
            "需增加 " + sizeText(goal) + "　预计可回收 " + sizeText(total) + "　还差 "
              + sizeText(max(0, goal - total)))
          Spacer()
          Text("新增 \(fresh.count) 项 · 已在清单 \(plan.count-fresh.count) 项")
        }
      }.font(.headline).monospacedDigit()
      Text("只计可重建项的已知独占空间。移入废纸篓仍占空间，实际变化请在操作记录复测。")
        .font(.callout).foregroundStyle(a.theme.muted)
    }.padding(16).surface(a.theme)
  }
  var body: some View {
    let plan = Planner.propose(
      report, goal: a.capacity?.required ?? 0, strategy: a.strategy, retained: a.retained)
    let recommended = Set(plan.map(\.path))
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("按容量规划").font(.title.bold())
        Spacer()
        Text(report.volume.name + " · 可用 " + sizeText(a.disk?.available ?? report.volume.available))
        Validity(report: report)
      }.padding(.top, 16)
      Text(
        "\(report.date.formatted()) · \(report.skipped == 0 ? "扫描完整" : "跳过 \(report.skipped) 项") · \(report.root.path)"
      )
      .foregroundStyle(a.theme.muted).lineLimit(1).truncationMode(.middle)
      planning(plan)
      HStack {
        Picker("筛选", selection: $filter) {
          Text("全部").tag(0)
          Text("可重建").tag(1)
          Text("需核对").tag(2)
          Text("大目录").tag(3)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 292)
        Spacer()
        Text("已选 \(a.selected.count) 项 · " + sizeText(a.sum))
        Button("维护缓存") { a.panel = .maintenance }
        Button("复核清单") { a.panel = .review }.buttonStyle(AtlasButton(theme: a.theme))
      }
      let rows = report.candidates.filter {
        filter == 0 || (filter == 1 ? $0.risk == .build : $0.risk == .review)
      }
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(rows) { n in
            FileRow(n: n, selectable: true, recommended: recommended.contains(n.path))
          }
          if filter == 3 || (filter == 0 && rows.isEmpty) {
            InspectionList(node: a.active ?? report.root, isRoot: a.trail.isEmpty)
          } else if rows.isEmpty {
            Text("没有符合条件的项目，可切换到大目录查看。")
              .foregroundStyle(a.theme.muted).padding(.top, 40)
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
  @State private var growthOnly = true
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text("空间变化").font(.title.bold())
        Spacer()
        if !report.overview {
          Toggle(
            "下次起记录此目录的深层路径",
            isOn: Binding(
              get: { a.deepRoots.contains(report.root.path) },
              set: {
                if $0 {
                  a.deepRoots.insert(report.root.path)
                } else {
                  a.deepRoots.remove(report.root.path)
                }
              }
            )
          ).disabled(!a.keepHistory)
        }
        Button("重新扫描") {
          a.scan(URL(fileURLWithPath: report.root.path), after: .changes, overview: report.overview)
        }
      }.padding(.top, 18)
      Text(report.overview ? "对比两次主目录概览的一级占用，跳过的子树不参与比较。" : "每种记录模式需要两次同范围扫描。深层数据包含父子项，变化量不能相加。")
        .font(.callout).foregroundStyle(a.theme.muted)
      if let now = a.snapshots.first,
        let prev = a.snapshots.dropFirst().first(where: { $0.id == priorID })
          ?? a.snapshots.dropFirst().first
      {
        HStack {
          Menu {
            Picker("与此快照比较", selection: Binding(get: { prev.id }, set: { priorID = $0 })) {
              ForEach(a.snapshots.dropFirst()) { s in
                Text(
                  s.date.formatted(date: .abbreviated, time: .standard) + " · " + sizeText(s.total)
                ).tag(s.id)
              }
            }
          } label: {
            Text("对比 " + prev.date.formatted() + (now.deep == true ? " · 深层" : " · 一级"))
          }.menuStyle(.borderlessButton).fixedSize()
          Spacer()
          Text(
            now.partial || prev.partial
              ? "部分覆盖 · 仅比较完整的共同项"
              : (now.total >= prev.total ? "增加 " : "减少 ") + sizeText(abs(now.total - prev.total))
          ).foregroundStyle(a.theme.accent)
        }
        Toggle("仅看增长", isOn: $growthOnly).toggleStyle(.checkbox)
        let changes = now.changes(since: prev, root: report.root.path).filter {
          !growthOnly || $0.change > 0
        }
        ScrollView {
          LazyVStack {
            if changes.isEmpty { Text("没有可比较的变化").padding(30) }
            ForEach(changes) { d in
              HStack {
                Text(d.name).lineLimit(1).truncationMode(.middle).help(d.name)
                if let path = d.currentPath {
                  Button("查看") { if let n = report.root.find(path) { a.inspect(n) } }
                }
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
        let hint = a.keepHistory ? "再次扫描同一目录后，可以对比一级目录和文件的占用变化。" : "快照已关闭。可在设置中开启本机快照。"
        if a.theme == .crystal {
          CrystalPlaceholder(symbol: "chart.xyaxis.line", title: "暂无可比较的快照", detail: hint)
        } else {
          Text(hint).foregroundStyle(a.theme.muted)
          Spacer()
        }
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
      Text("净变化包含其他进程写入和系统快照的影响。").font(.caption).foregroundStyle(a.theme.muted)
      ScrollView {
        LazyVStack(alignment: .leading) {
          if a.receipts.isEmpty && a.theme != .crystal { Text("暂无操作记录").padding(.vertical, 20) }
          let grouped = Dictionary(grouping: a.receipts) { $0.batch ?? $0.id }
          let groups = grouped.values.sorted { $0[0].date > $1[0].date }
          ForEach(groups, id: \.first?.id) { group in
            BatchHeader(items: group)
            ForEach(group) { item in
              HStack {
                VStack(alignment: .leading, spacing: 6) {
                  Text(item.original).lineLimit(1).truncationMode(.middle).help(item.original)
                  Text(
                    item.date.formatted() + (item.bytes > 0 ? " · " + sizeText(item.bytes) : "")
                      + " · " + item.message
                  )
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
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.overlay {
        if a.receipts.isEmpty && a.theme == .crystal {
          CrystalPlaceholder(symbol: "clock.arrow.circlepath", title: "暂无操作记录")
        }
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
