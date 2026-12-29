import Darwin
import Foundation
import Testing

@testable import AtlasCore

@Test func overviewRetainsOnlyRootEntriesAndBoundedHotspots() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  for i in 0..<35 { try f.file("work/.review/pass\(i)/mesh.bin", blocks: i + 1) }
  let shared = try f.file("work/one.zip")
  try f.fm.linkItem(at: shared, to: f.scope.appendingPathComponent("work/two.zip"))
  try f.file("other.mov")
  let omitted = try f.file("excluded/unread.dat")
  try f.fm.createSymbolicLink(at: f.scope.appendingPathComponent("link"), withDestinationURL: f.bin)
  let full = try Scanner.scan(f.scope, excluding: [omitted.path])
  let quick = try Scanner.scan(f.scope, excluding: [omitted.path], overview: true)
  #expect(quick.root.bytes == full.root.bytes)
  #expect(quick.root.files == full.root.files)
  #expect(quick.root.logical == full.root.logical)
  #expect(quick.root.children.allSatisfy { $0.children.isEmpty })
  #expect(quick.candidates.isEmpty && quick.hotspots.count == 32)
  #expect(quick.hotspots.first?.name == ".review")
  #expect(quick.root.privateBytes == nil)
  #expect(quick.scope != full.scope)
  #expect(quick.omissions == ["已排除": 1, "链接或特殊文件": 1])
  let text = String(decoding: try quick.summary(goal: nil), as: UTF8.self)
  #expect(!text.contains(".review") && !text.contains(f.root.path))
}

@Test func extensionRankingAndScopedSearch() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let u = try f.file("A/run/asset.BIN", blocks: 6)
  try f.file("B/asset.bin")
  try f.file("A/test.safetensors")
  try f.file("A/model.glb")
  let report = try f.scan()
  let folder = try #require(report.root.children.first { $0.name == "A" })
  #expect(try report.root.extensionsBySize().first?.count == 2)
  #expect(try folder.extensionsBySize().first?.id == "bin")
  #expect(Set(report.categories.map(\.category)) == [.binary, .machineLearning, .model])
  var filter = SearchFilter()
  filter.fileExtension = "bin"
  #expect(try filter.results(report, within: folder).map(\.path) == [u.path])
  #expect(!String(decoding: try report.summary(goal: nil), as: UTF8.self).contains("safetensors"))
}

@Test func privateBytesDrivePlanningAndJSON() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.project("Normal", blocks: 8)
  try f.project("Cloned", blocks: 1)
  let original = try f.file("source.bin", blocks: 128)
  let folder = f.scope.appendingPathComponent("Cloned/.next/server")
  let clone = folder.appendingPathComponent("asset.bin")
  try #require(clonefile(original.path, clone.path, 0) == 0)
  try f.age(folder)
  let report = try f.scan()
  let file = try #require(report.root.find(clone.path))
  #expect(file.privateBytes == 0 && file.bytes > 0)
  let normal = try #require(report.rebuild.first { $0.owner.hasSuffix("Normal") })
  for strategy in Strategy.allCases {
    let plan = Planner.propose(report, goal: normal.estimate, strategy: strategy)
    #expect(plan.map(\.path) == [normal.path])
  }
  let goal = try #require(CapacityGoal(gb: "1", final: false, available: 0))
  let json = try #require(
    JSONSerialization.jsonObject(with: report.summary(goal: goal)) as? [String: Any])
  let amount = try #require(json["plannedBytes"] as? Int64)
  #expect(amount == report.rebuild.reduce(0) { $0 + $1.estimate })
  #expect(amount < (json["plannedAllocatedBytes"] as? Int64 ?? 0))
  #expect(json["shortfallBytes"] as? Int64 == goal.required - amount)
}

@Test func sharePreservesFilesAndSeparatesFutureWrites() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let u = try f.file("A.bin", blocks: 64)
  let v = try f.file("B.bin", blocks: 64)
  let report = try f.scan()
  let a = try #require(report.root.find(u.path))
  let b = try #require(report.root.find(v.path))
  #expect(throws: AtlasError.self) {
    try CloneSharing.share(copy: a, keeping: b, scannedAt: report.date, retained: [u.path])
  }
  #expect(throws: AtlasError.self) {
    try CloneSharing.share(copy: a, keeping: b, scannedAt: Date().addingTimeInterval(-901))
  }
  try f.db.record(root: report.root, item: a, label: a.path, state: .shared) {
    try CloneSharing.share(copy: a, keeping: b, scannedAt: report.date)
    return "已共享"
  }
  let receipt = try #require(try f.db.receipts().first)
  #expect(receipt.state == .shared && receipt.measurement?.checked != nil)
  #expect(throws: AtlasError.self) { try TrashPlan.restore(receipt.id, history: f.db) }
  let fresh = try f.scan()
  let copy = try #require(fresh.root.find(u.path))
  #expect(copy.identity != a.identity && copy.identity != b.identity && copy.changed == a.changed)
  #expect(copy.privateBytes == 0)
  let compared = try Comparison.find(in: fresh.root)
  #expect(compared.alreadyShared == 1 && compared.groups.isEmpty)
  let data = try Data(contentsOf: v)
  let handle = try FileHandle(forWritingTo: u)
  try handle.write(contentsOf: Data([1, 2, 3]))
  try handle.close()
  #expect(try Data(contentsOf: u) != data)
  #expect(try Data(contentsOf: v) == data)
}

@Test func sharingRollsBackAndRejectsChangedOrDifferentFiles() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let a = try f.file("archive/a.bin")
  let b = try f.file("archive/b.bin")
  let prior = try Identity(fileStat(a.path))
  #expect(throws: AtlasError.self) {
    try CloneSharing.replace(
      a.path, keeping: b.path, validate: {},
      afterSwap: {
        throw AtlasError.invalid("模拟失败")
      })
  }
  #expect(try Identity(fileStat(a.path)) == prior)
  let r = try f.scan()
  let n = try #require(r.root.find(a.path))
  let other = try #require(r.root.find(b.path))
  try Data(repeating: 5, count: 8192).write(to: b)
  #expect(throws: AtlasError.self) {
    try CloneSharing.share(copy: n, keeping: other, scannedAt: r.date)
  }
  #expect(throws: AtlasError.self) {
    try CloneSharing.replace(a.path, keeping: b.path, validate: {})
  }
  #expect(try Identity(fileStat(a.path)) == prior)
  #expect(try f.fm.contentsOfDirectory(atPath: a.deletingLastPathComponent().path).count == 2)
}

@Test func archiveVerifiesContentsAndRefusesOverwriteOrPartialTrees() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let file = try f.file("review/a/mesh.bin")
  let r = try f.scan()
  let folder = try #require(r.root.children.first)
  #expect(throws: AtlasError.self) {
    try Archive.copy(folder, to: file.deletingLastPathComponent())
  }
  _ = try Archive.copy(folder, to: f.bin)
  let copy = f.bin.appendingPathComponent("review-归档/a/mesh.bin")
  #expect(try Data(contentsOf: copy) == Data(contentsOf: file))
  #expect(throws: AtlasError.self) { try Archive.copy(folder, to: f.bin) }
  try f.fm.createSymbolicLink(
    at: file.deletingLastPathComponent().appendingPathComponent("link"),
    withDestinationURL: f.bin)
  let partial = try #require(try f.scan().root.children.first)
  #expect(throws: AtlasError.self) { try Archive.copy(partial, to: f.root) }
  #expect(throws: AtlasError.self) { try Archive.copy(folder, to: f.root) }
  #expect(try Data(contentsOf: copy) == Data(contentsOf: file))
}

@Test func largeFilesRequireCompleteComparisonAndRankBySavings() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let a = try f.file("keep.bin", blocks: 512)
  let b = try f.file("copy.bin", blocks: 512)
  let different = try f.file("same-sample.bin", blocks: 512)
  let file = try FileHandle(forWritingTo: different)
  try file.seek(toOffset: 70_000)
  try file.write(contentsOf: Data([0]))
  try file.close()
  try f.file("zero.bin", blocks: 5)
  try f.file("one.bin", blocks: 5)
  let r = try f.scan()
  let compared = try Comparison.find(in: r.root)
  let large = try #require(compared.groups.first)
  #expect(Set(large.map(\.path)) == [a.path, b.path])
  #expect(compared.groups.count == 2)
  #expect(Comparison.savings(large) > Comparison.savings(compared.groups[1]))
}

@Test func sharingBlocksMetadataLossAndHardLinks() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let a = try f.file("copy.bin")
  let b = try f.file("keep.bin")
  let original = try Identity(fileStat(a.path))
  try #require(setxattr(a.path, "io.diskatlas.fixture", "tag", 3, 0, 0) == 0)
  #expect(throws: AtlasError.self) {
    try CloneSharing.replace(a.path, keeping: b.path, validate: {})
  }
  try #require(removexattr(a.path, "io.diskatlas.fixture", 0) == 0)
  try f.fm.linkItem(at: a, to: f.scope.appendingPathComponent("alias"))
  #expect(throws: AtlasError.self) {
    try CloneSharing.replace(a.path, keeping: b.path, validate: {})
  }
  #expect(try Identity(fileStat(a.path)) == original)
}
