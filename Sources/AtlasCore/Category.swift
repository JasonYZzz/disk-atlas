import Foundation

public enum Category: String, CaseIterable, Codable, Sendable {
  case video = "视频"
  case image = "图片"
  case audio = "音频"
  case archive = "压缩包与安装包"
  case document = "文稿"
  case development = "代码与构建"
  case other = "其他"
  init(_ name: String) {
    let ext = (name as NSString).pathExtension.lowercased()
    switch ext {
    case "mp4", "mov", "avi", "m4v", "mkv", "webm", "mpg", "mts", "flv": self = .video
    case "png", "jpg", "jpeg", "heic", "webp", "bmp", "raw", "dng", "tiff", "gif", "psd", "avif",
      "svg":
      self = .image
    case "mp3", "m4a", "aac", "wav", "flac", "ogg", "aiff", "caf": self = .audio
    case "pkg", "dmg", "zip", "iso", "xip", "tar", "gz", "7z", "rar", "xz", "bz2": self = .archive
    case "doc", "docx", "xls", "xlsx", "key", "pages", "ppt", "pptx", "pdf", "txt", "md", "rtf",
      "epub", "numbers", "csv":
      self = .document
    case "swift", "m", "h", "c", "cpp", "js", "jsx", "ts", "tsx", "py", "rs", "go", "java", "class",
      "rb", "o", "a", "dylib", "so", "wasm", "jar", "html", "css", "sh", "php":
      self = .development
    default: self = .other
    }
  }
}
public struct CategorySummary: Sendable {
  public let category: Category
  public var count: Int = 0
  public var bytes: Int64 = 0
  public var largest = [Node]()
  mutating func add(_ n: Node) {
    count += 1
    bytes += n.bytes
    if largest.count < 50 || largest.last!.bytes < n.bytes {
      largest.append(n)
      if largest.count > 50 {
        largest.sort { $0.bytes > $1.bytes }
        largest.removeLast()
      }
    }
  }
}
