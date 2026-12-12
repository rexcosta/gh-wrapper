import Foundation
import Testing
@testable import GHWrapper

@Suite struct ReleasesTests {
    private let repository: Forge.RepositoryID = "swiftlang/swift-subprocess"
    private let latest = Forge.Release(
        tag: "1.0.3", title: "Subprocess 1.0.3", url: URL(string: "https://github.com/swiftlang/swift-subprocess/releases/tag/1.0.3")!,
        isDraft: false, isPrerelease: false, publishedAt: try! Date("2026-12-07T23:31:33Z", strategy: .iso8601)
    )

    @Test func releasesAreReadFromGitHubsAnswer() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("releases") }
        let releases = try await gh.github.releases.list(in: repository)
        #expect(releases.map(\.tag) == ["2.0.0", "1.0.3", "1.0.2"])
        #expect(releases[0] == Forge.Release(
            tag: "2.0.0", title: nil, url: URL(string: "https://github.com/swiftlang/swift-subprocess/releases/tag/untagged-2a3f")!,
            isDraft: true, isPrerelease: true, publishedAt: nil
        ))
        #expect(releases[1] == latest)
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/releases", ["-F", "per_page=30", "-F", "page=1"])])
    }

    @Test func theLatestReleaseIsRead() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("release") }
        #expect(try await gh.github.releases.latest(in: repository) == latest)
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/releases/latest")])
    }

    @Test func aRepositoryWithoutReleasesHasNoLatest() async throws {
        let gh = StubGH()
        gh.answers = [CommandResult(exitCode: 1, stderr: "gh: Not Found (HTTP 404)\n")]
        gh.answer = { .fixture("repository") }
        #expect(try await gh.github.releases.latest(in: repository) == nil)
        #expect(gh.calls == [.rest("GET", "repos/swiftlang/swift-subprocess/releases/latest"), .rest("GET", "repos/swiftlang/swift-subprocess")])
    }

    @Test func aMissingRepositoryIsNotFoundEvenForItsLatestRelease() async {
        let gh = StubGH()
        gh.answer = { CommandResult(exitCode: 1, stderr: "gh: Not Found (HTTP 404)\n") }
        await #expect(throws: Forge.Error.notFound) { try await gh.github.releases.latest(in: repository) }
    }

    @Test func creatingSendsTextAndBooleans() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("release") }
        let created = try await gh.github.releases.create(in: repository, tag: "1.0.3", title: "true", notes: "@changes.md", isDraft: true, isPrerelease: false)
        #expect(created == latest)
        #expect(gh.calls == [.rest("POST", "repos/swiftlang/swift-subprocess/releases", [
            "-f", "tag_name=1.0.3", "-f", "name=true", "-f", "body=@changes.md", "-F", "draft=true", "-F", "prerelease=false",
        ])])
    }

    @Test func aReleaseWithoutNotesSendsNone() async throws {
        let gh = StubGH()
        gh.answer = { .fixture("release") }
        _ = try await gh.github.releases.create(in: repository, tag: "1.0.3", title: "Subprocess 1.0.3", notes: nil, isDraft: false, isPrerelease: false)
        #expect(gh.calls == [.rest("POST", "repos/swiftlang/swift-subprocess/releases", [
            "-f", "tag_name=1.0.3", "-f", "name=Subprocess 1.0.3", "-F", "draft=false", "-F", "prerelease=false",
        ])])
    }
}
