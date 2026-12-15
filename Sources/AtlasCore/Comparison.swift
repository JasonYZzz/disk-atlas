import CryptoKit
import Darwin
import Foundation
import ImageIO

extension Node {
  // Recheck the opened descriptor as well as the path. Don't read cloud placeholders.
  private func validate(_ s: stat) throws {
    guard !isDirectory, s.st_mode & S_IFMT == S_IFREG, s.st_flags & UInt32(SF_DATALESS) == 0,
      identity == Identity(s), Walker.digest(s, children: []) == fingerprint
    else {
      throw AtlasError.invalid("文件已变化或不在本机，请重新扫描")
    }
  }
  public func validateContent() throws {
    try validate(fileStat(path))
  }
  fileprivate func reading<T>(_ body: (FileHandle) throws -> T) throws -> T {
    try validateContent()
    let fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
    guard fd >= 0 else { throw AtlasError.invalid("文件不可读") }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? file.close() }
    var s = stat()
    guard fstat(fd, &s) == 0 else { throw AtlasError.invalid("无法确认文件状态") }
    try validate(s)
    let result = try body(file)
    try validateContent()
    return result
  }
  fileprivate func hashContent() throws -> SHA256.Digest {
    try reading { file in
      var hash = SHA256()
      while let data = try file.read(upToCount: 262144), !data.isEmpty {
        try Task.checkCancellation()
        hash.update(data: data)
      }
      return hash.finalize()
    }
  }
  fileprivate func same(as other: Node) throws -> Bool {
    try reading { first in
      try other.reading { second in
        while true {
          try Task.checkCancellation()
          let data = try first.read(upToCount: 262144)
          if try second.read(upToCount: 262144) != data { return false }
          if data?.isEmpty != false { return true }
        }
      }
    }
  }
  fileprivate func imageHash() throws -> UInt64 {
    try reading { file in
      guard logical <= 32 * 1024 * 1024,
        let data = try file.read(upToCount: Int(logical)),
        let source = CGImageSourceCreateWithData(data as CFData, nil),
        let image = CGImageSourceCreateThumbnailAtIndex(
          source, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
          ] as CFDictionary)
      else { throw AtlasError.invalid("图片过大或格式不支持") }
      var gray = [UInt8](repeating: 0, count: 72)
      try gray.withUnsafeMutableBytes { raw in
        guard
          let ctx = CGContext(
            data: raw.baseAddress, width: 9, height: 8, bitsPerComponent: 8,
            bytesPerRow: 9, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
        else { throw AtlasError.invalid("无法读取缩略图") }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 9, height: 8))
      }
      var hash: UInt64 = 0
      for y in 0..<8 {
        for x in 0..<8 {
          let i = y * 9 + x
          hash = (hash << 1) | (gray[i] < gray[i + 1] ? 1 : 0)
        }
      }
      return hash
    }
  }
}

public struct Comparison: Sendable {
  public var groups = [[Node]]()
  public var skipped = 0
  public static func find(in root: Node, images: Bool = false) throws -> Self {
    var output = Self()
    var buckets = [Int64: [Node]]()
    var seen = Set<Identity>()
    var imagesByHash = [UInt64: [Node]]()
    try root.visit { n in
      try Task.checkCancellation()
      guard !n.isDirectory, n.logical > 0, seen.insert(n.identity).inserted else { return }
      guard !n.unsafeDescendant else {
        output.skipped += 1
        return
      }
      if images {
        guard Category(n.name) == .image else { return }
        guard imagesByHash.count < 4096 else {
          output.skipped += 1
          return
        }
        do {
          let hash = try autoreleasepool { try n.imageHash() }
          let key = imagesByHash.keys.first { ($0 ^ hash).nonzeroBitCount <= 5 } ?? hash
          imagesByHash[key, default: []].append(n)
        } catch { output.skipped += 1 }
      } else {
        buckets[n.logical, default: []].append(n)
      }
    }
    if images { output.groups = imagesByHash.values.filter { $0.count > 1 } }
    for files in buckets.values where files.count > 1 {
      var matches = [SHA256.Digest: [Node]]()
      for n in files {
        try Task.checkCancellation()
        do {
          let digest = try n.hashContent()
          if let first = matches[digest]?.first, try !first.same(as: n) { continue }
          matches[digest, default: []].append(n)
        } catch is CancellationError { throw CancellationError() } catch { output.skipped += 1 }
      }
      output.groups += matches.values.filter { $0.count > 1 }
    }
    output.groups.sort { $0[0].logical > $1[0].logical }
    return output
  }
}
