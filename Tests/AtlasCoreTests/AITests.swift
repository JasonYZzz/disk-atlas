import Foundation
import Testing

@testable import AtlasCore

@Test func localAIContextContainsScanRulesAndPlannerFacts() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.project("Build", blocks: 8)
  try f.file("movie.mov", blocks: 4)
  let report = try f.scan()
  let goal = try #require(CapacityGoal(gb: "0.000001", final: false, available: report.volume.available))
  let result = LocalAI.analyze(report: report, goal: goal, strategy: .fewest)

  #expect(result.context.scan.rootName == f.scope.lastPathComponent)
  #expect(result.context.scan.scopeID.count == 64)
  #expect(result.context.scan.fileCount == report.root.files)
  #expect(result.context.items.contains { $0.relativePath == "Build" })
  #expect(result.context.items.allSatisfy { !$0.relativePath.contains(f.scope.path) })
  #expect(result.context.categories.count == report.categories.count)
  #expect(result.context.rules.contains { $0.id == "rebuild" })
  #expect(result.context.planner?.requiredBytes == goal.required)
  #expect(result.cards.map { $0.kind }.contains(.scope))
  #expect(result.cards.map { $0.kind }.contains(.largest))
  #expect(result.cards.map { $0.kind }.contains(.cleanup))

  let encoded = try JSONEncoder().encode(result.context)
  let decoded = try JSONDecoder().decode(AIContext.self, from: encoded)
  #expect(decoded.scan.scopeID == result.context.scan.scopeID)
  #expect(decoded.items.count == result.context.items.count)
}

@Test func localAIExplainsSnapshotGrowthWithEvidence() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  let file = try f.file("growth.bin", blocks: 2)
  let priorReport = try f.scan()
  let prior = Snapshot(priorReport)
  try Data(repeating: 7, count: 4096 * 5).write(to: file)
  let currentReport = try f.scan()
  let current = Snapshot(currentReport)
  let result = LocalAI.analyze(report: currentReport, current: current, previous: prior)

  #expect(result.context.changes.contains { $0.relativePath == "growth.bin" })
  #expect(result.context.snapshots?.compatible == true)
  let growth = try #require(result.cards.first { $0.kind == .growth })
  #expect(growth.confidence == .confirmed)
  #expect(growth.evidence.contains { $0.relativePath == "growth.bin" })
}

@Test func localAIMarksPartialScopeAsUnknown() throws {
  let f = try Fixture()
  defer { f.cleanup() }
  try f.file("one.bin")
  let omitted = try f.file("skip.bin")
  let report = try Scanner.scan(f.scope, excluding: [omitted.path])
  let result = LocalAI.analyze(report: report)

  let scope = try #require(result.cards.first { $0.kind == .scope })
  #expect(scope.confidence == .unknown)
}
