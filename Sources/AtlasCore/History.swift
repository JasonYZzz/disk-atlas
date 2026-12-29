import CryptoKit
import Foundation
import SQLite3

public struct Snapshot: Codable, Identifiable, Sendable {
  public struct Entry: Codable, Sendable {
    public let name: String
    let key: Identity
    let partial: Bool
    public let size: Int64
  }
  public let id: UUID
  public let date: Date
  public let total: Int64
  public let entries: [Entry]
  public let partial: Bool
  let scope: String
  public let deep: Bool?
  public init(_ report: Report, deep: Bool = false) {
    id = UUID()
    date = report.date
    total = report.root.bytes
    self.deep = deep
    scope = Self.key(report, deep: deep)
    let limit = deep ? 15000 : 5000
    var items = [Entry]()
    var seen = Set<Identity>()
    var incomplete = report.root.incomplete
    func add(_ n: Node) {
      guard items.count < limit, seen.insert(n.identity).inserted else {
        incomplete = true
        return
      }
      let relative = n.path.dropFirst(report.root.path == "/" ? 1 : report.root.path.count + 1)
      items.append(
        Entry(name: String(relative), key: n.identity, partial: n.incomplete, size: n.bytes))
    }
    for n in report.root.children.prefix(limit) { add(n) }
    if report.root.children.count > limit { incomplete = true }
    if deep {
      // Include rebuildable caches before filling the remaining budget with large subtrees.
      for n in report.rebuild where !seen.contains(n.identity) { add(n) }
      func descend(_ parent: Node) {
        for n in parent.children {
          if items.count >= limit {
            incomplete = true
            break
          }
          if !seen.contains(n.identity) { add(n) } else if n.risk != .build { incomplete = true }
          if n.isDirectory { descend(n) }
        }
      }
      for n in report.root.children.prefix(limit) where n.isDirectory { descend(n) }
    }
    partial = incomplete
    entries = items
  }
  static func key(_ report: Report, deep: Bool = false) -> String {
    (deep ? "deep-" : "") + Data(SHA256.hash(data: Data(report.scope.utf8))).base64EncodedString()
  }
  public struct Delta: Identifiable {
    public let id = UUID()
    public let name: String
    public let change: Int64
    public let label: String
    public var currentPath: String?
  }
  public func changes(since old: Snapshot, root: String? = nil) -> [Delta] {
    guard old.scope == scope else { return [] }
    var result = [Delta]()
    var prior = Dictionary(
      old.entries.map { ($0.key, $0) }, uniquingKeysWith: { a, b in a.size >= b.size ? a : b })
    for e in entries {
      let path = root.map { ($0 as NSString).appendingPathComponent(e.name) }
      if let before = prior.removeValue(forKey: e.key) {
        guard !e.partial && !before.partial else { continue }
        if before.size != e.size || before.name != e.name {
          result.append(
            Delta(
              name: e.name, change: e.size - before.size,
              label: e.name == before.name ? "大小变化" : "原名 " + before.name))
        }
      } else if !partial && !old.partial && !e.partial {
        result.append(Delta(name: e.name, change: e.size, label: "首次发现", currentPath: path))
      }
    }
    if !partial && !old.partial {
      result += prior.values.filter { !$0.partial }.map {
        Delta(name: $0.name, change: -$0.size, label: "本次未发现")
      }
    }
    return result.sorted { abs($0.change) > abs($1.change) }
  }
}

public final class History: @unchecked Sendable {
  private var db: OpaquePointer?
  private let lock = NSLock()
  public init(directory: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard try fileStat(directory.path).st_mode & S_IFMT == S_IFDIR else {
      throw AtlasError.invalid("历史目录不能是链接")
    }
    let url = URL(fileURLWithPath: try physicalPath(directory.path)).appendingPathComponent(
      "atlas.sqlite")
    guard
      sqlite3_open_v2(
        url.path, &db,
        SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_NOFOLLOW,
        nil) == SQLITE_OK
    else { throw AtlasError.invalid("无法打开本地数据库") }
    sqlite3_busy_timeout(db, 3000)
    try run(
      "CREATE TABLE IF NOT EXISTS records (id TEXT PRIMARY KEY, scope TEXT NOT NULL, created REAL, payload BLOB NOT NULL)"
    )
    try run("PRAGMA secure_delete = ON")
    try prune()
  }
  deinit { sqlite3_close_v2(db) }
  private func error() -> AtlasError { .invalid("本机历史记录 · " + String(cString: sqlite3_errmsg(db))) }
  @discardableResult private func run(_ sql: String, _ args: [String] = [], data: Data? = nil)
    throws -> [Data]
  {
    lock.lock()
    defer { lock.unlock() }
    var q: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &q, nil) == SQLITE_OK else { throw error() }
    defer { sqlite3_finalize(q) }
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    for (index, value) in args.enumerated() {
      guard sqlite3_bind_text(q, Int32(index + 1), value, -1, transient) == SQLITE_OK else {
        throw error()
      }
    }
    if let data {
      let code = data.withUnsafeBytes {
        sqlite3_bind_blob(q, Int32(args.count + 1), $0.baseAddress, Int32(data.count), transient)
      }
      guard code == SQLITE_OK else { throw error() }
    }
    var rows = [Data]()
    while true {
      switch sqlite3_step(q) {
      case SQLITE_DONE: return rows
      case SQLITE_ROW:
        if let p = sqlite3_column_blob(q, 0) {
          rows.append(Data(bytes: p, count: Int(sqlite3_column_bytes(q, 0))))
        }
      default: throw error()
      }
    }
  }
  private func save<T: Encodable>(_ value: T, id: UUID, scope: String, date: Date) throws {
    try run(
      "INSERT OR REPLACE INTO records VALUES(?,?,?,?)",
      [id.uuidString, scope, String(date.timeIntervalSince1970)], data: JSONEncoder().encode(value))
  }
  public func store(_ snapshot: Snapshot, days: Int = 30, megabytes: Int = 64) throws {
    try save(snapshot, id: snapshot.id, scope: snapshot.scope, date: snapshot.date)
    try prune(days: days, megabytes: megabytes)
  }
  private func prune(days: Int = 30, megabytes: Int = 64) throws {
    try run(
      "DELETE FROM records WHERE scope!='operations' AND created < ?",
      [String(Date().addingTimeInterval(-Double(max(1, days)) * 86400).timeIntervalSince1970)])
    try run(
      """
      DELETE FROM records WHERE id IN (
        SELECT id FROM (
          SELECT id, sum(length(payload)) OVER (ORDER BY created DESC, rowid DESC) AS bytes
          FROM records WHERE scope!='operations'
        ) WHERE bytes > CAST(? AS INTEGER)
      )
      """, [String(max(1, megabytes) * 1_000_000)])
  }
  public func remeasure(_ id: UUID) throws {
    let list = try receipts().filter { $0.batch == id }
    guard let updated = list.first?.measurement?.refreshed() else { return }
    for var item in list {
      item.measurement = updated
      try save(item)
    }
  }
  public func snapshots(for report: Report, deep: Bool = false) throws -> [Snapshot] {
    try run(
      "SELECT payload FROM records WHERE scope=? ORDER BY created DESC LIMIT 32",
      [Snapshot.key(report, deep: deep)]
    ).map { try JSONDecoder().decode(Snapshot.self, from: $0) }
  }
  public func clearSnapshots() throws { try run("DELETE FROM records WHERE scope!='operations'") }
  func save(_ item: Receipt) throws {
    try save(item, id: item.id, scope: "operations", date: item.date)
  }
  public func receipts() throws -> [Receipt] {
    try run("SELECT payload FROM records WHERE scope='operations' ORDER BY created DESC").map {
      try JSONDecoder().decode(Receipt.self, from: $0)
    }
  }
  public func forget(_ id: UUID) throws {
    try run("DELETE FROM records WHERE scope='operations' AND id=?", [id.uuidString])
  }
}

// Journal non-Trash operations before starting. Interrupted records remain visible for review.
extension History {
  public func record(
    root: Node, item: Node, label: String, state: Receipt.State,
    operation: () throws -> String
  ) throws {
    guard [.shared, .maintained, .archived].contains(state) else {
      throw AtlasError.invalid("不支持的记录类型")
    }
    let scope =
      state == .maintained ? FileManager.default.homeDirectoryForCurrentUser.path : root.path
    let device = state == .maintained ? try Identity(fileStat(scope)) : root.identity
    let measurement = Measurement(root: scope, identity: device, target: nil)
    var record = Receipt(
      id: UUID(), date: Date(), batch: UUID(), measurement: measurement,
      original: label, bytes: state == .maintained ? 0 : item.bytes, identity: item.identity,
      parent: root.identity,
      state: .pending, message: "操作未完成，请先核对原文件和目标位置。")
    try save(record)
    do {
      record.message = try operation()
      record.state = state
    } catch {
      record.state = .failed
      record.message = error.localizedDescription
      try save(record)
      throw error
    }
    record.measurement = measurement.refreshed()
    try save(record)
  }
}
