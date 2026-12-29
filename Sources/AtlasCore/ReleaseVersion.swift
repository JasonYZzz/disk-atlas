import Foundation

/// Disk Atlas publishes stable releases as vMAJOR.MINOR.PATCH.
public struct ReleaseVersion: Comparable, Sendable {
  private let components: [Int]
  public var number: String { components.map(String.init).joined(separator: ".") }

  public init?(_ value: String) {
    let parts = value.split(separator: ".", omittingEmptySubsequences: false)
    let numbers = parts.compactMap { Int($0) }
    guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
      numbers.map(String.init).joined(separator: ".") == value
    else { return nil }
    components = numbers
  }

  public static func < (lhs: Self, rhs: Self) -> Bool {
    lhs.components.lexicographicallyPrecedes(rhs.components)
  }

  public static let latestURL = URL(string: "https://github.com/JasonYZzz/disk-atlas/releases/latest")!

  public static func published(at url: URL) throws -> Self {
    let prefix = latestURL.deletingLastPathComponent().appendingPathComponent("tag").absoluteString + "/v"
    guard url.absoluteString.hasPrefix(prefix),
      let version = Self(String(url.absoluteString.dropFirst(prefix.count)))
    else { throw URLError(.cannotParseResponse) }
    return version
  }

  public static func published(in data: Data) throws -> Self {
    struct Release: Decodable {
      let tag_name: String
      let draft: Bool
      let prerelease: Bool
    }
    let release = try JSONDecoder().decode(Release.self, from: data)
    guard !release.draft, !release.prerelease, release.tag_name.hasPrefix("v"),
      let version = Self(String(release.tag_name.dropFirst()))
    else { throw URLError(.cannotParseResponse) }
    return version
  }

  public static func checkDue(lastSuccess: Date?, now: Date = Date()) -> Bool {
    guard let lastSuccess else { return true }
    let interval = now.timeIntervalSince(lastSuccess)
    return interval < 0 || interval >= 24 * 3600
  }
}
