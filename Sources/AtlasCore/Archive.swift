import Darwin
import Foundation

/// A verified, additional folder copy. No originals or existing destinations are removed.
public enum Archive {
  public static func copy(_ node: Node, to destination: URL) throws -> String {
    guard destination.isFileURL, node.isDirectory, !node.unsafeDescendant, !node.incomplete,
      !node.fingerprint.isEmpty, !Rules.protectedPath(node.path)
    else { throw AtlasError.invalid("仅支持完整读取的本地普通目录。") }
    let parent = try physicalPath(destination.path)
    let location = URL(fileURLWithPath: parent)
    let volume = try Volume(location)
    guard parent != node.path, !parent.hasPrefix(node.path + "/"),
      !Rules.protectedPath(parent), volume.available > node.logical
    else { throw AtlasError.invalid("目标不可用、位于原目录内或可用空间不足。") }
    // Compare physical ancestor identities too, including case-insensitive path aliases.
    var ancestor = location
    while true {
      guard try Identity(fileStat(ancestor.path)) != node.identity else {
        throw AtlasError.invalid("归档目标不能位于原目录内。")
      }
      if ancestor.path == "/" { break }
      ancestor.deleteLastPathComponent()
    }
    let dir = open(parent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
    guard dir >= 0 else { throw AtlasError.invalid("无法打开归档位置。") }
    defer { close(dir) }
    func validateSource() throws {
      let s = try fileStat(node.path)
      guard Identity(s) == node.identity, s.st_mode & S_IFMT == S_IFDIR else {
        throw AtlasError.invalid("原目录已被替换。")
      }
      let fresh = try Walker(device: s.st_dev, exclusions: [], progress: { _ in }).walk(
        path: node.path, info: s, parent: -1, name: node.name, depth: 0, restricted: false)
      guard fresh.fingerprint == node.fingerprint, !fresh.unsafeDescendant else {
        throw AtlasError.invalid("原目录有变化或内容不完整，请重新扫描。")
      }
    }
    let name = node.name + "-归档"
    var existing = stat()
    guard fstatat(dir, name, &existing, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT else {
      throw AtlasError.invalid("目标已有同名归档，请选择其他位置。")
    }
    try validateSource()
    let stage = "未完成归档-" + UUID().uuidString
    func populate(_ folder: Node, _ parentFD: Int32, _ entry: String) throws {
      guard mkdirat(parentFD, entry, 0o700) == 0 else { throw POSIXError(.EIO) }
      let fd = openat(parentFD, entry, O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
      guard fd >= 0 else { throw POSIXError(.EACCES) }
      defer { close(fd) }
      for child in folder.children {
        try Task.checkCancellation()
        if child.isDirectory {
          try populate(child, fd, child.name)
          continue
        }
        try child.reading { source in
          let target = openat(
            fd, child.name, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
          guard target >= 0 else { throw POSIXError(.EEXIST) }
          defer { close(target) }
          guard fcopyfile(source.fileDescriptor, target, nil, copyfile_flags_t(COPYFILE_ALL)) == 0,
            fsync(target) == 0
          else { throw POSIXError(.EIO) }
          var s = stat()
          guard fstat(target, &s) == 0, s.st_size == child.logical else { throw POSIXError(.EIO) }
          try CloneSharing.equal(source.fileDescriptor, target, size: child.logical)
        }
      }
    }
    do {
      try populate(node, dir, stage)
      try validateSource()
      guard renameatx_np(dir, stage, dir, name, UInt32(RENAME_EXCL)) == 0 else {
        throw POSIXError(.EIO)
      }
      return "已逐字节验证归档副本，原件保留 · " + parent + "/" + name
    } catch {
      throw AtlasError.invalid("归档未完成，原件保留。请检查 " + parent + "/" + stage)
    }
  }
}
