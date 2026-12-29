import Darwin
import Foundation

/// Replace exactly one reviewed copy. Never hard-link, fall back to a copy, or remove the source.
public enum CloneSharing {
  public static func share(
    copy: Node, keeping source: Node, scannedAt: Date,
    retained: Set<String> = []
  ) throws {
    guard Date().timeIntervalSince(scannedAt) < 900, !copy.isDirectory, !source.isDirectory,
      !copy.unsafeDescendant, !source.unsafeDescendant, !copy.overlaps(retained),
      !source.overlaps(retained), copy.logical > 0, copy.logical == source.logical
    else { throw AtlasError.invalid("文件不可处理或结果已过期，请重扫。") }
    try copy.validateContent()
    try source.validateContent()
    try replace(
      copy.path, keeping: source.path,
      validate: {
        try copy.validateContent()
        try source.validateContent()
      })
  }

  private static let changed = AtlasError.invalid("文件已变化、正在使用或无法确认独占空间。请重新扫描。")
  private static let metadata = AtlasError.invalid("权限、时间或扩展属性无法安全保留，已跳过。")

  private static func info(_ fd: Int32) throws -> stat {
    var s = stat()
    guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_nlink == 1,
      s.st_uid == getuid(), s.st_flags == 0, s.st_mode & 0o7111 == 0, s.st_size > 0
    else { throw changed }
    return s
  }

  // Refuse ACLs, resource forks, tags, quarantine and other metadata that might be lost.
  private static func attributes(_ fd: Int32) throws -> Data {
    if let acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) {
      acl_free(UnsafeMutableRawPointer(acl))
      throw metadata
    }
    guard errno == ENOENT else { throw metadata }
    let key = "com.apple.provenance"
    var names = [CChar](repeating: 0, count: 256)
    let count = flistxattr(fd, &names, names.count, 0)
    if count == 0 { return Data() }
    guard count == key.utf8.count + 1, String(cString: names) == key else { throw metadata }
    var value = [UInt8](repeating: 0, count: 256)
    let length = fgetxattr(fd, key, &value, value.count, 0, 0)
    guard length > 0 else { throw metadata }
    return Data(value.prefix(length))
  }

  static func equal(_ a: Int32, _ b: Int32, size: Int64) throws {
    let chunk = 1024 * 1024
    var x = [UInt8](repeating: 0, count: chunk)
    var y = x
    var pos: Int64 = 0
    while pos < size {
      try Task.checkCancellation()
      let count = min(chunk, Int(size - pos))
      guard pread(a, &x, count, pos) == count, pread(b, &y, count, pos) == count,
        memcmp(x, y, count) == 0
      else { throw changed }
      pos += Int64(count)
    }
  }

  static func replace(
    _ path: String, keeping source: String, validate: () throws -> Void,
    afterSwap: () throws -> Void = {}
  ) throws {
    guard path != source, !Rules.protectedPath(path), !Rules.protectedPath(source),
      try physicalPath(path) == path, try physicalPath(source) == source
    else { throw changed }
    let folder = (path as NSString).deletingLastPathComponent
    let name = (path as NSString).lastPathComponent
    let dir = open(folder, O_DIRECTORY | O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC)
    guard dir >= 0 else { throw changed }
    defer { close(dir) }
    var parent = stat()
    guard fstat(dir, &parent) == 0, parent.st_uid == getuid(), parent.st_mode & 0o022 == 0
    else { throw changed }
    let flags = O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK
    let keep = open(source, flags | O_SHLOCK)
    guard keep >= 0 else { throw changed }
    defer { close(keep) }
    let old = openat(dir, name, flags | O_EXLOCK)
    guard old >= 0 else { throw changed }
    defer { close(old) }
    let a = try info(keep)
    let b = try info(old)
    let attrs = try attributes(old)
    guard a.st_dev == b.st_dev, a.st_ino != b.st_ino, a.st_size == b.st_size,
      a.st_mode == b.st_mode, a.st_gid == b.st_gid, try attributes(keep) == attrs,
      let original = Allocation.read(path, info: b, fd: old), original.bytes > 0,
      let retained = Allocation.read(source, info: a, fd: keep), retained.stream != 0,
      retained.stream != original.stream
    else { throw metadata }
    try validate()
    try equal(keep, old, size: b.st_size)
    let tmp = ".disk-atlas-" + UUID().uuidString
    guard fclonefileat(keep, dir, tmp, 0) == 0 else { throw metadata }
    let clone = openat(dir, tmp, flags | O_EXLOCK)
    guard clone >= 0 else { throw AtlasError.invalid("无法检查暂存副本，请检查 " + folder + "/" + tmp) }
    defer { close(clone) }
    let created = try info(clone)
    func matches(_ file: String, _ s: stat) -> Bool {
      var now = stat()
      return fstatat(dir, file, &now, AT_SYMLINK_NOFOLLOW) == 0 && Identity(now) == Identity(s)
    }
    var staged = created
    var discardStage = true
    defer { if discardStage && matches(tmp, staged) { unlinkat(dir, tmp, 0) } }
    var list = attrlist()
    list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    list.commonattr = UInt32(ATTR_CMN_CRTIME | ATTR_CMN_MODTIME | ATTR_CMN_ACCTIME)
    var times = (b.st_birthtimespec, b.st_mtimespec, b.st_atimespec)
    let res = fsetattrlist(clone, &list, &times, MemoryLayout.size(ofValue: times), 0)
    staged = try info(clone)
    func verifyClone() throws {
      let s = try info(clone)
      guard s.st_mode == b.st_mode, s.st_gid == b.st_gid, s.st_size == b.st_size,
        s.st_birthtimespec.tv_sec == b.st_birthtimespec.tv_sec,
        s.st_birthtimespec.tv_nsec == b.st_birthtimespec.tv_nsec,
        s.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec,
        s.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec, try attributes(clone) == attrs,
        let space = Allocation.read(path, info: s, fd: clone), space.bytes == 0,
        space.stream == retained.stream
      else { throw metadata }
    }
    guard res == 0, fsync(clone) == 0 else { throw metadata }
    try verifyClone()
    try validate()
    func unchanged(_ fd: Int32, _ s: stat) throws -> Bool {
      Walker.digest(try info(fd), children: []) == Walker.digest(s, children: [])
    }
    guard try unchanged(keep, a), try unchanged(old, b), matches(tmp, staged), matches(name, b),
      try Identity(fileStat(folder)) == Identity(parent),
      try Identity(fileStat(source)) == Identity(a)
    else { throw changed }
    try Task.checkCancellation()
    func swap() -> Bool { renameatx_np(dir, tmp, dir, name, UInt32(RENAME_SWAP)) == 0 }
    guard swap() else { throw changed }
    // The original is still reachable at tmp until every postcondition passes.
    discardStage = false
    do {
      try afterSwap()
      guard matches(name, staged), matches(tmp, b),
        try Identity(fileStat(path)) == Identity(staged),
        try Identity(fileStat(source)) == Identity(a), try unchanged(keep, a)
      else { throw changed }
      try verifyClone()
      try equal(clone, old, size: b.st_size)
      let prior = try info(old)
      guard prior.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec,
        prior.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec, prior.st_size == b.st_size,
        prior.st_mode == b.st_mode, prior.st_gid == b.st_gid, try attributes(old) == attrs,
        matches(name, staged), matches(tmp, b), unlinkat(dir, tmp, 0) == 0
      else { throw changed }
    } catch {
      guard matches(name, staged), matches(tmp, b), swap() else {
        throw AtlasError.invalid("请保留并核查两个文件：" + path + " 和 " + folder + "/" + tmp)
      }
      discardStage = true
      throw error
    }
  }
}
