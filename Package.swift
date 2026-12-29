// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "DiskAtlas",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "DiskAtlas", targets: ["DiskAtlas"]),
    .executable(name: "atlas", targets: ["AtlasCLI"]),
  ],
  targets: [
    .target(name: "AtlasCore", linkerSettings: [.linkedLibrary("sqlite3")]),
    .target(name: "CrystalRenderer"),
    .executableTarget(name: "DiskAtlas", dependencies: ["AtlasCore", "CrystalRenderer"]),
    .executableTarget(name: "AtlasCLI", dependencies: ["AtlasCore"]),
    .testTarget(name: "AtlasCoreTests", dependencies: ["AtlasCore"]),
    .testTarget(name: "CrystalRendererTests", dependencies: ["CrystalRenderer"]),
  ], swiftLanguageModes: [.v5]
)
