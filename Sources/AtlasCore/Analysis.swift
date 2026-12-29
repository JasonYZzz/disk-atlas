import Foundation

public enum Strategy: String, CaseIterable, Sendable {
  case fewest = "最少项目"
  case closest = "较小超额"
  case local = "避开下载缓存"
}

public struct CapacityGoal: Sendable {
  public let target: Int64
  public let required: Int64
  public init?(gb: String, final: Bool, available: Int64) {
    guard let n = Double(gb), n >= 1e-9, n < 1e8 else { return nil }
    let bytes = Int64(n * 1e9)
    target = final ? bytes : bytes + available
    required = max(0, target - available)
  }
}

extension Node {
  public var isDownload: Bool { name == "_cacache" || name == "downloads" }
  public var evidence: String {
    guard risk == .build else { return reason }
    switch name {
    case ".next": return "Next.js · package.json、BUILD_ID 与 server。下次启动前可能需要重新构建。"
    case ".build": return "SwiftPM · Package.swift 与 workspace-state.json。可能需要重新下载依赖并编译。"
    case "_cacache": return "npm · index-v5 与 content-v2。离线安装可能失败。"
    case "downloads": return "Homebrew · 下载缓存。再次安装可能需要联网。"
    default: return "Xcode DerivedData · info.plist 与 Build。下次构建可能需要重新编译和索引。"
    }
  }
  public var owner: String {
    risk == .build && !isDownload && name != ".build" && name != ".next"
      ? name : (path as NSString).deletingLastPathComponent
  }
  public func overlaps(_ paths: Set<String>) -> Bool {
    paths.contains {
      $0 == "/" || path == "/" || $0 == path || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/")
    }
  }
  public func visit(_ body: (Node) throws -> Void) rethrows {
    for child in children {
      try body(child)
      if child.isDirectory { try child.visit(body) }
    }
  }
}

public struct SearchFilter: Codable, Equatable, Sendable {
  public var text = ""
  public var kind: Category?
  public var risk: Risk?
  public var minMB = ""
  public var days = 0
  public var fileExtension: String?
  public init() {}
  public func results(_ report: Report, now: Date = Date(), within directory: Node? = nil) throws
    -> [Node]
  {
    guard let min = Double(minMB.isEmpty ? "0" : minMB), min >= 0, min < 1e11 else {
      throw AtlasError.invalid("最小容量需要填写有效的非负数")
    }
    let before = now.addingTimeInterval(-Double(days) * 86400)
    var matches = [Node]()
    try (directory ?? report.root).visit { n in
      try Task.checkCancellation()
      guard !n.isDirectory, Double(n.bytes) >= min * 1e6,
        days == 0 || n.changed < before, risk == nil || n.risk == risk,
        text.isEmpty || n.path.localizedCaseInsensitiveContains(text),
        fileExtension == nil || (n.name as NSString).pathExtension.lowercased() == fileExtension,
        kind == nil || Category(n.name) == kind
      else { return }
      matches.append(n)
    }
    return matches.sorted { $0.bytes > $1.bytes }
  }
}

extension Report {
  public func summary(
    goal: CapacityGoal?, paths: Bool = false, strategy: Strategy = .fewest,
    retained: Set<String> = []
  ) throws -> Data {
    func rows(_ list: [Node]) -> [[String: Any]] {
      list.enumerated().map { i, node in
        [
          "privateBytes": node.privateBytes as Any? ?? NSNull(),
          "name": paths ? node.path : "item-\(i+1)", "allocatedBytes": node.bytes,
          "logicalBytes": node.logical, "files": node.files, "partial": node.incomplete,
          "policy": node.risk.name, "reason": node.evidence,
        ]
      }
    }
    let required = goal?.required ?? 0
    let plan = Planner.propose(self, goal: required, strategy: strategy, retained: retained)
    let planned = plan.reduce(Int64(0)) { $0 + $1.estimate }
    let data: [String: Any] = [
      "privateBytes": root.privateBytes as Any? ?? NSNull(), "overview": overview,
      "plannedAllocatedBytes": plan.reduce(Int64(0)) { $0 + $1.bytes },
      "omissions": omissions, "hotspots": rows(hotspots),
      "categories": categories.map {
        ["category": $0.category.rawValue, "files": $0.count, "bytes": $0.bytes] as [String: Any]
      }, "allocatedBytes": root.bytes, "logicalBytes": root.logical,
      "files": root.files, "skipped": skipped, "partial": root.incomplete,
      "excludedCount": exclusions.count, "scannedAt": ISO8601DateFormatter().string(from: date),
      "volumeFreeBytes": volume.available, "requiredBytes": required, "strategy": strategy.rawValue,
      "largestChildren": rows(Array(root.children.prefix(20))),
      "rebuildableCount": rebuild.count, "reviewCount": candidates.count - rebuild.count,
      "plan": rows(plan), "plannedBytes": planned, "shortfallBytes": max(0, required - planned),
    ]
    return try JSONSerialization.data(
      withJSONObject: data, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
  }
}
