import Darwin
import Foundation

public enum Planner {
  public static func propose(_ report: Report, goal: Int64) -> [Node] {
    guard goal > 0 else { return [] }
    let options = report.rebuild
    var total: Int64 = 0
    var k = 0
    for item in options where total < goal {
      total += item.bytes
      k += 1
    }
    if total < goal || total == goal { return Array(options.prefix(k)) }
    // A descending prefix gives the minimum count. Improve overshoot with a bounded search.
    var best = Array(options.prefix(k))
    var budget = 20000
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
        if budget <= 0 || total == goal || sum + options[j].bytes * Int64(need) < goal { break }
        search(j + 1, chosen + [options[j]], sum + options[j].bytes)
      }
    }
    search(0, [], 0)
    return best
  }
}

public struct Receipt: Codable, Identifiable, Sendable {
  public enum State: String, Codable, Sendable { case pending, moved, failed, restored, restoring }
  public let id: UUID
  public let date: Date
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
  let rootID: Identity
  let expiry: Date
  let items: [Node]
  public init(report: Report, selected: Set<String>) throws {
    items = report.candidates.filter { selected.contains($0.path) }
    guard !items.isEmpty && items.count == selected.count else {
      throw AtlasError.invalid("包含未授权或受保护的项目")
    }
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
    for item in items {
      try Task.checkCancellation()
      let url = URL(fileURLWithPath: item.path)
      let parent = url.deletingLastPathComponent().path
      let parentID = try? validateFolder(parent)
      var record = Receipt(
        id: UUID(), date: Date(), original: item.path, bytes: item.bytes, identity: item.identity,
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
