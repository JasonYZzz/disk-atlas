import Foundation
import Testing

@testable import AtlasCore

@Test func goalModesAndInvalidNumbers() throws {
  let free: Int64 = 15_000_000_000
  #expect(CapacityGoal(gb: "40", final: true, available: free)?.required == 25_000_000_000)
  #expect(CapacityGoal(gb: "10", final: true, available: free)?.required == 0)
  #expect(CapacityGoal(gb: "25", final: false, available: free)?.target == 40_000_000_000)
  for n in ["nan", "inf", "0", "-3", "1e60", ""] {
    #expect(CapacityGoal(gb: n, final: false, available: free) == nil)
  }
}

@Test func retainedProjectsAndAlternativePlans() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.project("A", blocks: 80)
  try f.project("B", blocks: 30)
  try f.project("C", blocks: 20)
  let r = try f.scan()
  let goal = r.rebuild.suffix(2).reduce(Int64(0)) { $0 + $1.bytes }
  #expect(Planner.propose(r, goal: goal).count == 1)
  #expect(Planner.propose(r, goal: goal, strategy: .closest).count == 2)
  let first = try #require(r.rebuild.first)
  let retained: Set = [first.owner]
  #expect(Planner.propose(r, goal: goal, retained: retained).count == 2)
  #expect(throws: AtlasError.self) {
    try TrashPlan(report: r, selected: [first.path], retained: retained)
  }
  let paths = Set([first.path, first.path])
  let plan = try TrashPlan(report: r, selected: paths, target: goal)
  let entries = try plan.execute(history: f.db, move: f.move)
  #expect(entries.count == 1)
  let receipt = try #require(entries.first)
  #expect(receipt.measurement?.target == goal)
  #expect(receipt.measurement?.after != nil)
  let batch = try #require(receipt.batch)
  try f.fm.moveItem(at: f.scope, to: f.root.appendingPathComponent("renamed"))
  try f.db.remeasure(batch)
  #expect(try f.db.receipts().first?.measurement?.after == nil)
}

@Test func fullTreeSearchAndRedaction() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  for i in 0..<205 { try f.file("samples/\(i).mp4", blocks: 3) }
  let file = try f.file("secret-name/clip.mov", blocks: 1)
  let r = try f.scan()
  #expect(!r.largest.contains { $0.path == file.path })
  var filter = SearchFilter()
  filter.days = 30
  filter.kind = .video
  filter.risk = .review
  filter.minMB = "0.001"
  filter.text = "secret-name/"
  let restored = try JSONDecoder().decode(SearchFilter.self, from: JSONEncoder().encode(filter))
  #expect(try restored.results(r).map(\.path) == [file.path])
  filter.minMB = "-1"
  #expect(throws: AtlasError.self) { try filter.results(r) }
  let summary = String(decoding: try r.summary(goal: nil), as: UTF8.self)
  #expect(!summary.contains("secret-name"))
  #expect(!summary.contains(f.root.path))
  #expect(summary.contains("partial"))
  #expect(summary.contains("reason"))
}

@Test func deepHistoryHasSeparateScopeAndHandlesPartialScans() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.file("A/B/keep.zip")
  let original = try f.scan()
  let old = Snapshot(original, deep: true)
  try f.db.store(old)
  try f.file("A/B/new.mov")
  let current = try f.scan()
  #expect(try f.db.snapshots(for: current).isEmpty)
  #expect(try f.db.snapshots(for: current, deep: true).count == 1)
  let delta = Snapshot(current, deep: true).changes(since: old, root: current.root.path)
  #expect(delta.contains { $0.name == "A/B/new.mov" && $0.currentPath != nil })
  let missing = f.scope.appendingPathComponent("A/B/keep.zip")
  try f.fm.removeItem(at: missing)
  try f.fm.createSymbolicLink(at: missing, withDestinationURL: f.bin)
  let partial = Snapshot(try f.scan(), deep: true)
  #expect(partial.partial)
  #expect(!partial.changes(since: old).contains { $0.name == "A/B/keep.zip" })
}

@Test func compareBytesAndKeepOneCopy() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let a = try f.file("a.mov", blocks: 70)
  let b = try f.file("b.mov", blocks: 70)
  let c = try f.file("c.mov", blocks: 70)
  try Data(repeating: 1, count: 70 * 4096).write(to: c)
  try f.age(c)
  let r = try f.scan()
  let result = try Comparison.find(in: r.root)
  #expect(result.groups.count == 1)
  let group = try #require(result.groups.first)
  #expect(Set(group.map(\.path)) == Set([a.path, b.path]))
  #expect(throws: AtlasError.self) {
    try TrashPlan(report: r, selected: [a.path, b.path], duplicates: result.groups)
  }
  _ = try TrashPlan(report: r, selected: [a.path], duplicates: result.groups)
  try f.fm.removeItem(at: b)
  #expect(throws: AtlasError.self) {
    try TrashPlan(report: r, selected: [a.path], duplicates: result.groups)
  }
}

@Test func comparisonSkipsSharedAndChangedFiles() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let file = try f.file("a.zip")
  try f.fm.linkItem(at: file, to: f.scope.appendingPathComponent("link.zip"))
  let other = try f.file("b.zip")
  try f.file("c.zip")
  let r = try f.scan()
  try f.fm.removeItem(at: other)
  try f.fm.createSymbolicLink(at: other, withDestinationURL: file)
  let result = try Comparison.find(in: r.root)
  #expect(result.groups.isEmpty)
  #expect(result.skipped >= 2)
}

@Test func imageComparisonDoesNotSelectFiles() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let png = try #require(
    Data(
      base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    ))
  for name in ["one.png", "two.png"] { try png.write(to: f.scope.appendingPathComponent(name)) }
  let r = try f.scan()
  #expect(try Comparison.find(in: r.root, images: true).groups.count == 1)
  #expect(r.candidates.isEmpty)
}

@Test func expiredPlanCannotMove() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let file = try f.file("old.zip")
  let r = try f.scan()
  let old = Report(
    root: r.root, volume: r.volume, date: Date().addingTimeInterval(-901), categories: r.categories,
    candidates: r.candidates, largest: r.largest, warnings: r.warnings, skipped: r.skipped,
    exclusions: r.exclusions)
  let plan = try TrashPlan(report: old, selected: [file.path])
  #expect(throws: AtlasError.self) { try plan.execute(history: f.db, move: f.move) }
  #expect(f.fm.fileExists(atPath: file.path))
  #expect(try f.db.receipts().isEmpty)
}

@Test func protectedCopyChangesAfterReview() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let a = try f.file("1.mov")
  let b = try f.file("2.mov")
  let r = try f.scan()
  let groups = try Comparison.find(in: r.root).groups
  let plan = try TrashPlan(report: r, selected: [a.path], duplicates: groups)
  try f.fm.removeItem(at: b)
  let items = try plan.execute(history: f.db, move: f.move)
  #expect(items.first?.state == .failed)
  #expect(f.fm.fileExists(atPath: a.path))
}

@Test func readLegacyOperationAndSnapshot() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let file = try f.file("old.zip")
  let report = try f.scan()
  let entry = try #require(
    TrashPlan(report: report, selected: [file.path]).execute(history: f.db, move: f.move).first)
  func legacy<T: Codable>(_ value: T) throws -> T {
    var json = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    for key in ["batch", "measurement", "deep"] { json.removeValue(forKey: key) }
    return try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: json))
  }
  let old = try legacy(entry)
  #expect(old.measurement == nil && old.batch == nil)
  #expect(try legacy(Snapshot(report)).entries.count == 1)
  try f.db.save(old)
  try TrashPlan.restore(old.id, history: f.db)
  #expect(f.fm.fileExists(atPath: file.path))
}

@Test func batchPreservesMixedOutcomes() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let file = try f.file("old.zip")
  try f.file("second.dmg")
  let r = try f.scan()
  let plan = try TrashPlan(report: r, selected: Set(r.candidates.map(\.path)))
  try f.fm.removeItem(at: file)
  let rows = try plan.execute(history: f.db, move: f.move)
  #expect(Set(rows.compactMap(\.batch)).count == 1)
  #expect(rows.contains { $0.state == .moved })
  #expect(rows.contains { $0.state == .failed })
  #expect(rows.allSatisfy { $0.measurement?.checked != nil })
}
