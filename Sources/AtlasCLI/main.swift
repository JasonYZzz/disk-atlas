import AtlasCore
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
let help = """
  Disk Atlas · 只读分析
  atlas scan <本机文件夹> [--json] [--paths] [--goal-gb N | --available-gb N] [--exclude 绝对路径]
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
  var gb: String?
  var final = false
  var exclude = [String]()
  while index < args.count {
    let option = args[index]
    index += 1
    switch option {
    case "--paths": paths = true
    case "--json": json = true
    case "--goal-gb", "--available-gb":
      guard index < args.count, gb == nil else { throw AtlasError.invalid("目标参数重复或缺失") }
      gb = args[index]
      final = option == "--available-gb"
      index += 1
    case "--exclude" where index < args.count:
      exclude.append(try physicalPath(args[index]))
      index += 1
    default: throw AtlasError.invalid(help)
    }
  }
  let report = try Scanner.scan(URL(fileURLWithPath: args[1]), excluding: exclude)
  let capacity = gb.flatMap {
    CapacityGoal(gb: $0, final: final, available: report.volume.available)
  }
  guard gb == nil || capacity != nil else { throw AtlasError.invalid("无效的容量") }
  if json {
    let data = try report.summary(goal: capacity, paths: paths)
    FileHandle.standardOutput.write(data)
    print()
  } else {
    print("范围占用 \(sizeText(report.root.bytes)) · \(report.root.files) 个文件 · 跳过 \(report.skipped) 项")
    for (i, n) in report.root.children.prefix(20).enumerated() {
      print(sizeText(n.bytes), "\t", paths ? n.path : "项目 \(i+1)")
    }
    print("可重建 \(report.rebuild.count) 项 · 需核对 \(report.candidates.count-report.rebuild.count) 项")
    let goal = capacity?.required ?? 0
    let planned = Planner.propose(report, goal: goal).reduce(Int64(0)) { $0 + $1.bytes }
    if goal > 0 { print("建议 \(sizeText(planned)) · 缺口 \(sizeText(max(0,goal-planned)))") }
  }
} catch {
  FileHandle.standardError.write(
    Data(
      ((args.contains("--paths") ? error.localizedDescription : "分析失败，请检查参数和访问权限，使用 --help 查看说明")
        + "\n").utf8))
  exit(1)
}
