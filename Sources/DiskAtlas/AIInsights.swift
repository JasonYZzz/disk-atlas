import AtlasCore
import SwiftUI

struct AIInsightsPanel: View {
  @EnvironmentObject var a: Atlas
  @State private var result: LocalAIResult?
  @State private var loading = false
  @State private var error = ""

  private var requestKey: RequestKey {
    RequestKey(
      date: a.report?.date ?? .distantPast, current: a.snapshots.first?.id,
      previous: a.snapshots.dropFirst().first?.id, required: a.capacity?.required,
      strategy: a.strategy.rawValue, retained: a.retained.sorted().joined(separator: "|"))
  }

  var body: some View {
    if let report = a.report, !report.overview {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Label("本地离线解释", systemImage: "lock.shield")
            .foregroundStyle(a.theme.accent).font(.callout.bold())
          Spacer()
          Text(report.date.formatted(date: .abbreviated, time: .shortened))
            .foregroundStyle(a.theme.muted).font(.caption)
        }
        Text("依据当前扫描、保护规则、容量规划器和可用的本机快照生成。不会上传路径或文件内容，也不会直接执行删除。")
          .font(.callout).foregroundStyle(a.theme.muted)
        if loading {
          VStack(spacing: 12) {
            ProgressView()
            Text("正在整理扫描事实…").foregroundStyle(a.theme.muted)
          }.frame(maxWidth: .infinity, minHeight: 180)
        } else if let result {
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
              ForEach(result.cards) { card in
                AIInsightCardView(card: card)
              }
            }
          }
        } else if !error.isEmpty {
          Text(error).foregroundStyle(.orange).padding(.vertical, 24)
        } else {
          Text("暂无可解释的事实。请重新扫描后再试。")
            .foregroundStyle(a.theme.muted).padding(.vertical, 24)
        }
      }
      .task(id: requestKey) { await load(report: report) }
    } else {
      VStack(alignment: .leading, spacing: 12) {
        Text("AI 解释需要完整深度扫描")
          .font(.headline)
        Text("快速概览只统计一级目录和大型子目录。深入扫描后，应用才能把规则、规划器和快照变化连接到具体项目。")
          .foregroundStyle(a.theme.muted)
      }.padding(.vertical, 24)
    }
  }

  private func load(report: Report) async {
    loading = true
    error = ""
    let current = a.snapshots.first
    let previous = a.snapshots.dropFirst().first
    let goal = a.capacity
    let strategy = a.strategy
    let retained = a.retained
    let value = await Task.detached(priority: .userInitiated) {
      LocalAI.analyze(
        report: report, current: current, previous: previous, goal: goal, strategy: strategy,
        retained: retained)
    }.value
    if !Task.isCancelled {
      result = value
      loading = false
    }
  }

  private struct RequestKey: Equatable {
    let date: Date
    let current: UUID?
    let previous: UUID?
    let required: Int64?
    let strategy: String
    let retained: String
  }
}

private struct AIInsightCardView: View {
  @EnvironmentObject var a: Atlas
  let card: AIInsight

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(alignment: .firstTextBaseline) {
        Label(card.title, systemImage: symbol)
          .font(.headline)
        Spacer()
        Text(card.confidence.rawValue)
          .font(.caption).foregroundStyle(a.theme.muted)
      }
      Text(card.summary).font(.callout)
      Text(card.impact).font(.caption).foregroundStyle(a.theme.muted)
      if !card.evidence.isEmpty {
        VStack(alignment: .leading, spacing: 5) {
          Text("证据").font(.caption.bold()).foregroundStyle(a.theme.muted)
          ForEach(card.evidence.prefix(5)) { evidence in
            Button { inspect(evidence) } label: {
              HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                  .foregroundStyle(a.theme.accent)
                Text(evidence.relativePath.isEmpty ? "扫描根目录" : evidence.relativePath)
                  .lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(sizeText(abs(evidence.bytes))).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption)
              }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(evidence.detail)
          }
        }.padding(10).background(a.theme.ink.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
      }
      if let action = card.action {
        Button(action.label) { perform(action) }
          .buttonStyle(AtlasButton(theme: a.theme, primary: true))
      }
    }
    .padding(14).surface(a.theme)
  }

  private var symbol: String {
    switch card.kind {
    case .scope: return "scope"
    case .largest: return "chart.bar.xaxis"
    case .cleanup: return "checklist"
    case .growth: return "chart.xyaxis.line"
    case .risk: return "exclamationmark.shield"
    }
  }

  private func inspect(_ evidence: AIEvidence) {
    guard let node = node(for: evidence.relativePath) else { return }
    a.panel = nil
    a.inspect(node)
  }

  private func perform(_ action: AIAction) {
    switch action.kind {
    case .cleanup:
      a.panel = .review
    case .rescan:
      guard let report = a.report else { return }
      a.panel = nil
      a.scan(URL(fileURLWithPath: report.root.path), after: .overview)
    case .browse:
      a.panel = nil
      a.page = .browse
    case .inspect:
      if let relative = action.relativePath, let node = node(for: relative) {
        a.panel = nil
        a.inspect(node)
      }
    }
  }

  private func node(for relativePath: String) -> Node? {
    guard let report = a.report else { return nil }
    let path = relativePath.isEmpty
      ? report.root.path
      : report.root.path == "/" ? "/" + relativePath : report.root.path + "/" + relativePath
    return report.root.find(path)
  }
}
