import AtlasCore
import SwiftUI
import UserNotifications

@MainActor final class Updates: ObservableObject {
  static let releases = ReleaseVersion.latestURL
  private static let endpoint = URL(
    string: "https://api.github.com/repos/JasonYZzz/disk-atlas/releases/latest")!
  private let defaults = UserDefaults.standard
  private let session = URLSession(configuration: .ephemeral)
  private var timer: Timer?
  let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
    .flatMap(ReleaseVersion.init)
  let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
  @Published private(set) var checking = false
  @Published private(set) var error: String?
  @Published private(set) var latest: ReleaseVersion?
  @Published private(set) var lastSuccess: Date?
  @Published private var skipped: String?
  @Published var automatic: Bool {
    didSet {
      defaults.set(automatic, forKey: "automaticUpdates")
      schedule()
    }
  }

  init() {
    automatic = defaults.object(forKey: "automaticUpdates") as? Bool ?? true
    skipped = defaults.string(forKey: "skippedUpdate")
    latest = defaults.string(forKey: "latestRelease").flatMap(ReleaseVersion.init)
    lastSuccess = defaults.object(forKey: "lastReleaseCheck") as? Date
  }

  var available: ReleaseVersion? {
    guard let current, let latest, latest > current else { return nil }
    return latest
  }
  var reminder: ReleaseVersion? {
    guard automatic, let available, skipped != available.number else { return nil }
    return available
  }
  func skip() {
    skipped = available?.number
    defaults.set(skipped, forKey: "skippedUpdate")
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["newRelease"])
  }

  func schedule() {
    timer?.invalidate()
    timer = nil
    guard automatic, current != nil else { return }
    check()
    timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.check() }
    }
  }

  func check(manual: Bool = false) {
    guard !checking, current != nil,
      manual || (automatic && ReleaseVersion.checkDue(lastSuccess: lastSuccess))
    else { return }
    checking = true
    error = nil
    Task {
      do {
        let version = try await fetchLatest()
        latest = version
        lastSuccess = Date()
        defaults.set(version.number, forKey: "latestRelease")
        defaults.set(lastSuccess, forKey: "lastReleaseCheck")
      } catch {
        self.error = "暂时无法检查更新，请稍后重试。"
      }
      checking = false
      if error == nil, !manual, let reminder { await notify(reminder) }
    }
  }

  private func fetchLatest() async throws -> ReleaseVersion {
    var request = URLRequest(
      url: Self.endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    request.setValue("Disk-Atlas", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await session.data(for: request)
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200:
      return try ReleaseVersion.published(in: data)
    case 403, 429:
      // Shared networks may exhaust GitHub's anonymous API quota.
      request.url = Self.releases
      request.httpMethod = "HEAD"
      let (_, redirect) = try await session.data(for: request)
      guard (redirect as? HTTPURLResponse)?.statusCode == 200, let url = redirect.url else {
        throw URLError(.badServerResponse)
      }
      return try ReleaseVersion.published(at: url)
    default:
      throw URLError(.badServerResponse)
    }
  }

  private func notify(_ version: ReleaseVersion) async {
    guard defaults.string(forKey: "notifiedRelease") != version.number else { return }
    let center = UNUserNotificationCenter.current()
    // The in-app reminder also works without notification permission.
    guard (try? await center.requestAuthorization(options: [.alert])) == true,
      reminder == version else { return }
    let content = UNMutableNotificationContent()
    content.title = "Disk Atlas \(version.number) 已发布"
    content.body = "点按查看更新内容和下载方式。"
    let request = UNNotificationRequest(identifier: "newRelease", content: content, trigger: nil)
    do {
      try await center.add(request)
      defaults.set(version.number, forKey: "notifiedRelease")
    } catch { return }
  }
}

extension Lifecycle: UNUserNotificationCenterDelegate {
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    // The main window already displays the banner while the app is active.
    [.list]
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
  ) async {
    guard response.notification.request.identifier == "newRelease",
      response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
    await MainActor.run { _ = NSWorkspace.shared.open(Updates.releases) }
  }
}

struct UpdateReminder: View {
  @ObservedObject var updates: Updates
  let theme: Theme

  var body: some View {
    if let version = updates.reminder {
      HStack(spacing: 14) {
        Label("Disk Atlas \(version.number) 已发布", systemImage: "arrow.down.circle")
          .font(.headline)
        Spacer()
        Button("跳过此版本") { updates.skip() }
        Link("查看更新", destination: Updates.releases).foregroundStyle(theme.accent)
      }.padding(12).surface(theme).padding(.top, 10)
    }
  }
}

struct AboutView: View {
  @ObservedObject var updates: Updates
  let theme: Theme

  var body: some View {
    HStack(spacing: 14) {
      Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76, height: 76)
      VStack(alignment: .leading, spacing: 5) {
        Text("Disk Atlas").font(.title.bold())
        if let version = updates.current, let build = updates.build {
          Text("版本 \(version.number)（构建 \(build)）").textSelection(.enabled)
        } else {
          Text("开发版 · 未打包")
        }
      }
      Spacer()
      Link("版本记录 ↗", destination: Updates.releases.deletingLastPathComponent())
        .foregroundStyle(theme.accent)
    }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        if updates.checking {
          ProgressView().controlSize(.small)
          Text("正在检查更新…")
        } else if let error = updates.error {
          Text(error)
        } else if let available = updates.available {
          Text("新版本 \(available.number) 已发布").bold()
          Link("前往下载 ↗", destination: Updates.releases).foregroundStyle(theme.accent)
        } else if updates.current == nil {
          Text("请在安装版中检查更新。")
        } else if updates.latest != nil {
          Text("当前已是最新版本")
        } else {
          Text("尚未检查更新")
        }
        Spacer()
        Button("检查更新") { updates.check(manual: true) }
          .disabled(updates.checking || updates.current == nil)
      }
      if let date = updates.lastSuccess {
        Text("上次成功检查　\(date.formatted(date: .abbreviated, time: .shortened))")
          .font(.caption).foregroundStyle(theme.muted)
      }
      Divider()
      Toggle("自动检查并提醒我有新版本", isOn: $updates.automatic)
        .disabled(updates.current == nil)
      Text("应用运行时每天向 GitHub 查询正式版。检查时不上传文件、路径或扫描结果。允许系统通知后也会在通知中心提醒。")
        .font(.callout).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
    }.padding(16).surface(theme)
  }
}
