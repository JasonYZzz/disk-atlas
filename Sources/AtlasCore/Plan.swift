import Darwin
import Foundation

public enum Planner {
  public static func propose(
    _ report: Report, goal: Int64, strategy: Strategy = .fewest, retained: Set<String> = []
  ) -> [Node] {
    guard goal > 0 else { return [] }
    let options = report.rebuild.filter {
      $0.estimate > 0 && !$0.overlaps(retained) && (strategy != .local || !$0.isDownload)
    }.sorted { $0.estimate > $1.estimate }
    var total: Int64 = 0
    var k = 0
    for item in options where total < goal {
      total += item.estimate
      k += 1
    }
    if total < goal || total == goal { return Array(options.prefix(k)) }
    // A descending prefix gives the minimum count. Improve overshoot with a bounded search.
    var best = Array(options.prefix(k))
    var budget = 20000
    if strategy == .closest {
      // Bounded subset search, seeded with the ordinary plan so overshoot never increases.
      var partial: [Int64: [Int]] = [0: []]
      for (i, item) in options.prefix(128).enumerated() {
        for (sum, indices) in partial {
          let next = sum + item.estimate
          if next >= goal {
            if next < total {
              best = (indices + [i]).map { options[$0] }
              total = next
              if next == goal { return best }
            }
          } else if partial.count < 1500 && partial[next] == nil {
            partial[next] = indices + [i]
          }
        }
      }
      return best
    }
    guard k <= 32 else { return best }
    func search(_ next: Int, _ chosen: [Node], _ sum: Int64) {
      budget -= 1
      let need = k - chosen.count
      if need == 0 {
        if sum >= goal && sum < total {
          best = chosen
          total = sum
        }
        return
      }
      if budget <= 0 || total == goal || sum >= total || next + need > options.count { return }
      for j in next...(options.count - need) {
        if budget <= 0 || total == goal || sum + options[j].estimate * Int64(need) < goal { break }
        search(j + 1, chosen + [options[j]], sum + options[j].estimate)
      }
    }
    search(0, [], 0)
    return best
  }
}

public struct Receipt: Codable, Identifiable, Sendable {
  public enum State: String, Codable, Sendable {
    case pending, moved, failed, restored, restoring, shared, maintained, archived
  }
  public let id: UUID
  public let date: Date
  public var batch: UUID?
  public var measurement: Measurement?
  public let original: String
  public let bytes: Int64
  let identity: Identity
  let parent: Identity
  public internal(set) var trash: String?
  public internal(set) var state: State
  public internal(set) var message: String
}

public struct TrashPlan: Sendable {
  let root: String
  let target: Int64?
  let survivors: [String: [[Node]]]
  let rootID: Identity
  let expiry: Date
  let items: [Node]
  public init(
    report: Report, selected: Set<String>, target: Int64? = nil, retained: Set<String> = [],
    duplicates: [[Node]] = []
  ) throws {
    let requested = report.candidates.filter { selected.contains($0.path) }
    guard !requested.isEmpty && requested.count == selected.count else {
      throw AtlasError.invalid("包含未授权或受保护的项目")
    }
    try self.init(
      report: report, items: requested, target: target, retained: retained, duplicates: duplicates)
  }

  /// Creates a trash plan for a manually selected item from the current scan.
  /// Manual deletion accepts ordinary files and folders in addition to cleanup candidates,
  /// while retaining the scanner's protection checks for links, shared files, and sensitive data.
  public init(
    report: Report, items requested: [Node], target: Int64? = nil, retained: Set<String> = [],
    duplicates: [[Node]] = []
  ) throws {
    self.target = target
    let unique = Dictionary(requested.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
    items = Array(unique.values).sorted { $0.path < $1.path }
    guard !items.isEmpty else {
      throw AtlasError.invalid("请选择要移入废纸篓的项目")
    }
    guard !report.overview else {
      throw AtlasError.invalid("快速概览只支持查看，请先深入扫描后再删除")
    }
    guard items.allSatisfy({ item in
      item.path != report.root.path
        && item.path.hasPrefix(report.root.path == "/" ? "/" : report.root.path + "/")
        && report.root.find(item.path)?.identity == item.identity
    }) else {
      throw AtlasError.invalid("只能删除当前扫描范围内的文件或文件夹，不能删除扫描根目录")
    }
    guard items.count == requested.count else {
      throw AtlasError.invalid("清单包含重复项目")
    }
    let selected = Set(items.map { $0.path })
    for (index, item) in items.enumerated() {
      guard !item.incomplete, !item.unsafeDescendant, !Rules.protectedPath(item.path) else {
        throw AtlasError.invalid("项目包含受保护、共享或未完整读取的内容，无法安全移入废纸篓")
      }
      if index + 1 < items.count {
        for other in items[(index + 1)..<items.count] where item.overlaps([other.path]) {
          throw AtlasError.invalid("请只选择父目录或其中的项目，不能同时选择重叠项目")
        }
      }
    }
    guard !items.contains(where: { $0.overlaps(retained) }) else {
      throw AtlasError.invalid("清单包含已保留的项目")
    }
    var keep = [String: [[Node]]]()
    for group in duplicates where group.contains(where: { $0.overlaps(selected) }) {
      guard group.contains(where: { !$0.overlaps(selected) && (try? $0.validateContent()) != nil })
      else {
        throw AtlasError.invalid("请至少保留一份未变化的副本，或重新查重")
      }
      let remaining = group.filter { !$0.overlaps(selected) }
      for item in items where group.contains(where: { $0.overlaps([item.path]) }) {
        keep[item.path, default: []].append(remaining)
      }
    }
    survivors = keep
    root = report.root.path
    rootID = report.root.identity
    expiry = report.date.addingTimeInterval(900)
  }
  public func execute(history: History) throws -> [Receipt] {
    try execute(
      history: history,
      move: { url in
        var destination: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &destination)
        return destination as URL?
      })
  }
  func execute(history: History, move: (URL) throws -> URL?) throws -> [Receipt] {
    guard Date() < expiry else { throw AtlasError.invalid("清单已超过 15 分钟，请重新扫描") }
    var result = [Receipt]()
    let batch = UUID()
    let measurement = Measurement(root: root, identity: rootID, target: target)
    for item in items {
      try Task.checkCancellation()
      let url = URL(fileURLWithPath: item.path)
      let parent = url.deletingLastPathComponent().path
      let parentID = try? validateFolder(parent)
      var record = Receipt(
        id: UUID(), date: Date(), batch: batch, measurement: measurement, original: item.path,
        bytes: item.bytes, identity: item.identity,
        parent: parentID ?? rootID, state: .pending, message: "操作中断时请在 Finder 核查")
      try history.save(record)
      var didMove = false
      do {
        guard let parentID, try validateFolder(root) == rootID, Date() < expiry else {
          throw AtlasError.invalid("扫描范围已变化或清单已过期")
        }
        let st = try fileStat(item.path)
        guard Identity(st) == item.identity, st.st_flags & UInt32(SF_DATALESS) == 0,
          st.st_mode & S_IFMT == (item.isDirectory ? S_IFDIR : S_IFREG)
        else { throw AtlasError.invalid("文件已替换") }
        let fresh = try Walker(device: st.st_dev, exclusions: [], progress: { _ in }).walk(
          path: item.path, info: st, parent: -1, name: item.path, depth: 0,
          restricted: Rules.protectedPath(item.path))
        guard Date() < expiry, fresh.fingerprint == item.fingerprint, fresh.risk == item.risk,
          try validateFolder(parent) == parentID, try Identity(fileStat(item.path)) == item.identity
        else { throw AtlasError.invalid("文件或目录已变更，请重新扫描") }
        for group in survivors[item.path] ?? [] {
          guard group.contains(where: { (try? $0.validateContent()) != nil }) else {
            throw AtlasError.invalid("保留副本已变化，请重新查重")
          }
        }
        let destination = try move(url)
        didMove = true
        guard let target = destination, try Identity(fileStat(target.path)) == item.identity else {
          throw AtlasError.invalid("请在 Finder 中核实废纸篓位置")
        }
        record.trash = target.path
        record.state = .moved
        record.message = "已移入废纸篓，仍占用磁盘空间"
      } catch {
        record.state = didMove ? .pending : .failed
        record.message = error.localizedDescription
      }
      try history.save(record)
      result.append(record)
    }
    let measured = measurement.refreshed()
    for i in result.indices {
      result[i].measurement = measured
      try history.save(result[i])
    }
    return result
  }
  public static func restore(_ id: UUID, history: History) throws {
    guard var record = try history.receipts().first(where: { $0.id == id }), record.state == .moved,
      let source = record.trash
    else { throw AtlasError.invalid("没有可恢复的记录") }
    let parent = (record.original as NSString).deletingLastPathComponent
    guard try validateFolder(parent) == record.parent,
      try validateFolder((source as NSString).deletingLastPathComponent).device
        == record.identity.device, try Identity(fileStat(source)) == record.identity
    else { throw AtlasError.invalid("原目录或废纸篓项目已变更") }
    record.state = .restoring
    record.message = "恢复中断，请核对原位置和废纸篓"
    try history.save(record)
    guard renamex_np(source, record.original, UInt32(RENAME_EXCL)) == 0 else {
      let reason = errno == EEXIST ? "原位置有同名项目，已保留双方文件" : String(cString: strerror(errno))
      record.state = .moved
      record.message = reason
      try history.save(record)
      throw AtlasError.invalid(reason)
    }
    record.state = .restored
    record.message = "已恢复到原位置"
    try history.save(record)
  }
}
private func validateFolder(_ path: String) throws -> Identity {
  let fd = open(path, O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC | O_RDONLY)
  guard fd >= 0 else { throw AtlasError.invalid("目录包含链接、已移动或不可访问") }
  defer { close(fd) }
  var s = stat()
  guard fstat(fd, &s) == 0 else { throw AtlasError.invalid("无法核对目录") }
  return Identity(s)
}

public struct Measurement: Codable, Sendable {
  let root: String
  let identity: Identity
  public let target: Int64?
  public let before: Int64?
  public let started: Date
  public var after: Int64?
  public var checked: Date?
  public let volume: String?
  init(root: String, identity: Identity, target: Int64?) {
    self.root = root
    self.identity = identity
    self.target = target
    started = Date()
    let first = Self.read(root, identity)
    volume = first?.name
    before = first?.available
  }
  private static func read(_ path: String, _ id: Identity) -> Volume? {
    guard (try? validateFolder(path)) == id else { return nil }
    return try? Volume(URL(fileURLWithPath: path))
  }
  func refreshed() -> Self {
    var copy = self
    copy.after = Self.read(root, identity)?.available
    copy.checked = Date()
    return copy
  }
}
