import Foundation

public struct ExtensionUsage: Identifiable, Sendable {
  public let id: String
  public var label: String { id.isEmpty ? "无扩展名" : "." + id }
  public fileprivate(set) var bytes: Int64 = 0
  public fileprivate(set) var count = 0
}

extension Node {
  public func extensionsBySize() throws -> [ExtensionUsage] {
    var sizes = [String: ExtensionUsage]()
    try visit { file in
      try Task.checkCancellation()
      guard !file.isDirectory else { return }
      let key = (file.name as NSString).pathExtension.lowercased()
      sizes[key, default: ExtensionUsage(id: key)].bytes += file.bytes
      sizes[key]?.count += 1
    }
    return sizes.values.sorted { $0.bytes == $1.bytes ? $0.id < $1.id : $0.bytes > $1.bytes }
  }

  /// Context for inspection only. These labels never grant permission to move a file.
  public var context: String {
    let parts = Set((path as NSString).pathComponents.map { $0.lowercased() })
    if !parts.isDisjoint(with: [".review", "renders", "playtests", "captures"]) {
      return "验收与渲染批次 · 先确认脚本和报告是否引用"
    }
    if !parts.isDisjoint(with: ["backups", "state-before", "releases", "archive"]) {
      return "历史版本与回滚数据 · 核实保留周期"
    }
    if !parts.isDisjoint(with: ["huggingface", "checkpoints", "models", ".ollama", "comfyui"]) {
      return "模型与推理资源 · 核实权重来源和下载成本"
    }
    if !parts.isDisjoint(with: ["blender", "assets", "textures", "meshes"]) {
      return "项目素材 · 可能包含源文件和外部引用"
    }
    if !parts.isDisjoint(with: [
      "node_modules", "dist", "build", ".build", "target", ".venv", ".next", "deriveddata",
    ]) {
      return "依赖与构建 · 核实能否重新生成"
    }
    if !parts.isDisjoint(with: [".cache", "caches", "_cacache", "pnpm"]) {
      return "工具缓存 · 优先使用所属工具维护"
    }
    if !isDirectory { return Category(name).rawValue }
    return incomplete ? "部分内容未读取 · 查看扫描范围" : "文件夹 · 按占用深入检查"
  }
}

extension Comparison {
  /// Sort non-private copies first as the natural survivor. Unknown savings never count.
  public static func savings(_ group: [Node]) -> Int64 {
    group.reduce(Int64(0)) { $0 + $1.estimate } - (group.map(\.estimate).min() ?? 0)
  }
}
