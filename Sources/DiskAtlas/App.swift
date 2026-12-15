import AppKit
import AtlasCore
import SwiftUI

enum Theme: String, CaseIterable, Identifiable {
  case orbit = "星图"
  case mac = "macOS"
  case pixel = "像素森林"
  var id: Self { self }
  var dark: Bool { self == .orbit }
  var bg: Color { Color(hex: dark ? 0x0B1014 : self == .mac ? 0xF5F6F9 : 0xF5EFD7) }
  var panel: Color { Color(hex: dark ? 0x151E24 : self == .mac ? 0xffffff : 0xfffbe8) }
  var accent: Color { Color(hex: dark ? 0x7BE8CC : self == .mac ? 0x0075df : 0x286347) }
  var button: Color { self == .pixel ? Color(hex: 0xFFB445) : accent }
  var ink: Color { Color(hex: dark ? 0xF0F5F6 : self == .mac ? 0x202126 : 0x26392E) }
  var muted: Color { Color(hex: dark ? 0x9DAEB8 : self == .mac ? 0x606874 : 0x556349) }
  var line: Color { ink.opacity(self == .pixel ? 0.8 : 0.11) }
  var radius: CGFloat { self == .pixel ? 2 : 14 }
  func swatch(_ index: Int) -> Color {
    let colors: [Int] =
      dark
      ? [0x76EACB, 0x62B5FF, 0xF2BC66, 0xFF8975, 0x9BABC2, 0x81C5B7, 0xEAA9BC, 0x7A94D8]
      : [0x2285E9, 0xE99B36, 0x4BB994, 0xE36870, 0x8194A5, 0x3766CC, 0xB98863, 0x4799AA]
    return Color(hex: colors[index % colors.count])
  }
}
extension Color {
  init(hex: Int) {
    self.init(
      red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
}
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
  case detail, review, settings, coverage
  var id: Self { self }
}
@MainActor final class Atlas: ObservableObject {
  @Published var theme =
    Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .orbit
  { didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") } }
  @Published var page = Page.overview { didSet { query = "" } }
  @Published var panel: Panel?
  @Published var report: Report?
  @Published var trail = [Node]()
  @Published var detail: Node?
  @Published var query = ""
  @Published var selected = Set<String>()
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
  @Published var stale = false
  @Published var goal = "25"
  @Published var resultNote = ""
  var active: Node? { trail.last ?? report?.root }
  var chosen: [Node] { report?.candidates.filter { selected.contains($0.path) } ?? [] }
  var sum: Int64 { chosen.reduce(0) { $0 + $1.bytes } }
  var disk: Volume? { report?.volume ?? initialVolume }
  private let initialVolume = try? Volume(FileManager.default.homeDirectoryForCurrentUser)
  private var task: Task<Void, Never>?
  let history: History?
  init() {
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
    stale = report != nil
    selected.removeAll()
  }
  func scan(_ url: URL, after: Page = .overview) {
    guard !working && !scanning else { return }
    scanning = true
    progress = nil
    panel = nil
    selected.removeAll()
    let omit = exclusions
    task = Task.detached(priority: .userInitiated) { [weak self] in
      do {
        let r = try Scanner.scan(url, excluding: omit) { [weak self] info in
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
  func complete(_ r: Report, after: Page) {
    scanning = false
    task = nil
    progress = nil
    trail = []
    selected = []
    report = r
    stale = false
    detail = nil
    page = after
    snapshots = []
    if keepHistory {
      do {
        try history?.store(Snapshot(r))
        snapshots = try history?.snapshots(for: r) ?? []
      } catch { warning = error.localizedDescription }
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
  func toggle(_ n: Node) {
    if selected.contains(n.path) { selected.remove(n.path) } else { selected.insert(n.path) }
  }
  func clear() {
    do {
      try history?.clearSnapshots()
      snapshots = []
    } catch { warning = error.localizedDescription }
  }
  func move() {
    guard let report, let history, !working, !stale else { return }
    do {
      let plan = try TrashPlan(report: report, selected: selected)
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
    } catch { warning = error.localizedDescription }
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
    app.addItem(withTitle: "偏好设置…", action: #selector(settings), keyEquivalent: ",")
    app.addItem(.separator())
    app.addItem(
      withTitle: "隐藏 Disk Atlas", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: "退出 Disk Atlas", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
    )
    let file = submenu("文件")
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
    startPreview(a)
  }
  func applyAppearance() {
    window?.appearance = NSAppearance(named: a.theme.dark ? .darkAqua : .aqua)
  }
  @objc func updateStatus() {
    applyAppearance()
    if UserDefaults.standard.bool(forKey: "statusItem") {
      guard status == nil else { return }
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
      item.button?.image = NSImage(
        systemSymbolName: "chart.pie.fill", accessibilityDescription: "Disk Atlas")
      let menu = NSMenu()
      menu.delegate = self
      item.menu = menu
      status = item
    } else if let item = status {
      NSStatusBar.system.removeStatusItem(item)
      status = nil
    }
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    if let d = try? Volume(FileManager.default.homeDirectoryForCurrentUser) {
      menu.addItem(withTitle: "本机可用 " + sizeText(d.available), action: nil, keyEquivalent: "")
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
  @objc func refresh() {
    if let r = a.report, a.panel == nil { a.scan(URL(fileURLWithPath: r.root.path)) }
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
