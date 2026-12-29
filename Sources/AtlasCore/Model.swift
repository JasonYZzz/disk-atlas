import Darwin
import Foundation

public enum AtlasError: LocalizedError {
  case invalid(String)
  public var errorDescription: String? {
    switch self {
    case .invalid(let reason): return reason
    }
  }
}
public func sizeText(_ n: Int64) -> String {
  let value = Double(n)
  for (scale, unit) in [(1e12, "TB"), (1e9, "GB"), (1e6, "MB"), (1e3, "KB")] where value >= scale {
    return String(format: value / scale < 10 ? "%.2f %@" : "%.1f %@", value / scale, unit)
  }
  return "\(n) B"
}

public struct Identity: Hashable, Codable, Sendable {
  public let device: Int32
  public let inode: UInt64
  let birth: Int64
  init(_ s: stat) {
    device = s.st_dev
    inode = s.st_ino
    birth = Int64(s.st_birthtimespec.tv_sec) &* 1_000_000_000 &+ s.st_birthtimespec.tv_nsec.int64
  }
}
extension Int { fileprivate var int64: Int64 { Int64(self) } }

public enum Risk: Int, Codable, Sendable {
  case protected, review, build
  public var name: String {
    switch self {
    case .protected: return "仅查看"
    case .review: return "需核对"
    case .build: return "可重建"
    }
  }
}
public struct Node: Sendable, Identifiable {
  public let path: String
  public var id: String { path }
  public var name: String { (path as NSString).lastPathComponent }
  public let identity: Identity
  public let isDirectory: Bool
  public let bytes: Int64
  public let logical: Int64
  public let privateBytes: Int64?
  let streamID: UInt64?
  public var estimate: Int64 { privateBytes ?? 0 }
  public var privateText: String { privateBytes.map(sizeText) ?? "未知" }
  public let files: Int
  public let changed: Date
  public let children: [Node]
  public let incomplete: Bool
  public let risk: Risk
  public let reason: String
  let fingerprint: Data
  let unsafeDescendant: Bool
  /// A scan-level safety signal for the manual trash action. The final decision is
  /// revalidated by TrashPlan immediately before the item moves.
  public var canMoveToTrash: Bool { !incomplete && !unsafeDescendant }
  public func find(_ target: String) -> Node? {
    if target == path { return self }
    guard target.hasPrefix(path == "/" ? "/" : path + "/") else { return nil }
    return children.first(where: { $0.path == target || target.hasPrefix($0.path + "/") })?.find(
      target)
  }
}
public struct Volume: Sendable {
  public let capacity: Int64
  public let available: Int64
  public let name: String
  public init(_ url: URL) throws {
    let r = try url.resourceValues(forKeys: [
      .volumeIsLocalKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeNameKey,
    ])
    guard r.volumeIsLocal == true else { throw AtlasError.invalid("仅支持本地磁盘") }
    guard let total = r.volumeTotalCapacity, let free = r.volumeAvailableCapacity,
      total > 0, free >= 0
    else { throw AtlasError.invalid("卷容量未知或已离线") }
    capacity = Int64(total)
    available = Int64(free)
    name = r.volumeName ?? "本地磁盘"
  }
}
public struct Report: Sendable {
  public let root: Node
  public let volume: Volume
  public let date: Date
  public let categories: [CategorySummary]
  public let candidates: [Node]
  public let largest: [Node]
  public let warnings: [String]
  public let skipped: Int
  public let exclusions: [String]
  public internal(set) var overview = false
  public internal(set) var hotspots: [Node] = []
  public internal(set) var omissions: [String: Int] = [:]
  public var rebuild: [Node] { candidates.filter { $0.risk == .build } }
  public var scope: String {
    ([
      root.path, String(root.identity.device), String(root.identity.inode),
      String(root.identity.birth),
    ] + (overview ? ["快速概览"] : []) + exclusions).joined(separator: "\u{0}")
  }
}
public struct ProgressInfo: Sendable {
  public let entries: Int
  public let bytes: Int64
  public let current: String
}

// Foundation strips /private from /var; keep physical paths for O_NOFOLLOW_ANY.
public func physicalPath(_ path: String) throws -> String {
  guard let buffer = realpath(path, nil) else {
    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ENOENT)
  }
  defer { free(buffer) }
  return String(cString: buffer)
}
