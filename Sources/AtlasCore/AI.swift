import CryptoKit
import Foundation

public enum AIConfidence: String, Codable, Sendable {
  case confirmed = "已确认"
  case inferred = "基于变化推断"
  case unknown = "未知"
}

public enum AIInsightKind: String, Codable, Sendable {
  case scope, largest, cleanup, growth, risk
}

public enum AIActionKind: String, Codable, Sendable {
  case inspect, browse, cleanup, rescan
}

public struct AIEvidence: Codable, Identifiable, Sendable {
  public let id: String
  public let relativePath: String
  public let label: String
  public let bytes: Int64
  public let detail: String

  public init(
    id: String, relativePath: String, label: String, bytes: Int64, detail: String
  ) {
    self.id = id
    self.relativePath = relativePath
    self.label = label
    self.bytes = bytes
    self.detail = detail
  }
}

public struct AIAction: Codable, Sendable {
  public let kind: AIActionKind
  public let label: String
  public let relativePath: String?

  public init(kind: AIActionKind, label: String, relativePath: String? = nil) {
    self.kind = kind
    self.label = label
    self.relativePath = relativePath
  }
}

public struct AIInsight: Codable, Identifiable, Sendable {
  public let id: String
  public let kind: AIInsightKind
  public let title: String
  public let summary: String
  public let impact: String
  public let confidence: AIConfidence
  public let evidence: [AIEvidence]
  public let action: AIAction?

  public init(
    id: String, kind: AIInsightKind, title: String, summary: String, impact: String,
    confidence: AIConfidence, evidence: [AIEvidence], action: AIAction?
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.summary = summary
    self.impact = impact
    self.confidence = confidence
    self.evidence = evidence
    self.action = action
  }
}

public struct AIContext: Codable, Sendable {
  public struct Scan: Codable, Sendable {
    public let rootName: String
    public let scopeID: String
    public let overview: Bool
    public let scannedAt: Date
    public let volumeName: String
    public let availableBytes: Int64
    public let capacityBytes: Int64
    public let allocatedBytes: Int64
    public let logicalBytes: Int64
    public let fileCount: Int
    public let skipped: Int
    public let complete: Bool
    public let omissions: [String: Int]
  }

  public struct Item: Codable, Identifiable, Sendable {
    public let id: String
    public let relativePath: String
    public let name: String
    public let kind: String
    public let bytes: Int64
    public let privateBytes: Int64?
    public let files: Int
    public let changed: Date
    public let risk: String
    public let reason: String
    public let context: String
    public let complete: Bool
  }

  public struct Category: Codable, Identifiable, Sendable {
    public let id: String
    public let count: Int
    public let bytes: Int64
  }

  public struct Planner: Codable, Sendable {
    public let requiredBytes: Int64
    public let estimatedPrivateBytes: Int64
    public let estimatedAllocatedBytes: Int64
    public let shortfallBytes: Int64
    public let strategy: String
    public let itemIDs: [String]
  }

  public struct Rule: Codable, Identifiable, Sendable {
    public let id: String
    public let label: String
    public let description: String
    public let itemIDs: [String]
  }

  public struct SnapshotFact: Codable, Sendable {
    public let currentID: UUID?
    public let previousID: UUID?
    public let currentDate: Date?
    public let previousDate: Date?
    public let currentPartial: Bool?
    public let previousPartial: Bool?
    public let compatible: Bool
  }

  public struct Change: Codable, Identifiable, Sendable {
    public let id: String
    public let relativePath: String
    public let change: Int64
    public let label: String
  }

  public let scan: Scan
  public let items: [Item]
  public let categories: [Category]
  public let rules: [Rule]
  public let planner: Planner?
  public let snapshots: SnapshotFact?
  public let changes: [Change]

  public init(
    scan: Scan, items: [Item], categories: [Category], rules: [Rule], planner: Planner?,
    snapshots: SnapshotFact?, changes: [Change]
  ) {
    self.scan = scan
    self.items = items
    self.categories = categories
    self.rules = rules
    self.planner = planner
    self.snapshots = snapshots
    self.changes = changes
  }
}

public struct LocalAIResult: Codable, Sendable {
  public let context: AIContext
  public let cards: [AIInsight]

  public init(context: AIContext, cards: [AIInsight]) {
    self.context = context
    self.cards = cards
  }
}

/// Deterministic, offline explanations built from scan facts. No file operation is performed.
public enum LocalAI {
  public static func analyze(
    report: Report, current: Snapshot? = nil, previous: Snapshot? = nil,
    goal: CapacityGoal? = nil, strategy: Strategy = .fewest, retained: Set<String> = []
  ) -> LocalAIResult {
    let planner = goal.map {
      let plan = Planner.propose(report, goal: $0.required, strategy: strategy, retained: retained)
      return AIContext.Planner(
        requiredBytes: $0.required,
        estimatedPrivateBytes: plan.reduce(0) { $0 + $1.estimate },
        estimatedAllocatedBytes: plan.reduce(0) { $0 + $1.bytes },
        shortfallBytes: max(0, $0.required - plan.reduce(0) { $0 + $1.estimate }),
        strategy: strategy.rawValue,
        itemIDs: plan.map { itemID(relativePath($0.path, root: report.root.path)) }
      )
    }
    let deltas: [Snapshot.Delta] = {
      guard let current, let previous else { return [] }
      return current.changes(since: previous, root: report.root.path).prefix(12).map { $0 }
    }()
    let snapshotFacts = makeSnapshotFacts(current: current, previous: previous)
    let context = AIContext(
      scan: makeScan(report), items: makeItems(report, planner: planner),
      categories: report.categories.map {
        AIContext.Category(id: $0.category.rawValue, count: $0.count, bytes: $0.bytes)
      }, rules: makeRules(report), planner: planner, snapshots: snapshotFacts, changes: deltas.map { delta in
        let relative = delta.currentPath.map { relativePath($0, root: report.root.path) } ?? delta.name
        return AIContext.Change(
          id: itemID(relative), relativePath: relative, change: delta.change, label: delta.label)
      })
    return LocalAIResult(context: context, cards: makeCards(report, planner: planner, deltas: deltas, previous: previous))
  }

  private static func makeScan(_ report: Report) -> AIContext.Scan {
    AIContext.Scan(
      rootName: report.root.name, scopeID: scopeID(report.scope), overview: report.overview,
      scannedAt: report.date, volumeName: report.volume.name, availableBytes: report.volume.available,
      capacityBytes: report.volume.capacity, allocatedBytes: report.root.bytes,
      logicalBytes: report.root.logical, fileCount: report.root.files, skipped: report.skipped,
      complete: !report.root.incomplete && report.skipped == 0, omissions: report.omissions)
  }

  private static func makeItems(_ report: Report, planner: AIContext.Planner?) -> [AIContext.Item] {
    let planned = Set(planner?.itemIDs ?? [])
    var nodes = [Node]()
    func append(_ list: [Node]) {
      for node in list where !nodes.contains(where: { $0.path == node.path }) { nodes.append(node) }
    }
    append(Array(report.root.children.prefix(100)))
    append(Array(report.candidates.prefix(100)))
    append(Array(report.largest.prefix(50)))
    return nodes.sorted {
      $0.bytes == $1.bytes ? $0.path < $1.path : $0.bytes > $1.bytes
    }.map { node in
      let relative = relativePath(node.path, root: report.root.path)
      return AIContext.Item(
        id: itemID(relative), relativePath: relative, name: node.name,
        kind: node.isDirectory ? "文件夹" : Category(node.name).rawValue, bytes: node.bytes,
        privateBytes: node.privateBytes, files: node.files, changed: node.changed,
        risk: node.risk.name, reason: node.evidence + (planned.contains(itemID(relative)) ? " · 已进入容量方案" : ""),
        context: node.context, complete: !node.incomplete)
    }
  }

  private static func makeRules(_ report: Report) -> [AIContext.Rule] {
    let groups = Dictionary(grouping: report.candidates) { $0.risk }
    var result = [AIContext.Rule]()
    if let items = groups[.build], !items.isEmpty {
      result.append(
        AIContext.Rule(
          id: "rebuild", label: "可重建规则",
          description: "匹配工具标记、项目结构和较长时间未修改条件。",
          itemIDs: items.map { itemID(relativePath($0.path, root: report.root.path)) }))
    }
    if let items = groups[.review], !items.isEmpty {
      result.append(
        AIContext.Rule(
          id: "review", label: "人工核对规则",
          description: "可能是唯一副本、旧归档或需要确认用途的文件。",
          itemIDs: items.map { itemID(relativePath($0.path, root: report.root.path)) }))
    }
    if report.skipped > 0 || report.root.incomplete {
      result.append(
        AIContext.Rule(
          id: "coverage", label: "扫描完整性规则",
          description: "存在跳过或未完整读取项目，相关结论需要复核。", itemIDs: []))
    }
    return result
  }

  private static func makeSnapshotFacts(
    current: Snapshot?, previous: Snapshot?
  ) -> AIContext.SnapshotFact? {
    guard current != nil || previous != nil else { return nil }
    let compatible = current != nil && previous != nil && current!.scope == previous!.scope
    return AIContext.SnapshotFact(
      currentID: current?.id, previousID: previous?.id, currentDate: current?.date,
      previousDate: previous?.date, currentPartial: current?.partial,
      previousPartial: previous?.partial, compatible: compatible)
  }

  private static func makeCards(
    _ report: Report, planner: AIContext.Planner?, deltas: [Snapshot.Delta], previous: Snapshot?
  ) -> [AIInsight] {
    var cards = [AIInsight]()
    let scopeEvidence = AIEvidence(
      id: "scope", relativePath: "", label: report.root.name, bytes: report.root.bytes,
      detail: "扫描 " + String(report.root.files) + " 个文件，跳过 " + String(report.skipped) + " 项")
    cards.append(
      AIInsight(
        id: "scope", kind: .scope, title: "扫描范围", summary: report.overview
          ? "这是快速概览，只统计一级目录和大型子目录。"
          : "当前扫描包含 " + String(report.root.files) + " 个文件，占用 " + sizeText(report.root.bytes) + "。",
        impact: report.skipped == 0 ? "扫描完整，当前数字可用于解释和规划。" : "有 " + String(report.skipped) + " 项未读取，相关结论需要复核。",
        confidence: report.skipped == 0 ? .confirmed : .unknown, evidence: [scopeEvidence],
        action: report.overview ? AIAction(kind: .rescan, label: "深入扫描后解释") : nil))

    let largest = Array(report.root.children.prefix(3))
    if !largest.isEmpty {
      let largestEvidence = largest.map { evidence(for: $0, root: report.root.path) }
      cards.append(
        AIInsight(
          id: "largest", kind: .largest, title: "占用最多的项目",
          summary: largest.map { $0.name + " " + sizeText($0.bytes) }.joined(separator: "、"),
          impact: "这些项目合计占当前扫描目录的主要空间，适合先查看用途。",
          confidence: .confirmed, evidence: largestEvidence,
          action: AIAction(kind: .browse, label: "浏览文件", relativePath: "")))
    }

    if !report.candidates.isEmpty {
      let planText: String
      let impact: String
      if let planner {
        planText = "规划器选出 " + String(planner.itemIDs.count) + " 项，已知独占量 " + sizeText(planner.estimatedPrivateBytes) + "。"
        impact = planner.shortfallBytes > 0
          ? "距离目标还差约 " + sizeText(planner.shortfallBytes) + "，未知独占量未计入。"
          : "已知独占量达到目标，实际空间仍需移入废纸篓后复测。"
      } else {
        planText = "发现 " + String(report.candidates.count) + " 项候选，其中 " + String(report.rebuild.count) + " 项符合可重建规则。"
        impact = "候选不会自动执行，仍需逐项确认用途和重新获取成本。"
      }
      cards.append(
        AIInsight(
          id: "cleanup", kind: .cleanup, title: "可核对的清理候选", summary: planText,
          impact: impact, confidence: .confirmed,
          evidence: report.candidates.prefix(5).map { evidence(for: $0, root: report.root.path) },
          action: AIAction(kind: .cleanup, label: "打开清理建议")))
    }

    let reviews = report.candidates.filter { $0.risk == .review }
    if !reviews.isEmpty || report.skipped > 0 {
      let details = reviews.isEmpty ? "" : "其中 " + String(reviews.count) + " 项可能是唯一副本或旧归档。"
      cards.append(
        AIInsight(
          id: "risk", kind: .risk, title: "需要人工核对的风险", summary: details.isEmpty
            ? "扫描有跳过项目，无法确认所有内容。" : details,
          impact: "建议先预览、定位并确认备份，再决定是否移入废纸篓。",
          confidence: report.skipped == 0 ? .confirmed : .unknown,
          evidence: reviews.prefix(5).map { evidence(for: $0, root: report.root.path) },
          action: reviews.first.map { AIAction(kind: .inspect, label: "查看第一项", relativePath: relativePath($0.path, root: report.root.path)) }))
    }

    if !deltas.isEmpty {
      let changes = deltas.prefix(5).map { delta -> AIEvidence in
        let relative = delta.currentPath.map { relativePath($0, root: report.root.path) } ?? delta.name
        return AIEvidence(
          id: itemID(relative), relativePath: relative, label: delta.label,
          bytes: delta.change, detail: delta.change >= 0 ? "增加 " + sizeText(delta.change) : "减少 " + sizeText(abs(delta.change)))
      }
      cards.append(
        AIInsight(
          id: "growth", kind: .growth, title: "最近的空间变化",
          summary: previous?.partial == true ? "最近快照不完整，只列出已确认的部分变化。" : "已找到 " + String(deltas.count) + " 项可比较变化。",
          impact: "变化项来自同一范围的快照比较，父子项目不要重复相加。",
          confidence: previous?.partial == true ? .unknown : .confirmed, evidence: changes,
          action: AIAction(kind: .browse, label: "浏览变化项目", relativePath: changes.first?.relativePath)))
    }
    return cards
  }

  private static func evidence(for node: Node, root: String) -> AIEvidence {
    let relative = relativePath(node.path, root: root)
    return AIEvidence(
      id: itemID(relative), relativePath: relative, label: node.name, bytes: node.bytes,
      detail: node.evidence + " · " + node.risk.name)
  }

  private static func relativePath(_ path: String, root: String) -> String {
    if path == root { return "" }
    return String(path.dropFirst(root == "/" ? 1 : root.count + 1))
  }

  private static func itemID(_ relativePath: String) -> String {
    scopeID("item|" + relativePath)
  }

  private static func scopeID(_ value: String) -> String {
    Data(SHA256.hash(data: Data(value.utf8))).map { String(format: "%02x", $0) }.joined()
  }
}
