import CryptoKit
import Darwin
import Foundation

func fileStat(_ path: String) throws -> stat {
  var s = stat()
  guard lstat(path, &s) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
  return s
}

public enum Scanner {
  public static func scan(
    _ url: URL, excluding: [String] = [], overview: Bool = false,
    progress: @escaping (ProgressInfo) -> Void = { _ in }
  ) throws -> Report {
    guard try fileStat(url.path).st_mode & S_IFMT != S_IFLNK else {
      throw AtlasError.invalid("请直接选择真实文件夹")
    }
    let root = try physicalPath(url.path)
    let volume = try Volume(url)
    let s = try fileStat(root)
    guard s.st_mode & S_IFMT == S_IFDIR, s.st_flags & UInt32(SF_DATALESS) == 0 else {
      throw AtlasError.invalid("请选择本地文件夹，不能使用链接或云端占位项")
    }
    let resolved = excluding.map { (try? physicalPath($0)) ?? $0 }
    guard !resolved.contains(where: { root == $0 || root.hasPrefix($0 == "/" ? "/" : $0 + "/") })
    else { throw AtlasError.invalid("所选目录在排除范围内，请在偏好设置调整") }
    let exclusions = resolved.filter { $0.hasPrefix(root == "/" ? "/" : root + "/") }.sorted()
    let walker = Walker(device: s.st_dev, exclusions: exclusions, progress: progress)
    walker.overview = overview
    let node = try walker.walk(
      path: root, info: s, parent: -1, name: root, depth: 0, restricted: Rules.protectedPath(root))
    var candidates = [Node]()
    func collect(_ n: Node) {
      if n.risk != .protected {
        candidates.append(n)
        return
      }
      for child in n.children where child.isDirectory || child.risk != .protected { collect(child) }
    }
    node.children.forEach(collect)
    try Task.checkCancellation()
    let groups = walker.groups.values.sorted { $0.bytes > $1.bytes }.map { item in
      var item = item
      item.largest.sort { $0.bytes > $1.bytes }
      return item
    }
    var report = Report(
      root: node, volume: (try? Volume(url)) ?? volume, date: Date(), categories: groups,
      candidates: candidates.sorted { $0.bytes > $1.bytes },
      largest: Array(walker.large.sorted { $0.bytes > $1.bytes }.prefix(200)),
      warnings: walker.warnings, skipped: walker.skipped, exclusions: exclusions)
    report.overview = overview
    report.omissions = walker.omissions
    report.hotspots = walker.hotspots.sorted { $0.bytes > $1.bytes }
    return report
  }
}

final class Walker {
  let device: dev_t
  let exclusions: [String]
  let now = Date()
  var seen = Set<Identity>()
  var skipped = 0
  var overview = false
  var hotspots = [Node]()
  var omissions = [String: Int]()
  var warnings = [String]()
  var groups = [Category: CategorySummary]()
  var large = [Node]()
  var threshold: Int64 = 0
  var count = 0
  var allocated: Int64 = 0
  let progress: (ProgressInfo) -> Void
  init(device: dev_t, exclusions: [String], progress: @escaping (ProgressInfo) -> Void) {
    self.device = device
    self.exclusions = exclusions
    self.progress = progress
  }
  static func digest(_ s: stat, children: [Node]) -> Data {
    var h = SHA256()
    h.update(
      data: Data(
        "\(s.st_dev),\(s.st_ino),\(s.st_size),\(s.st_mtimespec.tv_sec),\(s.st_mtimespec.tv_nsec),\(s.st_ctimespec.tv_sec),\(s.st_ctimespec.tv_nsec),\(s.st_mode),\(s.st_nlink)"
          .utf8))
    for item in children {
      h.update(data: Data(item.name.utf8))
      h.update(data: item.fingerprint)
    }
    return Data(h.finalize())
  }
  func skip(_ path: String, _ why: String) {
    skipped += 1
    let kind = ["已排除", "其他卷", "链接或特殊文件", "云端占位项"].contains(why) ? why : "读取失败"
    omissions[kind, default: 0] += 1
    if warnings.count < 200 { warnings.append(why + " · " + path) }
  }
  func walk(path: String, info s: stat, parent: Int32, name: String, depth: Int, restricted: Bool)
    throws -> Node
  {
    try Task.checkCancellation()
    count += 1
    if count % 512 == 0 || count == 1 {
      progress(ProgressInfo(entries: count, bytes: allocated, current: path))
    }
    let identity = Identity(s)
    let folder = (s.st_mode & S_IFMT) == S_IFDIR
    let shared = !folder && s.st_nlink > 1
    var changed = Date(
      timeIntervalSince1970: Double(s.st_mtimespec.tv_sec) + Double(s.st_mtimespec.tv_nsec) / 1e9)
    var children = [Node]()
    var bytes: Int64 = 0
    var logical: Int64 = 0
    var exclusive: Int64? = overview ? nil : 0
    var stream: UInt64?
    var files = 0
    var unsafe =
      restricted || shared || s.st_uid != getuid()
      || s.st_flags & UInt32(UF_IMMUTABLE | SF_IMMUTABLE) != 0
    let before = skipped
    if folder {
      guard depth < 192 else { throw AtlasError.invalid("目录层级过深") }
      let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC
      let fd =
        parent < 0 ? open(path, flags | O_NOFOLLOW_ANY) : openat(parent, name, flags | O_NOFOLLOW)
      guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES) }
      var current = stat()
      guard fstat(fd, &current) == 0, Identity(current) == identity, let dir = fdopendir(fd) else {
        close(fd)
        throw AtlasError.invalid("文件夹已发生变化或不可访问")
      }
      defer { closedir(dir) }
      while true {
        try Task.checkCancellation()
        errno = 0
        guard let entry = readdir(dir) else {
          if errno != 0 { skip(path, "目录未读完") }
          break
        }
        let n = withUnsafePointer(to: &entry.pointee.d_name) {
          $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(validatingUTF8: $0) }
        }
        guard let n else {
          skip(path, "无法解析文件名")
          continue
        }
        guard n != "." && n != ".." else { continue }
        let next = (path == "/" ? "" : path) + "/" + n
        if exclusions.contains(next)
          || [".Trash", ".Trashes", ".Spotlight-V100", ".fseventsd", ".DocumentRevisions-V100"]
            .contains(n)
          || next == "/System/Volumes" || next == "/Volumes" || next == "/dev"
        {
          skip(next, "已排除")
          continue
        }
        var child = stat()
        guard fstatat(fd, n, &child, AT_SYMLINK_NOFOLLOW) == 0 else {
          skip(next, "不可读取")
          continue
        }
        guard child.st_dev == device else {
          skip(next, "其他卷")
          continue
        }
        let kind = child.st_mode & S_IFMT
        guard kind == S_IFDIR || kind == S_IFREG else {
          skip(next, "链接或特殊文件")
          continue
        }
        guard child.st_flags & UInt32(SF_DATALESS) == 0, !n.hasSuffix(".icloud") else {
          skip(next, "云端占位项")
          continue
        }
        // In discovery mode only retain the first level and a bounded list of large folders.
        if overview && depth > 0 && kind == S_IFREG {
          count += 1
          files += 1
          if child.st_nlink <= 1 || seen.insert(Identity(child)).inserted {
            let size = max(0, child.st_blocks * 512)
            bytes += size
            allocated += size
            logical += max(0, child.st_size)
          }
          changed = max(changed, Date(timeIntervalSince1970: Double(child.st_mtimespec.tv_sec)))
          if count % 2048 == 0 {
            progress(ProgressInfo(entries: count, bytes: allocated, current: path))
          }
          continue
        }
        let protect = restricted || Rules.sensitive(n) || (depth < 4 && Rules.protectedPath(next))
        do {
          let node = try walk(
            path: next, info: child, parent: fd, name: n, depth: depth + 1, restricted: protect)
          if !overview || depth == 0 { children.append(node) }
          if let known = exclusive, let extra = node.privateBytes {
            exclusive = known + extra
          } else {
            exclusive = nil
          }
          bytes += node.bytes
          logical += node.logical
          files += node.files
          changed = max(changed, node.changed)
          unsafe = unsafe || node.unsafeDescendant
        } catch is CancellationError { throw CancellationError() } catch {
          skip(next, error.localizedDescription)
        }
      }
      children.sort { $0.bytes == $1.bytes ? $0.path < $1.path : $0.bytes > $1.bytes }
    } else {
      files = 1
      if !shared || seen.insert(identity).inserted {
        bytes = max(0, s.st_blocks * 512)
        logical = max(0, s.st_size)
        allocated += bytes
        if !overview && !shared && bytes > 0 {
          let allocation = Allocation.read(path, info: s)
          exclusive = allocation?.bytes
          if let id = allocation?.stream, id > 0 { stream = id }
        }
      }
    }
    let incomplete = skipped > before
    let decision: (Risk, String) =
      overview
      ? (.protected, "快速概览只做分配量统计，请深入扫描后再核对。")
      : Rules.decide(
        path, children: children, directory: folder, changed: changed,
        safe: (!unsafe && !incomplete && bytes > 0), now: now)
    let node = Node(
      path: path, identity: identity, isDirectory: folder, bytes: bytes, logical: logical,
      privateBytes: exclusive, streamID: stream, files: files, changed: changed, children: children,
      incomplete: incomplete, risk: decision.0,
      reason: incomplete && !overview ? "部分项目已跳过，无法确认目录内所有内容。" : decision.1,
      fingerprint: overview ? Data() : Self.digest(s, children: children),
      unsafeDescendant: unsafe || incomplete)
    if overview {
      if folder && depth > 1 && bytes > 0 && (hotspots.count < 32 || bytes > hotspots.last!.bytes) {
        hotspots.append(node)
        hotspots.sort { $0.bytes > $1.bytes }
        if hotspots.count > 32 { hotspots.removeLast() }
      }
      return node
    }
    if !folder {
      let kind = Category(name)
      groups[kind, default: CategorySummary(category: kind)].add(node)
    }
    if !folder && bytes > threshold {
      large.append(node)
      if large.count >= 400 {
        large.sort { $0.bytes > $1.bytes }
        large.removeLast(200)
        threshold = large.last!.bytes
      }
    }
    return node
  }
}
