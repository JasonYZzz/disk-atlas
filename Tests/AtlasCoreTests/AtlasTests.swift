import Foundation
import Testing

@testable import AtlasCore

struct Fixture {
  let root: URL
  let scope: URL
  let bin: URL
  let db: History
  let fm = FileManager.default
  init() throws {
    root = URL(fileURLWithPath: try physicalPath(FileManager.default.temporaryDirectory.path))
      .appendingPathComponent(UUID().uuidString)
    scope = root.appendingPathComponent("Scope")
    bin = root.appendingPathComponent("Bin")
    for u in [scope, bin] { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
    db = try History(directory: root.appendingPathComponent("database"))
  }
  @discardableResult func file(_ name: String, blocks: Int = 2) throws -> URL {
    let url = scope.appendingPathComponent(name)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 42, count: 4096 * blocks).write(to: url)
    try age(url)
    return url
  }
  func age(_ url: URL) throws {
    try fm.setAttributes(
      [.modificationDate: Date(timeIntervalSinceNow: -90 * 86400)], ofItemAtPath: url.path)
  }
  func cleanup() { try? fm.removeItem(at: root) }
  func scan() throws -> Report { try Scanner.scan(scope) }
  func move(_ u: URL) throws -> URL? {
    let dest = bin.appendingPathComponent(u.lastPathComponent)
    try fm.moveItem(at: u, to: dest)
    return dest
  }
  func project(_ name: String, blocks: Int) throws {
    try file(name + "/package.json")
    try file(name + "/.next/BUILD_ID")
    let artifact = try file(name + "/.next/server/index.js", blocks: blocks)
    try age(artifact.deletingLastPathComponent())
    try age(artifact.deletingLastPathComponent().deletingLastPathComponent())
  }
}
@Test func linksExclusionsAndProtection() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let a = try f.file("a.dmg")
  try f.fm.linkItem(at: a, to: f.scope.appendingPathComponent("b.dmg"))
  try f.fm.createSymbolicLink(
    at: f.scope.appendingPathComponent("loop"), withDestinationURL: f.scope)
  try f.file(".ssh/secret.zip")
  try f.file("Photos.photoslibrary/data.mov")
  let omit = try f.file("other.zip")
  let report = try Scanner.scan(f.scope, excluding: [omit.path])
  #expect(report.root.logical == 3 * 8192)
  #expect(report.root.files == 4)
  #expect(report.skipped == 2)
  #expect(report.candidates.isEmpty)
  #expect(throws: AtlasError.self) { try TrashPlan(report: report, selected: [a.path]) }
}
@Test func validateRebuildAndGoal() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.project("A", blocks: 64)
  try f.project("B", blocks: 32)
  try f.project("C", blocks: 16)
  try f.file("untagged/.next/BUILD_ID")
  let r = try f.scan()
  #expect(r.rebuild.count == 3)
  let goal = r.rebuild.suffix(2).reduce(Int64(0)) { $0 + $1.bytes }
  #expect(Planner.propose(r, goal: goal).count == 1)
  #expect(Planner.propose(r, goal: r.root.bytes * 2).count == 3)
  #expect(Planner.propose(r, goal: 0).isEmpty)
  let plan = try TrashPlan(report: r, selected: Set(r.rebuild.map(\.path)))
  try f.file("A/.next/server/new.js")
  let receipts = try plan.execute(history: f.db, move: f.move)
  #expect(receipts.first?.state == .failed)
  #expect(receipts.filter { $0.state == .moved }.count == 1)
}
@Test func replaceAndRestoreConflict() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let source = try f.file("旧电影 🌅.mov")
  let r = try f.scan()
  let plan = try TrashPlan(report: r, selected: [source.path])
  let moved = try #require(plan.execute(history: f.db, move: f.move).first)
  #expect(moved.state == .moved)
  try f.file(source.lastPathComponent, blocks: 1)
  #expect(throws: AtlasError.self) { try TrashPlan.restore(moved.id, history: f.db) }
  #expect(try Data(contentsOf: source).count == 4096)
  try f.fm.removeItem(at: source)
  try TrashPlan.restore(moved.id, history: f.db)
  #expect(try Data(contentsOf: source).count == 8192)
  #expect(try f.db.receipts().first?.state == .restored)
}

@Test func manuallyTrashOrdinaryFileAndFolder() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let file = try f.file("notes.txt")
  try f.file("folder/child.data")
  let report = try f.scan()
  let fileNode = try #require(report.root.find(file.path))
  let folderNode = try #require(report.root.find(f.scope.appendingPathComponent("folder").path))
  #expect(fileNode.risk == .protected)
  #expect(folderNode.risk == .protected)

  let filePlan = try TrashPlan(report: report, items: [fileNode])
  let movedFile = try #require(filePlan.execute(history: f.db, move: f.move).first)
  #expect(movedFile.state == .moved)
  #expect(!f.fm.fileExists(atPath: file.path))

  let folderPlan = try TrashPlan(report: report, items: [folderNode])
  let movedFolder = try #require(folderPlan.execute(history: f.db, move: f.move).first)
  #expect(movedFolder.state == .moved)
  #expect(!f.fm.fileExists(atPath: folderNode.path))
}

@Test func manualTrashRejectsRootProtectedAndOverlappingItems() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.file("folder/child.data")
  try f.file(".ssh/secret.txt")
  let report = try f.scan()
  let folder = try #require(report.root.find(f.scope.appendingPathComponent("folder").path))
  let child = try #require(report.root.find(f.scope.appendingPathComponent("folder/child.data").path))
  let secret = try #require(report.root.find(f.scope.appendingPathComponent(".ssh/secret.txt").path))
  #expect(throws: AtlasError.self) { try TrashPlan(report: report, items: [report.root]) }
  #expect(throws: AtlasError.self) { try TrashPlan(report: report, items: [secret]) }
  #expect(throws: AtlasError.self) { try TrashPlan(report: report, items: [folder, child]) }
}

@Test func rejectReplacedFileAndSymlink() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let u = try f.file("old.zip")
  let plan = try TrashPlan(report: f.scan(), selected: [u.path])
  try f.fm.removeItem(at: u)
  try f.fm.createSymbolicLink(at: u, withDestinationURL: f.bin)
  let entries = try plan.execute(history: f.db, move: f.move)
  #expect(entries.first?.state == .failed)
  #expect(try f.fm.contentsOfDirectory(atPath: f.bin.path).isEmpty)
}
@Test func snapshots() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let a = try f.file("one")
  let prior = Snapshot(try f.scan())
  try f.db.store(prior)
  try f.fm.moveItem(at: a, to: f.scope.appendingPathComponent("two"))
  let r = try f.scan()
  #expect(try f.db.snapshots(for: r).count == 1)
  #expect(Snapshot(r).changes(since: prior).first?.label == "原名 one")
  try f.db.clearSnapshots()
  #expect(try f.db.snapshots(for: r).isEmpty)
}
@Test func cancellation() async throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.file("test")
  let t = Task { try Scanner.scan(f.scope) { _ in withUnsafeCurrentTask { $0?.cancel() } } }
  do {
    _ = try await t.value
    Issue.record("扫描应已取消")
  } catch is CancellationError {}
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["ATLAS_TEST_TRASH"] == "1"))
func systemTrashRoundTrip() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let u = try f.file("disk-atlas-integration-" + UUID().uuidString + ".zip")
  let plan = try TrashPlan(report: f.scan(), selected: [u.path])
  let receipt = try #require(plan.execute(history: f.db).first)
  try #require(receipt.state == .moved, Comment(rawValue: receipt.message))
  try TrashPlan.restore(receipt.id, history: f.db)
  #expect(try Data(contentsOf: u) == Data(repeating: 42, count: 8192))
}

@Test func countsAndSubtreeExclusion() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.file("Sub/A.MP4")
  try f.file("Sub/B.swift")
  try f.file("Sheet.xlsx")
  let r = try f.scan()
  #expect(r.categories.count == 3)
  #expect(r.categories.reduce(0) { $0 + $1.bytes } == r.root.bytes)
  let sub = f.scope.appendingPathComponent("Sub")
  #expect(throws: AtlasError.self) { try Scanner.scan(sub, excluding: [f.scope.path]) }
  let pruned = try Scanner.scan(f.scope, excluding: [sub.path])
  #expect(pruned.root.files == 1 && pruned.root.incomplete)
  let link = f.root.appendingPathComponent("alias")
  try f.fm.createSymbolicLink(at: link, withDestinationURL: sub)
  #expect(throws: AtlasError.self) { try Scanner.scan(link) }
}
@Test func failedParentDoesNotAbortBatch() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.file("Gone/first.zip", blocks: 4)
  try f.file("last.zip")
  let r = try f.scan()
  try f.fm.removeItem(at: f.scope.appendingPathComponent("Gone"))
  let p = try TrashPlan(report: r, selected: Set(r.candidates.map(\.path)))
  let receipts = try p.execute(history: f.db, move: f.move)
  #expect(receipts.map(\.state) == [.failed, .moved])
}
@Test func sparseAndRecent() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let large = try f.file("sparse.dmg")
  let handle = try FileHandle(forWritingTo: large)
  try handle.truncate(atOffset: 256 * 1024 * 1024)
  try handle.close()
  let r = try f.scan()
  #expect(r.root.bytes < r.root.logical)
  #expect(r.candidates.isEmpty)
}
