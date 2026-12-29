import AppKit
import AtlasCore
import SwiftUI
import UserNotifications

enum Page: String, CaseIterable, Identifiable {
  case overview = "空间总览"
  case browse = "文件浏览"
  case changes = "空间变化"
  case clean = "清理建议"
  case history = "操作记录"
  var id: Self { self }
  var symbol: String {
    switch self {
    case .overview: return "chart.pie"
    case .browse: return "folder"
    case .changes: return "chart.xyaxis.line"
    case .clean: return "square.stack.3d.up"
    case .history: return "clock.arrow.circlepath"
    }
  }
}
enum Panel: Identifiable {
  case detail, review, settings, about, coverage, export, compare, maintenance, types, ai
  var id: Self { self }
}
@MainActor final class Atlas: ObservableObject {
  let updates = Updates()
  @Published var theme =
    Theme.saved(UserDefaults.standard.string(forKey: "theme"))
  {
    didSet {
      #if DEBUG
        if CommandLine.arguments.contains("--visual-test") { return }
      #endif
      UserDefaults.standard.set(theme.rawValue, forKey: "theme")
    }
  }
  @Published var page = Page.overview { didSet { query = "" } }
  @Published var panel: Panel?
  @Published var report: Report?
  @Published var trail = [Node]()
  @Published var detail: Node?
  @Published var query = ""
  @Published var selected = Set<String>()
  @Published var pendingDelete: Node?
  @Published var browseExtension: String?
  @Published var summaryScan = false
  @Published var liveVolume: Volume?
  @Published var discovery: Report?
  @Published var discoverySnapshots = [Snapshot]()
  @Published var snapshots = [Snapshot]()
  @Published var receipts = [Receipt]()
  @Published var progress: ProgressInfo?
  @Published var scanning = false
  @Published var working = false
  @Published var warning: String?
  @Published var exclusions = UserDefaults.standard.stringArray(forKey: "exclusions") ?? [] {
    didSet { UserDefaults.standard.set(exclusions, forKey: "exclusions") }
  }
  @Published var keepHistory = UserDefaults.standard.object(forKey: "retain") as? Bool ?? true {
    didSet { UserDefaults.standard.set(keepHistory, forKey: "retain") }
  }
  @Published var deepRoots = Set(UserDefaults.standard.stringArray(forKey: "deepRoots") ?? []) {
    didSet { UserDefaults.standard.set(Array(deepRoots), forKey: "deepRoots") }
  }
  @Published var retained = Set(UserDefaults.standard.stringArray(forKey: "retained") ?? []) {
    didSet {
      UserDefaults.standard.set(Array(retained), forKey: "retained")
      selected = Set(chosen.filter { !$0.overlaps(retained) }.map(\.path))
    }
  }
  @Published var finalGoal = false
  @Published var strategy = Strategy.fewest
  @Published var suggested = Set<String>()
  @Published var duplicates: Comparison?
  var verifiedGroups = [String: [[Node]]]()
  @Published var similar: Comparison?
  @Published var stale = false
  @Published var goal = "25"
  @Published var resultNote = ""
  var capacity: CapacityGoal? {
    guard let report else { return nil }
    return CapacityGoal(
      gb: goal, final: finalGoal, available: liveVolume?.available ?? report.volume.available)
  }
  var active: Node? { trail.last ?? report?.root }
  var chosen: [Node] { report?.candidates.filter { selected.contains($0.path) } ?? [] }
  var sum: Int64 { chosen.reduce(0) { $0 + $1.bytes } }
  var estimate: Int64 { chosen.reduce(0) { $0 + $1.estimate } }
  var disk: Volume? { liveVolume ?? report?.volume }
  func refreshVolume() {
    let url =
      report.map { URL(fileURLWithPath: $0.root.path) }
      ?? FileManager.default.homeDirectoryForCurrentUser
    liveVolume = try? Volume(url)
  }
  func discover() {
    guard panel == nil else { return }
    scan(FileManager.default.homeDirectoryForCurrentUser, overview: true)
  }
  func goBackToDiscovery() {
    guard let discovery, !scanning, !working else { return }
    complete(discovery, after: .overview, returning: true)
  }
  private var task: Task<Void, Never>?
  let history: History?
  init() {
    liveVolume = try? Volume(FileManager.default.homeDirectoryForCurrentUser)
    #if DEBUG
      if CommandLine.arguments.contains("--visual-test") {
        history = nil
        return
      }
    #endif
    do {
      let dir = try FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      ).appendingPathComponent("DiskAtlas")
      history = try History(directory: dir)
    } catch {
      history = nil
      warning = "本机记录不可用，已停用清理。" + error.localizedDescription
    }
    loadReceipts()
  }
  func loadReceipts() {
    do { receipts = try history?.receipts() ?? [] } catch { warning = error.localizedDescription }
  }
  func selectFolder(exclude: Bool = false) {
    guard !working && !scanning else { return }
    let p = NSOpenPanel()
    p.canChooseDirectories = true
    p.canChooseFiles = false
    p.prompt = exclude ? "添加排除目录" : "只读扫描"
    p.message = exclude ? "这个目录在下次扫描时将被跳过" : "仅分析所选目录。可在设置中排除子目录。"
    guard p.runModal() == .OK, let url = p.url else { return }
    if exclude {
      if let path = try? physicalPath(url.path), !exclusions.contains(path) {
        exclusions.append(path)
        invalidate()
      }
    } else {
      scan(url)
    }
  }
  func invalidate() {
    discovery = nil
    discoverySnapshots = []
    stale = report != nil
    selected.removeAll()
  }
  func scan(_ url: URL, after: Page = .overview, overview: Bool = false) {
    guard !working && !scanning else { return }
    summaryScan = overview
    scanning = true
    progress = nil
    panel = nil
    selected.removeAll()
    suggested.removeAll()
    let omit = exclusions
    task = Task.detached(priority: .userInitiated) { [weak self] in
      do {
        let r = try Scanner.scan(url, excluding: omit, overview: overview) { [weak self] info in
          Task { @MainActor in self?.progress = info }
        }
        try Task.checkCancellation()
        await self?.complete(r, after: after)
      } catch { await self?.failed(error) }
    }
  }
  func cancel() { task?.cancel() }
  func failed(_ error: Error) {
    scanning = false
    task = nil
    progress = nil
    if !(error is CancellationError) { warning = error.localizedDescription }
  }
  func complete(_ r: Report, after: Page, returning: Bool = false) {
    scanning = false
    task = nil
    progress = nil
    trail = []
    selected = []
    report = r
    liveVolume = r.volume
    refreshVolume()
    browseExtension = nil
    duplicates = nil
    verifiedGroups.removeAll()
    similar = nil
    stale = false
    detail = nil
    page = after
    snapshots = []
    if returning {
      if keepHistory { snapshots = discoverySnapshots }
      return
    }
    if keepHistory {
      do {
        let deep = !r.overview && deepRoots.contains(r.root.path)
        let defaults = UserDefaults.standard
        try history?.store(
          Snapshot(r, deep: deep), days: defaults.object(forKey: "days") as? Int ?? 30,
          megabytes: defaults.object(forKey: "cap") as? Int ?? 64)
        snapshots = try history?.snapshots(for: r, deep: deep) ?? []
      } catch { warning = error.localizedDescription }
    }
    if r.overview {
      discovery = r
      discoverySnapshots = snapshots
    }
  }
  func open(_ node: Node) {
    if node.isDirectory {
      trail.append(node)
      query = ""
    } else {
      inspect(node)
    }
  }
  func inspect(_ n: Node) {
    detail = n
    panel = .detail
  }
  func show(_ node: Node) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: node.path)])
  }
  func canDelete(_ node: Node) -> Bool {
    guard let report, let _ = history, !report.overview, !stale, !working,
      node.path != report.root.path, node.path.hasPrefix(report.root.path == "/" ? "/" : report.root.path + "/"),
      !node.overlaps(retained) else { return false }
    return node.canMoveToTrash
  }
  func requestDelete(_ node: Node) {
    guard canDelete(node) else {
      warning = "此项目包含受保护、共享或未完整读取的内容，请重新扫描或在 Finder 中核对。"
      return
    }
    pendingDelete = node
  }
  func trash(_ node: Node) {
    guard let report, let history, !working, !scanning, !stale else { return }
    do {
      let plan = try TrashPlan(report: report, items: [node])
      working = true
      pendingDelete = nil
      Task {
        do {
          let results = try await Task.detached { try plan.execute(history: history) }.value
          let moved = results.filter { $0.state == .moved }.count
          resultNote = moved == 1 ? "已移入废纸篓，仍占用磁盘空间。可在操作记录中恢复。" : "项目未移动，请查看操作记录。"
        } catch { warning = error.localizedDescription }
        finishOperation()
      }
    } catch {
      pendingDelete = nil
      warning = error.localizedDescription
    }
  }
  func toggle(_ n: Node) {
    if selected.contains(n.path) {
      selected.remove(n.path)
      suggested.remove(n.path)
    } else if !n.overlaps(retained) {
      selected.insert(n.path)
    }
  }
  func clear() {
    do {
      try history?.clearSnapshots()
      discoverySnapshots = []
      snapshots = []
    } catch { warning = error.localizedDescription }
  }
  func move() {
    guard let report, let history, !working, !stale else { return }
    do {
      let plan = try TrashPlan(
        report: report, selected: selected, target: capacity?.target,
        retained: retained, duplicates: verifiedGroups.values.flatMap { $0 })
      working = true
      panel = nil
      Task {
        do {
          let results = try await Task.detached { try plan.execute(history: history) }.value
          let count = results.filter { $0.state == .moved }.count
          resultNote = "已移入废纸篓 \(count) 项，未完成 \(results.count-count) 项。废纸篓仍占用磁盘空间。"
        } catch { warning = error.localizedDescription }
        finishOperation()
      }
    } catch {
      panel = nil
      warning = error.localizedDescription
    }
  }
  func restore(_ receipt: Receipt) {
    guard let history, !working else { return }
    working = true
    Task {
      do {
        try await Task.detached { try TrashPlan.restore(receipt.id, history: history) }.value
        resultNote = "已恢复到原位置。"
      } catch { warning = error.localizedDescription }
      finishOperation()
    }
  }
  func perform(
    label: String, state: Receipt.State, item: Node? = nil,
    operation: @escaping @Sendable () throws -> String
  ) {
    guard let r = report, let history, !working, !scanning else { return }
    working = true
    panel = nil
    Task {
      do {
        try await Task.detached {
          try history.record(
            root: r.root, item: item ?? r.root, label: label, state: state,
            operation: operation)
        }.value
        resultNote = "已完成操作，可在下方复测可用空间。"
      } catch {
        resultNote = error.localizedDescription
        warning = resultNote
      }
      working = false
      loadReceipts()
      invalidate()
      refreshVolume()
      page = .history
    }
  }
  func finishOperation() {
    working = false
    loadReceipts()
    invalidate()
    page = .history
    if let r = report { scan(URL(fileURLWithPath: r.root.path), after: .history) }
  }
}

@main @MainActor final class Lifecycle: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let a = Atlas()
  var window: NSWindow!
  var status: NSStatusItem?
  private var monitor: Timer?
  private var tracking: Task<Void, Never>?
  private var lastCheck = Date.distantPast
  private var trackingPath = ""
  private var growth = ""
  private var watchPath: String { UserDefaults.standard.string(forKey: "watchRoot") ?? "" }
  private var watched: Volume? {
    guard !watchPath.isEmpty else { return nil }
    let url = URL(fileURLWithPath: watchPath)
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: watchPath),
      (attrs[.systemNumber] as? NSNumber)?.intValue
        == UserDefaults.standard.integer(forKey: "watchDevice")
    else { return nil }
    return try? Volume(url)
  }
  private func checkGrowth() {
    let path = watchPath
    let defaults = UserDefaults.standard
    guard defaults.bool(forKey: "statusItem"), defaults.bool(forKey: "trackGrowth"),
      a.keepHistory, !path.isEmpty, let history = a.history
    else {
      stopGrowth()
      return
    }
    if trackingPath != path {
      stopGrowth()
      trackingPath = path
    }
    guard tracking == nil, Date().timeIntervalSince(lastCheck) >= 1800, watched != nil,
      !a.scanning, !a.working
    else { return }
    lastCheck = Date()
    let omit = a.exclusions
    let work = Task.detached(priority: .background) {
      try Scanner.scan(URL(fileURLWithPath: path), excluding: omit, overview: true)
    }
    tracking = Task {
      defer { if !Task.isCancelled { tracking = nil } }
      do {
        let r = try await withTaskCancellationHandler(
          operation: { try await work.value },
          onCancel: { work.cancel() })
        try Task.checkCancellation()
        guard a.keepHistory, a.exclusions == omit, watchPath == path,
          defaults.bool(forKey: "trackGrowth"), defaults.bool(forKey: "statusItem"),
          Int(r.root.identity.device) == defaults.integer(forKey: "watchDevice")
        else { return }
        let now = Snapshot(r)
        let old = try history.snapshots(for: r).first
        try history.store(
          now, days: defaults.object(forKey: "days") as? Int ?? 30,
          megabytes: defaults.object(forKey: "cap") as? Int ?? 64)
        if let old {
          if let largest = now.changes(since: old).first(where: { $0.change > 0 }) {
            growth = "增长最多 · " + largest.name + " +" + sizeText(largest.change)
          } else {
            growth = "可比较项目中未发现增长"
          }
          if now.partial || old.partial { growth += "（部分覆盖）" }
        } else {
          growth = "已记录增长基线"
        }
      } catch { if !Task.isCancelled { growth = "目录统计暂不可用" } }
    }
  }
  private func stopGrowth() {
    tracking?.cancel()
    tracking = nil
    trackingPath = ""
    lastCheck = .distantPast
    growth = ""
  }
  @objc func checkWatch() {
    checkGrowth()
    let gb = UserDefaults.standard.object(forKey: "watchGB") as? Int ?? 20
    let low = watched.map { $0.available < Int64(max(1, min(500, gb))) * 1_000_000_000 } ?? false
    status?.button?.title = low ? " 空间不足" : ""
    status?.button?.toolTip = low ? "可用空间低于 \(gb) GB" : "Disk Atlas"
  }
  @objc func scanWatched() {
    guard watched != nil, a.panel == nil else { return }
    show()
    a.scan(URL(fileURLWithPath: watchPath))
  }
  static func main() {
    let app = NSApplication.shared
    let delegate = Lifecycle()
    app.setActivationPolicy(.regular)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationDidFinishLaunching(_ n: Notification) {
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1180, height: 800),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    window.title = "Disk Atlas"
    applyAppearance()
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
      rootView: Workspace().environmentObject(a).frame(minWidth: 960, minHeight: 690))
    window.setContentSize(NSSize(width: 1180, height: 800))
    window.center()
    window.setFrameAutosaveName("DiskAtlasWindow")
    let menu = NSMenu()
    func submenu(_ name: String) -> NSMenu {
      let child = NSMenu(title: name)
      menu.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = child
      return child
    }
    let app = submenu("Disk Atlas")
    app.addItem(withTitle: "关于 Disk Atlas", action: #selector(about), keyEquivalent: "")
    app.addItem(withTitle: "检查更新…", action: #selector(checkUpdates), keyEquivalent: "")
    app.addItem(.separator())
    app.addItem(withTitle: "偏好设置…", action: #selector(settings), keyEquivalent: ",")
    app.addItem(.separator())
    app.addItem(
      withTitle: "隐藏 Disk Atlas", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: "退出 Disk Atlas", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
    )
    let file = submenu("文件")
    file.addItem(withTitle: "分析主目录", action: #selector(discover), keyEquivalent: "d")
    file.addItem(withTitle: "选择文件夹…", action: #selector(choose), keyEquivalent: "o")
    file.addItem(withTitle: "重新扫描", action: #selector(refresh), keyEquivalent: "r")
    file.addItem(
      withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let edit = submenu("编辑")
    for (title, act, key) in [
      ("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"),
      ("全选", "selectAll:", "a"),
    ] { edit.addItem(withTitle: title, action: Selector(act), keyEquivalent: key) }
    let win = submenu("窗口")
    win.addItem(withTitle: "显示 Disk Atlas", action: #selector(show), keyEquivalent: "1")
    win.addItem(
      withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    NSApp.mainMenu = menu
    NotificationCenter.default.addObserver(
      self, selector: #selector(updateStatus), name: UserDefaults.didChangeNotification, object: nil
    )
    updateStatus()
    show()
    if Bundle.main.bundleIdentifier == "io.github.JasonYZzz.DiskAtlas" {
      UNUserNotificationCenter.current().delegate = self
      a.updates.schedule()
    }
    startPreview(a)
  }
  func applyAppearance() {
    window?.appearance = NSAppearance(named: a.theme.dark ? .darkAqua : .aqua)
  }
  @objc func updateStatus() {
    applyAppearance()
    if UserDefaults.standard.bool(forKey: "statusItem") {
      if watchPath.isEmpty {
        stopGrowth()
        monitor?.invalidate()
        monitor = nil
      } else if monitor == nil {
        monitor = Timer.scheduledTimer(
          timeInterval: 60, target: self, selector: #selector(checkWatch), userInfo: nil,
          repeats: true)
      }
      guard status == nil else {
        checkWatch()
        return
      }
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      item.button?.image = NSImage(
        systemSymbolName: "chart.pie.fill", accessibilityDescription: "Disk Atlas")
      let menu = NSMenu()
      menu.delegate = self
      item.menu = menu
      status = item
      checkWatch()
    } else if let item = status {
      stopGrowth()
      monitor?.invalidate()
      monitor = nil
      NSStatusBar.system.removeStatusItem(item)
      status = nil
    }
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    if let d = try? Volume(FileManager.default.homeDirectoryForCurrentUser) {
      menu.addItem(withTitle: "本机可用 " + sizeText(d.available), action: nil, keyEquivalent: "")
    }
    if let volume = watched {
      if !growth.isEmpty { menu.addItem(withTitle: growth, action: nil, keyEquivalent: "") }
      menu.addItem(
        withTitle: volume.name + " 可用 " + sizeText(volume.available), action: nil, keyEquivalent: ""
      )
      menu.addItem(
        withTitle: "扫描监测目录 · " + (watchPath as NSString).lastPathComponent,
        action: #selector(scanWatched), keyEquivalent: "")
    } else if !watchPath.isEmpty {
      menu.addItem(withTitle: "监测卷不可用", action: nil, keyEquivalent: "")
    }
    menu.addItem(withTitle: "打开 Disk Atlas", action: #selector(show), keyEquivalent: "")
    menu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
  }
  @objc func show() {
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  @objc func choose() {
    guard a.panel == nil else { return }
    show()
    a.selectFolder()
  }
  func applicationDidBecomeActive(_ notification: Notification) { a.refreshVolume() }
  @objc func discover() { a.discover() }
  @objc func refresh() {
    if let r = a.report, a.panel == nil {
      a.scan(URL(fileURLWithPath: r.root.path), after: a.page, overview: r.overview)
    } else {
      a.refreshVolume()
    }
  }
  @objc func about() {
    guard a.panel == nil || a.panel == .settings || a.panel == .about else { return }
    show()
    a.panel = .about
  }
  @objc func checkUpdates() {
    about()
    if a.panel == .about { a.updates.check(manual: true) }
  }
  @objc func settings() {
    guard !a.scanning && !a.working && a.panel == nil else { return }
    show()
    a.panel = .settings
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    status == nil
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    a.working ? .terminateCancel : .terminateNow
  }
}
