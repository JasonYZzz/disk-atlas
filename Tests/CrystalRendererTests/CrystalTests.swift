import CrystalRenderer
import Testing

private let slices = [
  CrystalSlice(endTurn: 0.25, rgb: 0x52DBFF),
  CrystalSlice(endTurn: 0.5, rgb: 0x467FFF),
  CrystalSlice(endTurn: 1, rgb: 0xFF9961),
]

@Test func picksTopAndFrontButNotHubOrBase() {
  func pick(_ x: Double, _ y: Double) -> Int32 { crystalPick(x, y, slices, 3) }
  #expect(pick(0.55, -0.36) == 0)
  #expect(pick(0.55, 0.36) == 1)
  #expect(pick(0.32, 0.72) == 1)
  #expect(pick(-0.32, 0.72) == 2)
  #expect(pick(-0.6, -0.36) == 2)
  #expect(pick(0, 0) == -1)
  #expect(pick(0, 0.95) == -1)
  #expect(pick(1.1, 0) == -1)
}

@Test func narrowAndGroupedSectorsKeepTheirAngles() {
  var parts = (1...40).map { CrystalSlice(endTurn: Double($0) / 80, rgb: 0) }
  parts.append(CrystalSlice(endTurn: 1, rgb: 0))
  #expect(crystalPick(0.04, -0.54, parts, 41) == 0)
  #expect(crystalPick(0.04, 0.54, parts, 41) == 39)
  #expect(crystalPick(-0.04, 0.54, parts, 41) == 40)
}

@Test func focusChangesOnlyGlassAndPreservesTransparency() {
  func pixels(_ focus: Int32) -> [UInt8] {
    var rgba = [UInt8](repeating: 0, count: 160 * 136 * 4)
    crystalRender(&rgba, 160, 136, 80, 54, slices, 3, focus)
    return rgba
  }
  let rest = pixels(-1)
  let focus = pixels(0)
  let hub = 4 * (54 * 160 + 80)
  let first = 4 * (25 * 160 + 124)
  let second = 4 * (83 * 160 + 124)
  #expect(rest[3] == 0)
  #expect(rest[hub + 3] == 255)
  #expect(rest[hub...hub + 3] == focus[hub...hub + 3])
  #expect(rest[first] < focus[first])
  #expect(rest[second + 2] > focus[second + 2])
}
