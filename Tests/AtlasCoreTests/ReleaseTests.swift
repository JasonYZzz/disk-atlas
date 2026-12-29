import Foundation
import Testing

@testable import AtlasCore

@Test func compareStableReleaseComponentsNumerically() throws {
  let versions = try ["0.5.0", "0.5.9", "0.5.10", "0.10.0", "1.0.0"].map {
    try #require(ReleaseVersion($0))
  }
  #expect(versions.reversed().sorted() == versions)
  let response = Data(#"{"tag_name":"v0.5.10","draft":false,"prerelease":false}"#.utf8)
  let latest = try ReleaseVersion.published(in: response)
  #expect(latest == versions[2])
  #expect(!(latest > versions[2]))
  #expect(!(latest > versions[3]))
}

@Test func rejectInvalidOrUnpublishedReleases() {
  for value in ["", "1", "1.2", "0.1.1.0", "01.2.3", "-1.0.0", "1.0.0-beta", "1..0.0", "1.2.3/"] {
    #expect(ReleaseVersion(value) == nil)
  }
  for json in [
    #"{"message":"rate limited"}"#,
    #"{"tag_name":"v1.0.0","draft":true,"prerelease":false}"#,
    #"{"tag_name":"v1.0.0","draft":false,"prerelease":true}"#,
    #"{"tag_name":"v1.0.0-rc","draft":false,"prerelease":false}"#,
    #"{"tag_name":"2.0.0","draft":false,"prerelease":false}"#,
  ] {
    #expect(throws: (any Error).self) { try ReleaseVersion.published(in: Data(json.utf8)) }
  }
}

@Test func rateLimitFallbackAcceptsOnlyStableTagsFromThisRepository() throws {
  let base = "https://github.com/JasonYZzz/disk-atlas/releases/tag/"
  let url = try #require(URL(string: base + "v0.10.2"))
  #expect(try ReleaseVersion.published(at: url).number == "0.10.2")
  for address in [
    base + "v1.0.0-rc", base + "v0.6.0/extra", base + "v0.6.0?next=1",
    "https://github.com/other/disk-atlas/releases/tag/v1.0.0",
    "https://example.org/JasonYZzz/disk-atlas/releases/tag/v1.0.0",
  ] {
    let wrong = try #require(URL(string: address))
    #expect(throws: URLError.self) { try ReleaseVersion.published(at: wrong) }
  }
}

@Test func automaticCheckRespectsDailyIntervalAndClockChanges() {
  let now = Date()
  #expect(ReleaseVersion.checkDue(lastSuccess: nil, now: now))
  #expect(!ReleaseVersion.checkDue(lastSuccess: now.addingTimeInterval(-86399), now: now))
  #expect(ReleaseVersion.checkDue(lastSuccess: now.addingTimeInterval(-86400), now: now))
  #expect(ReleaseVersion.checkDue(lastSuccess: now.addingTimeInterval(60), now: now))
}
