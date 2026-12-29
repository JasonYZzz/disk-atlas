import AtlasCore
import SwiftUI

struct Browser: View {
  @EnvironmentObject var a: Atlas
  let report: Report
  let node: Node
  @State private var all = false
  @State private var sort = 0
  @State private var filter = SearchFilter()
  @State private var matches = [Node]()
  @State private var searching = false
  @State private var error = ""
  @State private var limit = 200
  @AppStorage("savedFilter") private var saved = Data()

  private var entries: [Node] {
    if all { return matches }
    let list =
      a.query.isEmpty
      ? node.children : node.children.filter { $0.name.localizedCaseInsensitiveContains(a.query) }
    return sorted(list, by: sort)
  }
  private func sorted(_ list: [Node], by key: Int) -> [Node] {
    if key == 1 {
      return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    if key == 3 { return list.sorted { $0.estimate > $1.estimate } }
    if key == 2 { return list.sorted { $0.changed > $1.changed } }
    return list
  }
  private var controls: some View {
    HStack {
      Picker("范围", selection: $all) {
        Text("当前目录").tag(false)
        Text(node.path == report.root.path ? "全部文件" : "含子目录").tag(true)
      }.labelsHidden().pickerStyle(.segmented).fixedSize()
      TextField(all ? "文件名或路径" : "筛选当前列表", text: all ? $filter.text : $a.query)
        .textFieldStyle(.roundedBorder).frame(maxWidth: 230)
      Menu {
        Picker("排序", selection: $sort) {
          Text("磁盘占用").tag(0)
          Text("名称").tag(1)
          Text("最近修改").tag(2)
          Text("独占空间").tag(3)
        }
      } label: {
        Label(["磁盘占用", "名称", "最近修改", "独占空间"][sort], systemImage: "arrow.up.arrow.down")
      }.menuStyle(.borderlessButton).fixedSize()
      Spacer()
      Button("扩展名") { a.panel = .types }
      Button("本地查重") { a.panel = .compare }.disabled(a.stale)
      Button("导出摘要") { a.panel = .export }
    }
  }
  private var filters: some View {
    HStack {
      Menu {
        Picker("类型", selection: $filter.kind) {
          Text("所有类型").tag(nil as AtlasCore.Category?)
          ForEach(report.categories, id: \.category) { g in
            Text(g.category.rawValue + " · " + sizeText(g.bytes)).tag(Optional(g.category))
          }
        }
      } label: {
        Text(
          filter.kind.map { kind in
            kind.rawValue + " · "
              + sizeText(report.categories.first(where: { $0.category == kind })?.bytes ?? 0)
          } ?? "所有类型")
      }.menuStyle(.borderlessButton).frame(maxWidth: 190, alignment: .leading)
      Menu {
        Picker("风险", selection: $filter.risk) {
          Text("所有风险").tag(nil as Risk?)
          ForEach([Risk.build, .review, .protected], id: \.self) { Text($0.name).tag(Optional($0)) }
        }
      } label: {
        Text(filter.risk?.name ?? "所有风险")
      }.menuStyle(.borderlessButton).fixedSize()
      Menu {
        Picker("修改时间", selection: $filter.days) {
          Text("不限时间").tag(0)
          ForEach([7, 30, 90, 365], id: \.self) { Text("\($0) 天未修改").tag($0) }
        }
      } label: {
        Text(filter.days == 0 ? "不限时间" : "\(filter.days) 天未修改")
      }.menuStyle(.borderlessButton).fixedSize()
      TextField("最少 MB", text: $filter.minMB).frame(width: 80)
      Spacer()
      Menu("筛选条件") {
        Button("保存当前条件到本机") { saved = (try? JSONEncoder().encode(filter)) ?? Data() }
        Button("载入上次保存") {
          if let value = try? JSONDecoder().decode(SearchFilter.self, from: saved) {
            filter = value
          }
        }.disabled(saved.isEmpty)
        Button("重置") { filter = SearchFilter() }
        Button("忘记已保存条件") { saved = Data() }.disabled(saved.isEmpty)
      }.menuStyle(.borderlessButton).fixedSize()
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      DirectoryTitle(node: node)
      controls
      if all { filters }
      if all, let ext = filter.fileExtension {
        Button((ext.isEmpty ? "无扩展名" : "." + ext) + "　× 清除筛选") { filter.fileExtension = nil }
      }
      let list = entries
      Text(searching ? "正在筛选…" : error.isEmpty ? "匹配 \(list.count) 项" : error)
        .font(.callout).foregroundStyle(a.theme.muted)
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(list.prefix(limit)) { n in
            FileRow(
              n: n, navigate: true,
              selectable: n.risk != .protected && report.candidates.contains { $0.path == n.path },
              showsDelete: true)
          }
          if limit < list.count { Button("继续显示") { limit += 200 }.padding() }
        }
      }.id(node.path)
    }
    .onAppear {
      #if DEBUG
        if CommandLine.arguments.contains("--visual-test") && a.theme == .mac { all = true }
      #endif
    }
    .onChange(of: a.browseExtension, initial: true) {
      if let ext = a.browseExtension {
        filter = SearchFilter()
        filter.fileExtension = ext
        all = true
        a.browseExtension = nil
      }
    }
    .onChange(of: all) { limit = 200 }
    .task(id: Request(path: node.path, all: all, filter: filter, sort: sort, date: report.date)) {
      error = ""
      searching = all
      limit = 200
      matches = []
      guard all else { return }
      let input = filter
      let key = sort
      let job = Task.detached(priority: .userInitiated) { () throws -> [Node] in
        try await Task.sleep(for: .milliseconds(150))
        let list = try input.results(report, within: node)
        try Task.checkCancellation()
        if key == 1 {
          return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        if key == 3 { return list.sorted { $0.estimate > $1.estimate } }
        if key == 2 { return list.sorted { $0.changed > $1.changed } }
        return list
      }
      do {
        let result = try await withTaskCancellationHandler(
          operation: { try await job.value }, onCancel: { job.cancel() })
        try Task.checkCancellation()
        matches = result
      } catch is CancellationError { return } catch { self.error = error.localizedDescription }
      searching = false
    }
  }

  private struct Request: Equatable {
    let path: String
    let all: Bool
    let filter: SearchFilter
    let sort: Int
    let date: Date
  }
}
