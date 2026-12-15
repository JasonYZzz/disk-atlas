import AtlasCore
import SwiftUI

@MainActor func startPreview(_ a: Atlas) {
  #if DEBUG
    let args = CommandLine.arguments

    guard args.count == 4, args[1] == "--visual-test" else { return }
    Task { @MainActor in
      do {
        let r = try Scanner.scan(URL(fileURLWithPath: args[2]))
        a.report = r
        let old = a.theme
        for i in 0...7 {
          a.theme = [Theme.orbit, .mac, .pixel, .orbit, .orbit, .orbit, .orbit, .orbit][i]
          a.page =
            [Page.overview, .overview, .overview, .browse, .clean, .changes, .history, .overview][i]
          if i == 7 { a.report = nil }
          try await Task.sleep(for: .milliseconds(350))
          guard let window = NSApp.windows.first(where: { $0.title == "Disk Atlas" }),
            let v = window.contentView
          else { throw AtlasError.invalid("无法取得窗口") }
          window.setContentSize(NSSize(width: i == 1 ? 994 : 1190, height: i == 1 ? 694 : 812))
          try await Task.sleep(for: .milliseconds(160))
          v.displayIfNeeded()
          guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else {
            throw AtlasError.invalid("无法渲染窗口")
          }
          v.cacheDisplay(in: v.bounds, to: rep)
          try rep.representation(using: .png, properties: [:])?.write(
            to: URL(fileURLWithPath: args[3]).appendingPathComponent("\(i).png"))
        }
        a.theme = old
        NSApp.terminate(nil)
      } catch {
        print(error)
        exit(1)
      }
    }
  #endif
}
