import AtlasCore
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
let help = """
  Disk Atlas · 只读分析
  atlas scan <本机文件夹> [--json] [--paths] [--goal-gb N] [--exclude 绝对路径]
  默认隐藏名称和路径，不创建快照。--paths 会显示完整路径。
  """
if args.contains("--help") || args.isEmpty {
  print(help)
  exit(0)
}
do {
  guard args.count >= 2, args[0] == "scan" else { throw AtlasError.invalid(help) }
  var index = 2
  var paths = false
  var json = false
  var goal: Int64 = 0
  var exclude = [String]()
  while index < args.count {
    let option = args[index]
    index += 1
    switch option {
    case "--paths": paths = true
    case "--json": json = true
    case "--goal-gb" where index < args.count:
      guard let n = Double(args[index]), n > 0, n < 1e8 else { throw AtlasError.invalid("无效的目标容量") }
      goal = Int64(n * 1e9)
      index += 1
    case "--exclude" where index < args.count:
      exclude.append(try physicalPath(args[index]))
      index += 1
    default: throw AtlasError.invalid(help)
    }
  }
  let report = try Scanner.scan(URL(fileURLWithPath: args[1]), excluding: exclude)
  func rows(_ list: [Node]) -> [[String: Any]] {
    list.enumerated().map { i, node in
      [
        "name": paths ? node.path : "item-\(i+1)", "allocatedBytes": node.bytes,
        "logicalBytes": node.logical, "files": node.files, "partial": node.incomplete,
        "policy": node.risk.name,
      ]
    }
  }
  let plan = Planner.propose(report, goal: goal)
  let planned = plan.reduce(0) { $0 + $1.bytes }
  let summary: [String: Any] = [
    "categories": report.categories.map {
      ["category": $0.category.rawValue, "files": $0.count, "bytes": $0.bytes] as [String: Any]
    }, "allocatedBytes": report.root.bytes, "logicalBytes": report.root.logical,
    "files": report.root.files, "skipped": report.skipped,
    "volumeFreeBytes": report.volume.available,
    "largestChildren": rows(Array(report.root.children.prefix(20))),
    "rebuildableCount": report.rebuild.count,
    "reviewCount": report.candidates.count - report.rebuild.count, "plan": rows(plan),
    "plannedBytes": planned, "shortfallBytes": max(0, goal - planned),
  ]
  if json {
    let data = try JSONSerialization.data(
      withJSONObject: summary, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    FileHandle.standardOutput.write(data)
    print()
  } else {
    print("范围占用 \(sizeText(report.root.bytes)) · \(report.root.files) 个文件 · 跳过 \(report.skipped) 项")
    for (i, n) in report.root.children.prefix(20).enumerated() {
      print(sizeText(n.bytes), "\t", paths ? n.path : "项目 \(i+1)")
    }
    print("可重建 \(report.rebuild.count) 项 · 需核对 \(report.candidates.count-report.rebuild.count) 项")
    if goal > 0 { print("建议 \(sizeText(planned)) · 缺口 \(sizeText(max(0,goal-planned)))") }
  }
} catch {
  FileHandle.standardError.write(
    Data(
      ((args.contains("--paths") ? error.localizedDescription : "分析失败，请检查参数和访问权限，使用 --help 查看说明")
        + "\n").utf8))
  exit(1)
}
