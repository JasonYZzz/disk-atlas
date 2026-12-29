import AppKit
import AtlasCore
import SwiftUI

enum CacheTool: String, CaseIterable, Identifiable, Sendable {
  case uv, pnpm, npm
  var id: String { rawValue }
  var arguments: [String] {
    switch self {
    case .uv: return ["cache", "prune", "--offline"]
    case .pnpm: return ["store", "prune"]
    case .npm: return ["cache", "verify", "--offline"]
    }
  }
  var command: String { ([rawValue] + arguments).joined(separator: " ") }
  var action: String {
    switch self {
    case .uv: return "移除无引用的 Python 缓存和缓存环境"
    case .pnpm: return "移除包存储中未引用的包"
    case .npm: return "校验索引，清理无引用的缓存内容"
    }
  }
  var executable: URL? {
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser.path
    let nvm = home + "/.nvm/versions/node"
    let versions = (try? fm.contentsOfDirectory(atPath: nvm)) ?? []
    let dirs =
      [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
      + versions
      .filter { $0.hasPrefix("v") }
      .sorted { $0.localizedStandardCompare($1) == .orderedDescending }
      .map { nvm + "/" + $0 + "/bin" }
    return dirs.map { URL(fileURLWithPath: $0).appendingPathComponent(rawValue) }
      .first { fm.isExecutableFile(atPath: $0.path) }
  }
  func run(at location: URL) throws -> String {
    guard executable == location else { throw AtlasError.invalid("工具路径已变化，请重新选择。") }
    let process = Process()
    process.executableURL = location
    process.arguments = arguments
    let home = FileManager.default.homeDirectoryForCurrentUser
    process.currentDirectoryURL = URL(fileURLWithPath: "/")
    process.environment = [
      "HOME": home.path,
      "PATH": location.deletingLastPathComponent().path
        + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin", "COREPACK_ENABLE_NETWORK": "0",
      "npm_config_ignore_scripts": "true", "npm_config_update_notifier": "false",
    ]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      throw AtlasError.invalid("工具未完成，退出码 \(process.terminationStatus)。请核对工具版本和缓存状态。")
    }
    return rawValue + " 维护完成，缓存由工具直接处理，不经过废纸篓。"
  }
}

struct MaintenancePanel: View {
  @EnvironmentObject var a: Atlas
  @State private var tool: CacheTool = .uv
  @State private var confirm = false
  var body: some View {
    Picker("工具", selection: $tool) {
      ForEach(CacheTool.allCases) { Text($0.rawValue).tag($0) }
    }.pickerStyle(.segmented)
    Text(tool.action).font(.headline)
    Text(tool.command).font(.body.monospaced()).textSelection(.enabled)
    Text("维护范围是该工具的用户缓存，可能超出扫描目录。不会移入废纸篓，无法通过应用恢复。请先停止安装任务，后续安装可能需要联网。")
      .foregroundStyle(a.theme.muted).fixedSize(horizontal: false, vertical: true)
    if let location = tool.executable {
      Text(location.path).textSelection(.enabled).font(.callout)
      Button("核对并运行…") { confirm = true }.disabled(a.history == nil || a.working)
        .alert("运行 \(tool.rawValue) 维护全局缓存？", isPresented: $confirm) {
          Button("取消", role: .cancel) {}
          Button("运行维护", role: .destructive) {
            let selected = tool
            a.perform(label: selected.command, state: .maintained) {
              try selected.run(at: location)
            }
          }
        } message: {
          Text(tool.command + "\n由本机工具直接清理，无法撤销。")
        }
    } else {
      Text("未在常用安装位置找到工具。可复制上方命令在自己的开发环境中核对。")
    }
  }
}
