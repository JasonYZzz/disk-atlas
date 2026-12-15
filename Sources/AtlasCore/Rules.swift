import Foundation

enum Rules {
  static let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path
  static let never: Set<String> = [
    ".git", ".svn", ".ssh", ".gnupg", ".aws", ".kube", ".config", ".trash", ".trashes", ".docker",
    ".codex", "keychains", "mail", "messages", "mobile documents", "cloudstorage",
    "backups.backupdb", "containers", "group containers", "application support", "node_modules",
    ".env",
  ]
  static let bundles: Set<String> = [
    "photoslibrary", "app", "bundle", "framework", "xcodeproj", "xcworkspace", "keychain",
    "keychain-db", "p12", "pem", "sqlite", "sqlite3", "db", "wallet", "sparsebundle", "git",
  ]
  static func sensitive(_ name: String) -> Bool {
    let key = name.lowercased()
    return never.contains(key) || key.hasPrefix(".env.")
      || bundles.contains((key as NSString).pathExtension)
  }
  static func protectedPath(_ path: String) -> Bool {
    if [
      "/System", "/Applications", "/Library", "/usr", "/bin", "/sbin", "/private/etc",
      "/private/var/db", "/opt", "/dev", "/cores",
    ].contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
      return true
    }
    return (path as NSString).pathComponents.contains(where: sensitive)
  }
  static func decide(
    _ path: String, children: [Node], directory: Bool, changed: Date, safe: Bool, now: Date
  ) -> (Risk, String) {
    guard safe else { return (.protected, "包含受保护内容、共享文件或未完整读取的项目") }
    let name = (path as NSString).lastPathComponent
    let old = now.timeIntervalSince(changed) > 30 * 86400
    if directory {
      guard old else { return (.protected, "目录最近有写入或修改") }
      let names = Set(children.map(\.name))
      let parent = (path as NSString).deletingLastPathComponent
      let markers: Bool
      switch name {
      case ".next":
        markers =
          children.contains { $0.name == "BUILD_ID" && !$0.isDirectory }
          && children.contains { $0.name == "server" && $0.isDirectory }
          && regular(parent + "/package.json")
      case ".build":
        markers = names.contains("workspace-state.json") && regular(parent + "/Package.swift")
      case "_cacache":
        markers = parent == home + "/.npm" && names.isSuperset(of: ["index-v5", "content-v2"])
      case "downloads":
        markers =
          parent == home + "/Library/Caches/Homebrew" && !names.isEmpty
          && names.allSatisfy { $0.contains("--") }
      default:
        markers =
          parent == home + "/Library/Developer/Xcode/DerivedData"
          && names.isSuperset(of: ["info.plist", "Build"])
      }
      if markers { return (.build, "已匹配构建或下载缓存特征，超过 30 天未修改。请先退出相关应用，确认可重新构建或下载。") }

    } else if [
      "dmg", "pkg", "zip", "xip", "iso", "tar", "gz", "7z", "rar", "mov", "mp4", "mkv", "avi",
    ].contains((name as NSString).pathExtension.lowercased()) && old {
      return (.review, "可能是唯一副本。请在 Finder 确认用途和备份后逐项选择。")
    }
    return (.protected, "未匹配允许处理的类型，或最近 30 天内有修改")
  }
  private static func regular(_ path: String) -> Bool {
    var st = stat()
    return lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG
  }
}
