import AtlasCore
import SwiftUI

struct HomeAction: View {
  @EnvironmentObject var a: Atlas
  var body: some View {
    Button {
      a.discover()
    } label: {
      Label("分析主目录", systemImage: "house.fill").frame(minWidth: 118)
    }.buttonStyle(AtlasButton(theme: a.theme, primary: true))
      .help("只读统计主目录和隐藏目录，按占用选择深入分析范围 · ⌘D")
  }
}

struct Discovery: View {
  @EnvironmentObject var a: Atlas
  let report: Report
  @State private var deep = false
  var body: some View {
    let entries = deep ? report.hotspots : report.root.children
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("主目录概览").font(.title.bold())
        Spacer()
        Button("选择文件夹") { a.selectFolder() }
        Button("更新概览") { a.discover() }
      }.padding(.top, 16)
      HStack(spacing: 22) {
        metric("当前可用", a.disk.map { sizeText($0.available) } ?? "未知")
        Divider()
        metric("文件分配量", sizeText(report.root.bytes))
        Divider()
        metric("已统计文件", report.root.files.formatted())
        Spacer()
        Button("跳过 \(report.skipped) 项") { a.panel = .coverage }
      }.frame(height: 58).padding(16).surface(a.theme)
      HStack {
        Picker("层级", selection: $deep) {
          Text("一级目录").tag(false)
          Text("大型子目录").tag(true)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
        Spacer()
        Button("维护开发缓存") { a.panel = .maintenance }
      }
      Text(
        deep
          ? "最多列出 32 个大目录，父子项重叠。深入扫描后可查看独占空间。"
          : "含隐藏目录。共享块可能重复计量，深入扫描后可查看独占空间。"
      )
      .font(.callout).foregroundStyle(a.theme.muted)
      ScrollView {
        LazyVStack(spacing: 0) {
          if entries.isEmpty { Text("没有可显示的内容，请检查扫描范围。").padding(30) }
          ForEach(entries) { node in
            HStack(spacing: 16) {
              Image(systemName: node.isDirectory ? "folder.fill" : "doc.fill")
                .foregroundStyle(a.theme.accent)
              VStack(alignment: .leading, spacing: 6) {
                Text(deep ? String(node.path.dropFirst(report.root.path.count + 1)) : node.name)
                  .fontWeight(.semibold).lineLimit(1).truncationMode(.middle).help(node.path)
                Text(node.context).font(.caption).foregroundStyle(a.theme.muted).lineLimit(1)
              }.frame(maxWidth: .infinity, alignment: .leading)
              VStack(alignment: .trailing, spacing: 6) {
                Text(sizeText(node.bytes)).monospacedDigit()
                ProgressView(value: Double(node.bytes), total: Double(max(1, report.root.bytes)))
                  .frame(width: 130).tint(a.theme.accent)
              }
              if node.isDirectory {
                Button("深入扫描") { a.scan(URL(fileURLWithPath: node.path)) }
              } else {
                Button("在 Finder 查看") { a.show(node) }
              }
            }.padding(.vertical, 12)
            Divider()
          }
        }
      }.id(deep)
    }
  }
  private func metric(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(label).font(.caption).foregroundStyle(a.theme.muted)
      Text(value).font(.title2.bold()).monospacedDigit()
    }
  }
}

struct ExtensionPanel: View {
  @EnvironmentObject var a: Atlas
  @State private var rows: [ExtensionUsage]?
  var body: some View {
    if let report = a.report, let node = a.active {
      VStack(alignment: .leading, spacing: 10) {
        Text(node.path).lineLimit(1).truncationMode(.middle)
        Text("按当前目录及子目录汇总，点击一行查看对应文件。").foregroundStyle(a.theme.muted)
        ScrollView {
          if let rows {
            if rows.isEmpty { Text("当前目录没有已读取的文件。") }
            LazyVStack {
              ForEach(rows) { row in
                Button {
                  a.panel = nil
                  a.browseExtension = row.id
                  a.page = .browse
                } label: {
                  HStack {
                    Text(row.label).fontWeight(.semibold).lineLimit(1)
                    Spacer()
                    Text("\(row.count) 个文件").foregroundStyle(a.theme.muted)
                    Text(sizeText(row.bytes)).monospacedDigit().frame(
                      width: 106, alignment: .trailing)
                    Image(systemName: "chevron.right")
                  }.padding(.vertical, 8).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
              }
            }
          } else {
            ProgressView()
          }
        }.frame(height: 310)
      }.task(id: report.date) {
        let job = Task.detached(priority: .userInitiated) { try node.extensionsBySize() }
        rows = try? await withTaskCancellationHandler(
          operation: { try await job.value },
          onCancel: { job.cancel() })
      }
    }
  }
}

struct InspectionList: View {
  @EnvironmentObject var a: Atlas
  let node: Node
  let isRoot: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        if !isRoot { Button("上一级") { a.trail.removeLast() } }
        Text(node.name).font(.headline).lineLimit(1).truncationMode(.middle)
        Spacer()
        Button("扩展名") { a.panel = .types }
        Button("查重") { a.panel = .compare }.disabled(a.stale)
        Button("浏览全部") { a.page = .browse }
      }
      Text(
        node.risk == .build && isRoot
          ? "扫描根目录不会加入清单。要处理此缓存，请先扫描其上一级。"
          : "按分配量列出前 30 项，仅供核对。最近 30 天的内容和受保护项目不会自动加入清单。"
      )
      .foregroundStyle(a.theme.muted).font(.callout)
      if node.children.isEmpty { Text(node.incomplete ? "请检查扫描范围和访问权限。" : "此目录为空。") }
      ForEach(node.children.prefix(30)) { n in
        HStack(spacing: 12) {
          Image(systemName: n.isDirectory ? "folder.fill" : "doc").foregroundStyle(a.theme.accent)
          Button {
            if n.isDirectory { a.open(n) } else { a.inspect(n) }
          } label: {
            VStack(alignment: .leading, spacing: 3) {
              Text(n.name).fontWeight(.semibold).lineLimit(1)
              Text(n.context + " · " + n.changed.formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(a.theme.muted).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).help(n.path)
          Text("分配 " + sizeText(n.bytes) + "　独占 " + n.privateText).monospacedDigit()
          Button("详情") { a.inspect(n) }
          Button("定位") { a.show(n) }
          if a.canDelete(n) {
            Button("移入废纸篓") { a.requestDelete(n) }
          }
        }
        Divider()
      }
    }.padding(.vertical, 12)
  }
}
