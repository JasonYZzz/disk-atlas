import AtlasCore
import SwiftUI

@MainActor func startPreview(_ a: Atlas) {
  #if DEBUG
    let args = CommandLine.arguments

    guard args.count == 4, args[1] == "--visual-test" else { return }
    Task { @MainActor in
      do {
        let r = try Scanner.scan(URL(fileURLWithPath: args[2]))
        let discovery = try Scanner.scan(URL(fileURLWithPath: args[2]), overview: true)
        a.receipts = []
        let old = a.theme
        let frames: [(Theme, Page?, Bool)] = [
          (.orbit, .overview, false), (.mac, .overview, true), (.console, .overview, false),
          (.orbit, .browse, false), (.orbit, .clean, false), (.orbit, .changes, false),
          (.orbit, .history, false), (.orbit, nil, false), (.eclipse, .overview, false),
          (.console, nil, false), (.eclipse, nil, false), (.console, .overview, true),
          (.eclipse, .overview, true), (.console, .clean, true), (.eclipse, .browse, true),
          (.console, nil, true), (.eclipse, nil, true), (.mac, .clean, true), (.mac, .browse, true),
          (.eclipse, .changes, true), (.mac, .changes, true), (.mac, .overview, false),
          (.crystal, .overview, false), (.crystal, .overview, true), (.crystal, nil, false),
          (.crystal, nil, true), (.crystal, .browse, true), (.crystal, .clean, true),
          (.crystal, .changes, true), (.crystal, .history, true),
          (.orbit, .overview, true), (.mac, .overview, true), (.orbit, .clean, true),
        ]
        for (i, frame) in frames.enumerated() {
          let (theme, page, compact) = frame
          a.theme = theme
          a.page = page ?? .overview
          a.report = page == nil ? nil : ((30...31).contains(i) ? discovery : r)
          try await Task.sleep(for: .milliseconds(350))
          guard let window = NSApp.windows.first(where: { $0.title == "Disk Atlas" }),
            let v = window.contentView
          else { throw AtlasError.invalid("无法取得窗口") }
          window.setContentSize(NSSize(width: compact ? 960 : 1190, height: compact ? 690 : 812))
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
        a.report = r
        a.selected = Set(r.candidates.prefix(3).map(\.path))
        for (i, panel) in [Panel.review, .compare, .export, .settings, .types, .maintenance, .about]
          .enumerated()
        {
          a.panel = panel
          try await Task.sleep(for: .milliseconds(500))
          guard let window = NSApp.windows.first(where: { $0.title == "Disk Atlas" }),
            let v = window.attachedSheet?.contentView,
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)
          else { throw AtlasError.invalid("无法取得面板") }
          v.cacheDisplay(in: v.bounds, to: rep)
          try rep.representation(using: .png, properties: [:])?.write(
            to: URL(fileURLWithPath: args[3]).appendingPathComponent("panel-\(i).png"))
          a.panel = nil
          try await Task.sleep(for: .milliseconds(400))
        }
        NSApp.terminate(nil)
      } catch {
        print(error)
        exit(1)
      }
    }
  #endif
}
