import AtlasCore
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct PreviewButton: View {
  let node: Node
  var shortcut = false
  @State private var url: URL?
  @State private var error: String?
  var body: some View {
    Button {
      preview()
    } label: {
      Image(systemName: "eye").frame(width: 20, height: 20)
    }.buttonStyle(.plain).help("快速查看（空格）").accessibilityLabel("预览 " + node.name)
      .focusable()
      .onKeyPress(.space) {
        preview()
        return .handled
      }
      .background {
        if shortcut { Button("预览") { preview() }.keyboardShortcut(.space, modifiers: []).hidden() }
      }
      .quickLookPreview($url)
      .alert("无法预览", isPresented: Binding(get: { error != nil }, set: { _ in error = nil })) {
        Button("好") {}
      } message: {
        Text(error ?? "")
      }
  }
  private func preview() {
    do {
      guard !node.isDirectory else { throw AtlasError.invalid("请在 Finder 中查看文件夹") }
      try node.validateContent()
      let file = URL(fileURLWithPath: node.path)
      guard FileManager.default.isReadableFile(atPath: node.path),
        let type = try file.resourceValues(forKeys: [.contentTypeKey]).contentType,
        [
          UTType.text, .image, .pdf, .movie, .audio, .rtf, .html, .presentation, .spreadsheet,
          .archive,
        ]
        .contains(where: { type.conforms(to: $0) })
      else {
        throw AtlasError.invalid("没有读取权限或格式不支持，请在 Finder 中核对。")
      }
      url = file
    } catch { self.error = error.localizedDescription }
  }
}

struct ComparePanel: View {
  @EnvironmentObject private var a: Atlas
  @State private var task: Task<Void, Never>?
  @State private var images = false
  @State private var error = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Picker("模式", selection: $images) {
        Text("完全相同").tag(false)
        Text("相似图片 · 实验").tag(true)
      }.pickerStyle(.segmented).disabled(task != nil)
      Text(a.report?.root.path ?? "").lineLimit(1).truncationMode(.middle)
      Text(
        images
          ? "将读取本地图片并比较缩略图，单张上限 32 MiB，最多 4096 个特征组。结果仅供查看，可能误判。"
          : "只读取大小相同的本地非空文件，校验 SHA-256 后逐字节比较。跳过重复硬链接。结果不会自动加入清单。"
      )
      .foregroundStyle(a.theme.muted).fixedSize(horizontal: false, vertical: true)
      HStack {
        if task != nil {
          ProgressView().controlSize(.small)
          Button("取消") { task?.cancel() }
        } else {
          Button("允许读取并比较") { start() }.buttonStyle(AtlasButton(theme: a.theme, primary: true))
        }
        Text(error).foregroundStyle(.orange)
      }
      if let result = images ? a.similar : a.duplicates {
        Text("\(result.groups.count) 组 · 另跳过 \(result.skipped) 项。共享块可能影响实际回收量。")
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(result.groups.indices, id: \.self) { i in
              let group = result.groups[i]
              Text("第 \(i+1) 组 · \(group.count) 份").font(.headline)
              ForEach(group) { node in
                HStack {
                  Text(node.path).lineLimit(1).truncationMode(.middle).help(node.path)
                  Spacer()
                  Text(sizeText(node.logical)).monospacedDigit()
                  PreviewButton(node: node)
                  Button("定位") { a.show(node) }
                  if !images
                    && a.report?.candidates.contains(where: { $0.path == node.path }) == true
                  {
                    let picked = a.selected.contains(node.path)
                    Button(picked ? "移出" : "加入清单") { a.toggle(node) }
                      .disabled(
                        a.stale || node.overlaps(a.retained)
                          || (!picked
                            && group.allSatisfy {
                              $0.path == node.path || $0.overlaps(a.selected)
                            })
                      )
                  }
                }
              }
              Divider()
            }
          }
        }.frame(height: 252)
      }
    }.onDisappear { task?.cancel() }
  }
  private func start() {
    guard let root = a.report?.root else { return }
    error = ""
    let mode = images
    let work = Task.detached(priority: .utility) { try Comparison.find(in: root, images: mode) }
    task = Task {
      defer { task = nil }
      do {
        let result = try await withTaskCancellationHandler(
          operation: { try await work.value },
          onCancel: { work.cancel() })
        try Task.checkCancellation()
        if mode { a.similar = result } else { a.duplicates = result }
      } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
  }
}

struct ExportPanel: View {
  @EnvironmentObject private var a: Atlas
  @State private var failure = ""
  var body: some View {
    if let report = a.report,
      let data = try? report.summary(goal: a.capacity, strategy: a.strategy, retained: a.retained)
    {
      Text("仅导出统计与匿名建议，不包含路径、文件名或清单。容量与扫描时间仍可能透露使用情况。")
      ScrollView {
        Text(String(decoding: data, as: UTF8.self)).font(.system(.caption, design: .monospaced))
          .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: 300)
      Button("保存 JSON…") {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DiskAtlas.json"
        if panel.runModal() == .OK, let url = panel.url {
          do { try data.write(to: url, options: .atomic) } catch {
            failure = error.localizedDescription
          }
        }
      }
      if !failure.isEmpty { Text(failure) }
    }
  }
}

struct Validity: View {
  @EnvironmentObject private var a: Atlas
  let report: Report
  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let remaining = Int(ceil(report.date.addingTimeInterval(900).timeIntervalSince(context.date)))
      if remaining <= 0 || a.stale {
        Button("清单已失效 · 重新扫描并重新选择") {
          a.scan(URL(fileURLWithPath: report.root.path), after: .clean)
        }
      } else {
        Text(String(format: "清单有效期 %02d:%02d", remaining / 60, remaining % 60))
          .monospacedDigit().foregroundStyle(a.theme.muted)
      }
    }.fixedSize()
  }
}

struct BatchHeader: View {
  @EnvironmentObject private var a: Atlas
  let items: [Receipt]
  var body: some View {
    if let first = items.first {
      let moved = items.filter { $0.state == .moved }.count
      let failed = items.filter { $0.state == .failed }.count
      let restored = items.filter { $0.state == .restored }.count
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Text(first.date.formatted()).font(.headline)
          Text(
            "可尝试恢复 \(moved) · 失败 \(failed) · 已恢复 \(restored) · 待核实 \(items.count-moved-failed-restored)"
          )
          Spacer()
          if let batch = first.batch {
            Button("复测可用量") {
              do {
                try a.history?.remeasure(batch)
                a.loadReceipts()
              } catch { a.warning = error.localizedDescription }
            }
          }
        }
        if let m = first.measurement {
          Text(
            "\(m.volume ?? "未知卷") · 操作前 \(m.before.map(sizeText) ?? "未知") · \(m.checked?.formatted() ?? "尚未复测")"
          )
          if let after = m.after, let before = m.before {
            Text(
              "可用 \(sizeText(after)) · 净变化 \(after >= before ? "+" : "−")\(sizeText(abs(after-before)))"
                + (m.target.map { " · 距目标还差 " + sizeText(max(0, $0 - after)) } ?? ""))
          } else {
            Text("复测结果未知，目录或卷可能不可用。")
          }
        }
      }.padding(14).surface(a.theme).padding(.top, 10)
    }
  }
}
